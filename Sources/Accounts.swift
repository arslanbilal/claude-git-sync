import Foundation

struct Account: Identifiable, Hashable {
    var id: String
    var email: String?
    var sessions: Int
    var isOpen: Bool
    var canSwitch: Bool
    var stale: Bool
    var hidden = false

    var title: String { email ?? String(id.prefix(8)) }
}

struct LoginsReport: Decodable {
    struct Saved: Decodable {
        let account: String
        let email: String?
        let stale: Bool
    }

    struct Known: Decodable {
        let account: String
        let email: String
    }

    let supported: Bool
    let signedIn: String?
    let saved: [Saved]
    let known: [Known]?
    let interrupted: Bool
}

enum AccountSwitcher {
    static var sharedState: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share/claude-session-sync", isDirectory: true)
    }

    static var engine: URL? {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/cc-same")
        let installed = URL(fileURLWithPath: "/Applications/Claude Session Sync.app/Contents/MacOS/cc-same")
        return [bundled, installed].first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private static func run(_ arguments: [String], paths: AppPaths) throws -> Data {
        guard let engine else {
            throw Failure(say("The account-switching engine (cc-same) wasn't found", "Hesap geçişi için gereken motor (cc-same) bulunamadı"))
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        var environment = ProcessInfo.processInfo.environment
        environment["CC_SAME_PROJECTS"] = paths.projects.path
        environment["CC_SAME_CLAUDE_JSON"] = home.appendingPathComponent(".claude.json").path
        environment["CC_SAME_DESKTOP_LOG_DIR"] = home.appendingPathComponent("Library/Logs/Claude", isDirectory: true).path
        environment["CC_SAME_CODEX_HOME"] = home.appendingPathComponent(".codex", isDirectory: true).path
        let userData = paths.records.deletingLastPathComponent().path
        let state = sharedState.appendingPathComponent("engine", isDirectory: true).path
        let output = try Shell.run(
            engine.path, ["--user-data", userData, "--state-dir", state, "--lang", Language.current.rawValue, "--json"] + arguments,
            environment: environment, check: false)
        guard output.status == 0 else {
            let lines = output.errors.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("code: ") }
            let text = (lines.last ?? "").replacingOccurrences(of: "cc-same: ", with: "")
            throw Failure(text.isEmpty ? say("The account engine failed (\(output.status))", "Hesap motoru hata verdi (\(output.status))") : text)
        }
        return output.data
    }

    static func logins(paths: AppPaths) -> LoginsReport? {
        guard let data = try? run(["logins"], paths: paths) else { return nil }
        return try? JSONDecoder().decode(LoginsReport.self, from: data)
    }

    static func switchTo(_ account: String, paths: AppPaths) throws {
        _ = try run(["switch", account], paths: paths)
    }

    static func signInPage(paths: AppPaths) throws {
        _ = try run(["add"], paths: paths)
    }
}

enum EmailFinder {
    private static let pattern = try? NSRegularExpression(pattern: "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}")

    static func cacheFile(_ paths: AppPaths) -> URL {
        paths.state.appendingPathComponent("emails.json")
    }

