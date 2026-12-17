import Foundation

struct Origin: Codable, Equatable {
    var account: String?
    var createdAt: Int64?
    var email: String?
    var home: String?
    var host: String?
}

struct OriginEntry: Codable, Equatable {
    var origin: Origin
    var oid: String?
}

struct OriginSync {
    let paths: AppPaths
    let layout: Layout

    static func path(_ session: String) -> String {
        "\(Layout.recordsRoot)/origins/\(session).json"
    }

    static func session(of path: String) -> String? {
        let pieces = path.split(separator: "/", omittingEmptySubsequences: false)
        guard pieces.count == 3, pieces[0] == Layout.recordsRoot, pieces[1] == "origins",
              pieces[2].hasPrefix("local_"), pieces[2].hasSuffix(".json") else { return nil }
        let session = pieces[2].dropLast(5)
        return Layout.isSessionID(session.dropFirst(6)) ? String(session) : nil
    }

    static func encode(_ origin: Origin) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(origin)) ?? Data("{}".utf8)
    }

    func load() -> [String: OriginEntry] {
        guard let data = try? Data(contentsOf: paths.originsFile) else { return [:] }
        return (try? JSONDecoder().decode([String: OriginEntry].self, from: data)) ?? [:]
    }

    private func save(_ cache: [String: OriginEntry]) {
        try? FileOps.ensureDirectory(paths.state)
        try? JSONEncoder().encode(cache).write(to: paths.originsFile, options: .atomic)
    }

    func files() -> [String: URL] {
        var found: [String: URL] = [:]
        for key in FileOps.names(in: paths.projects) {
            let folder = paths.projects.appendingPathComponent(key, isDirectory: true)
            for name in FileOps.names(in: folder) where name.hasSuffix(".jsonl") && name.utf8.count == 42 && Layout.startsWithSessionID(name) {
                found[String(name.prefix(36))] = folder.appendingPathComponent(name)
            }
        }
        return found
    }

    static func value(_ key: String, in data: Data) -> String? {
        guard let found = data.range(of: Data("\"\(key)\":\"".utf8)) else { return nil }
        let rest = data[found.upperBound...]
        guard let quote = rest.firstIndex(of: 34) else { return nil }
        return String(decoding: rest[rest.startIndex..<quote], as: UTF8.self)
    }

    private static func email(in data: Data) -> String? {
        let needle = Data("\"session_context\"".utf8)
        for line in data.split(separator: 10) where line.range(of: needle) != nil {
            guard let object = RecordRules.decode(Data(line)),
                  let context = (object["attachment"] as? [String: Any])?["context"] as? [String: Any],
                  let text = context["userEmail"] as? String, let email = EmailFinder.firstEmail(in: text) else { continue }
            return email
        }
        return nil
    }

    private func detect(_ records: [LocalRecord], files: [String: URL], host: String, emails: [String: String]) -> Origin? {
        var first: (stamp: String, head: Data)?
        for id in Set(records.flatMap { RecordRules.transcripts($0.object) }).sorted() {
            guard let url = files[id], let size = FileOps.info(url.path)?.size, size > 0,
                  let head = try? FileOps.read(url, offset: 0, length: min(size, 1 << 20)) else { continue }
            let stamp = OriginSync.value("timestamp", in: head) ?? "9"
            if first.map({ stamp < $0.stamp }) ?? true {
                first = (stamp, head)
            }
        }
        guard let first else { return nil }
        var home: String?
        if let cwd = OriginSync.value("cwd", in: first.head) {
            let pieces = cwd.split(separator: "/")
            if pieces.count >= 2, pieces[0] == "Users" { home = "/Users/\(pieces[1])" }
        }
        let email = OriginSync.email(in: first.head)
        var account = email.flatMap { found in emails.first { $0.value.lowercased() == found.lowercased() }?.key }
        if email == nil {
            let listed = Set(records.compactMap { RecordSync.identity($0.path)?.account })
            if listed.count == 1 { account = listed.first }
        }
        let created = records.compactMap { ($0.object["createdAt"] as? NSNumber)?.int64Value }.min()
        return Origin(account: account, createdAt: created, email: email, home: home, host: home == nil || home == paths.home ? host : nil)
    }

    @discardableResult
    func refresh(host: String) -> [String: OriginEntry] {
        var cache = load()
        let records = RecordSync(paths: paths, layout: layout)
        var groups: [String: [LocalRecord]] = [:]
        for record in Array(records.load().values) + Array(records.loadParked().values) {
            guard let session = record.object["sessionId"] as? String else { continue }
            groups[session, default: []].append(record)
        }
        let missing = groups.keys.filter { cache[$0] == nil }.sorted()
        guard !missing.isEmpty else { return cache }
        let files = files()
        let emails = EmailFinder.cached(paths)
        var changed = false
        for session in missing {
            guard let origin = detect(groups[session] ?? [], files: files, host: host, emails: emails) else { continue }
            cache[session] = OriginEntry(origin: origin, oid: nil)
            changed = true
        }
        if changed { save(cache) }
        return cache
    }

    static func firstHosts(_ remote: RemoteTree) -> (transcripts: [String: String], records: [String: String]) {
        var transcripts: [String: String] = [:]
        var records: [String: String] = [:]
        for (path, parts) in remote {
            guard let host = parts.first?.host else { continue }
            if let id = Layout.mainTranscript(path) {
                transcripts[id] = host
            } else if let identity = RecordSync.identity(path) {
                records["local_" + identity.session] = host
            }
        }
        return (transcripts, records)
    }

    static func guess(_ session: String, transcripts ids: [String], hosts: (transcripts: [String: String], records: [String: String])) -> String? {
        ids.lazy.compactMap { hosts.transcripts[$0] }.first ?? hosts.records[session]
    }

    func run(remote: RemoteTree, git: GitStore, host: String, skip: Set<String> = []) throws -> [Upload] {
        var cache = refresh(host: host)
        skip.forEach { cache[$0] = nil }
        let before = cache
        var wanted: [String: [Part]] = [:]
        for (path, parts) in remote {
            guard let session = OriginSync.session(of: path), parts.count == 1, !skip.contains(session) else { continue }
            if cache[session]?.oid != parts[0].oid { wanted[path] = parts }
        }
        for (path, data) in try RecordSync(paths: paths, layout: layout).fetchContents(wanted, git) {
            guard let session = OriginSync.session(of: path), let origin = try? JSONDecoder().decode(Origin.self, from: data) else { continue }
            cache[session] = OriginEntry(origin: origin, oid: wanted[path]?.first?.oid)
        }
        let seen = OriginSync.firstHosts(remote)
        let records = RecordSync(paths: paths, layout: layout)
        var groups: [String: [LocalRecord]] = [:]
        for record in Array(records.load().values) + Array(records.loadParked().values) {
            guard let session = record.object["sessionId"] as? String else { continue }
            groups[session, default: []].append(record)
        }
        for (session, list) in groups where cache[session] == nil && !skip.contains(session) {
            let ids = list.flatMap { RecordRules.transcripts($0.object) }
            let created = list.compactMap { ($0.object["createdAt"] as? NSNumber)?.int64Value }.min()
            let listed = Set(list.compactMap { RecordSync.identity($0.path)?.account })
            let origin = Origin(account: listed.count == 1 ? listed.first : nil, createdAt: created, email: nil, home: nil,
                                host: OriginSync.guess(session, transcripts: ids, hosts: seen) ?? host)
            cache[session] = OriginEntry(origin: origin, oid: nil)
        }
        var uploads: [Upload] = []
        for session in cache.keys.sorted() where !skip.contains(session) {
            guard var entry = cache[session] else { continue }
            let path = OriginSync.path(session)
            let existing = remote[path]
            if existing != nil && !(entry.origin.host == nil && entry.origin.home == paths.home) { continue }
            if existing != nil { entry.origin.host = host }
            let data = OriginSync.encode(entry.origin)
            entry.oid = GitHash.blob(data)
            cache[session] = entry
            uploads.append(Upload(path: path, file: nil, data: data, offset: 0, end: Int64(data.count), removes: (existing ?? []).map(\.name), size: 0, mtime: 0))
        }
        if cache != before { save(cache) }
        return uploads
    }
}