    static func cached(_ paths: AppPaths) -> [String: String] {
        guard let data = try? Data(contentsOf: cacheFile(paths)) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    static func remember(_ emails: [String: String], _ paths: AppPaths) {
        guard !emails.isEmpty, let data = try? JSONEncoder().encode(emails) else { return }
        try? FileOps.ensureDirectory(paths.state)
        let url = cacheFile(paths)
        try? FileManager.default.removeItem(at: url)
        try? FileOps.writePrivate(data, to: url)
    }

    static func firstEmail(in text: String) -> String? {
        guard let pattern, let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else { return nil }
        return String(text[range])
    }

    static func direct(_ paths: AppPaths, logins: LoginsReport?) -> [String: String] {
        var found: [String: String] = [:]
        let home = FileManager.default.homeDirectoryForCurrentUser
        let old = AccountSwitcher.sharedState.appendingPathComponent("emails.json")
        if let data = try? Data(contentsOf: old), let known = try? JSONDecoder().decode([String: String].self, from: data) {
            found.merge(known) { _, new in new }
        }
        for entry in logins?.known ?? [] {
            found[entry.account] = entry.email
        }
        for entry in logins?.saved ?? [] {
            if let email = entry.email { found[entry.account] = email }
        }
        let backups = home.appendingPathComponent(".claude/backups", isDirectory: true)
        let files = FileOps.names(in: backups).filter { $0.hasPrefix(".claude.json.backup") }.map { backups.appendingPathComponent($0) }
        for url in files + [home.appendingPathComponent(".claude.json")] {
            guard let data = try? Data(contentsOf: url), let object = RecordRules.decode(data),
                  let login = object["oauthAccount"] as? [String: Any], let account = login["accountUuid"] as? String,
                  let email = login["emailAddress"] as? String, !email.isEmpty else { continue }
            found[account] = email
        }
        return found
    }

    private static func openings() -> [(time: Date, account: String)] {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Claude", isDirectory: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var events: [(time: Date, account: String)] = []
        for name in FileOps.names(in: folder) where name.hasPrefix("main") && name.hasSuffix(".log") && !name.hasPrefix("main-") {
            guard let text = try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") where line.contains("Initialization succeeded") {
                guard let marker = line.range(of: "accountId="), line.count >= 19, let time = formatter.date(from: String(line.prefix(19))) else { continue }
                let account = line[marker.upperBound...].prefix(36)
                if Layout.isSessionID(account) {
                    events.append((time, String(account)))
                }
            }
        }
        return events.sorted { $0.time < $1.time }
    }

    private static func samples(in url: URL) -> [(time: Date, email: String)] {
        guard let info = FileOps.info(url.path), let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let window: Int64 = 3 * 1024 * 1024
        var chunks = [(try? FileOps.read(handle, min(window, info.size))) ?? Data()]
        if info.size > window * 2 {
            try? handle.seek(toOffset: UInt64(info.size - window))
            chunks.append((try? FileOps.read(handle, window)) ?? Data())
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let needle = Data("\"session_context\"".utf8)
        var found: [(time: Date, email: String)] = []
        for chunk in chunks {
            for line in chunk.split(separator: 10) where line.range(of: needle) != nil {
                guard let object = RecordRules.decode(Data(line)), object["entrypoint"] as? String == "claude-desktop",
                      let stamp = object["timestamp"] as? String, let time = formatter.date(from: stamp),
                      let context = (object["attachment"] as? [String: Any])?["context"] as? [String: Any],
                      let text = context["userEmail"] as? String, let email = firstEmail(in: text) else { continue }
                found.append((time, email))
            }
        }
        return found
    }

    static func inferred(_ paths: AppPaths, accounts: [String], taken: [String: String]) -> [String: String] {
        let events = openings()
        guard !events.isEmpty else { return [:] }
        var votes: [String: [String: Int]] = [:]
        var files: [URL] = []
        for key in FileOps.names(in: paths.projects) {
            let folder = paths.projects.appendingPathComponent(key, isDirectory: true)
            for name in FileOps.names(in: folder) where name.hasSuffix(".jsonl") && Layout.startsWithSessionID(name) {
                files.append(folder.appendingPathComponent(name))
            }
        }
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: files.count) { position in
            let found = samples(in: files[position])
            guard !found.isEmpty else { return }
            lock.lock()
            for sample in found {
                guard let opening = events.last(where: { $0.time <= sample.time }) else { continue }
                votes[opening.account, default: [:]][sample.email, default: 0] += 1
            }
            lock.unlock()
        }
        var result: [String: String] = [:]
        var usedEmails = Set(taken.values)
        var ranked: [(account: String, email: String, count: Int)] = []
        for (account, emails) in votes where taken[account] == nil {
            for (email, count) in emails {
                ranked.append((account, email, count))
            }
        }
        ranked.sort { $0.count == $1.count ? $0.account < $1.account : $0.count > $1.count }
        for entry in ranked where result[entry.account] == nil && !usedEmails.contains(entry.email) {
            result[entry.account] = entry.email
            usedEmails.insert(entry.email)
        }
        let seen = Set(votes.values.flatMap(\.keys))
        let freeAccounts = accounts.filter { taken[$0] == nil && result[$0] == nil }
        let freeEmails = seen.subtracting(usedEmails)
        if freeAccounts.count == 1, freeEmails.count == 1, let account = freeAccounts.first, let email = freeEmails.first {
            result[account] = email
        }
        return result
    }
}

enum AccountDirectory {
    static func openAccount(_ paths: AppPaths) -> String? {
        let config = paths.records.deletingLastPathComponent().appendingPathComponent("config.json")
        guard let data = try? Data(contentsOf: config), let object = RecordRules.decode(data) else { return nil }
        return object["lastKnownAccountUuid"] as? String
    }

    static func mainOrganization(_ paths: AppPaths, account: String) -> String? {
        let config = paths.records.deletingLastPathComponent().appendingPathComponent("config.json")
        let folder = paths.records.appendingPathComponent(account, isDirectory: true)
        if let data = try? Data(contentsOf: config), let object = RecordRules.decode(data), object["lastKnownAccountUuid"] as? String == account,
           let active = object["lastActiveOrgUuid"] as? String, Layout.isSessionID(active[...]),
           FileOps.info(folder.appendingPathComponent(active, isDirectory: true).path)?.isDirectory == true {
            return active
        }
        var best: (name: String, count: Int, mtime: Int64)?
        for organization in FileOps.names(in: folder) where Layout.isSessionID(organization[...]) {
            let url = folder.appendingPathComponent(organization, isDirectory: true)
            guard let info = FileOps.info(url.path), info.isDirectory else { continue }
            let count = FileOps.names(in: url).filter { $0.hasPrefix("local_") && $0.hasSuffix(".json") }.count
            if let current = best, (current.count, current.mtime) >= (count, info.mtime) { continue }
            best = (organization, count, info.mtime)
        }
        return best?.name
    }

    static func identifiers(_ paths: AppPaths) -> [String: Int] {
        var counts: [String: Int] = [:]
        for account in FileOps.names(in: paths.records) where Layout.isSessionID(account[...]) {
            let folder = paths.records.appendingPathComponent(account, isDirectory: true)
            var total = 0
            for organization in FileOps.names(in: folder) where Layout.isSessionID(organization[...]) {
                total += FileOps.names(in: folder.appendingPathComponent(organization, isDirectory: true))
                    .filter { $0.hasPrefix("local_") && $0.hasSuffix(".json") }.count
            }
            counts[account] = total
        }
        return counts
    }

    static func shown(_ paths: AppPaths) -> [Account] {
        list(paths, detect: false).filter { !$0.hidden }
    }

    static func list(_ paths: AppPaths, detect: Bool) -> [Account] {
        let logins = AccountSwitcher.logins(paths: paths)
        var counts = identifiers(paths)
        let open = logins?.signedIn ?? openAccount(paths)
        if let open, counts[open] == nil { counts[open] = 0 }
        for saved in logins?.saved ?? [] where counts[saved.account] == nil {
            counts[saved.account] = 0
        }
        var emails = EmailFinder.cached(paths)
        emails.merge(EmailFinder.direct(paths, logins: logins)) { _, new in new }
        if detect, counts.keys.contains(where: { emails[$0] == nil }) {
            emails.merge(EmailFinder.inferred(paths, accounts: Array(counts.keys), taken: emails)) { old, _ in old }
        }
        EmailFinder.remember(emails, paths)
        let hidden = HiddenAccounts(paths: paths).ids()
        return counts.map { account, sessions in
            let saved = logins?.saved.first { $0.account == account }
            return Account(id: account, email: emails[account], sessions: sessions, isOpen: account == open, canSwitch: saved != nil, stale: saved?.stale ?? false, hidden: hidden.contains(account))
        }.sorted { ($0.isOpen ? 0 : 1, $0.title) < ($1.isOpen ? 0 : 1, $1.title) }
    }
}
