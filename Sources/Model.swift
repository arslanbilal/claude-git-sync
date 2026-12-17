import CryptoKit
import Foundation

enum GitHash {
    static func blob(_ content: Data) -> String {
        var hasher = Insecure.SHA1()
        hasher.update(data: Data("blob \(content.count)\0".utf8))
        hasher.update(data: content)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

struct Part: Equatable {
    var name: String
    var length: Int64
    var oid: String

    var token: String { "\(length):\(oid)" }

    var host: String? {
        let pieces = name.split(separator: "-", maxSplits: 2, omittingEmptySubsequences: false)
        return pieces.count == 3 && !pieces[2].isEmpty ? String(pieces[2]) : nil
    }

    static func tokenLength(_ token: String) -> Int64 {
        Int64(token.prefix { $0 != ":" }) ?? 0
    }

    static func label(_ host: String) -> String {
        String(host.unicodeScalars.map { scalar -> Character in
            let keep = scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_" || scalar == ".")
            return keep ? Character(scalar) : "-"
        })
    }

    static func name(sequence: Int, length: Int64, host: String) -> String {
        let digits = String(sequence)
        return String(repeating: "0", count: max(0, 6 - digits.count)) + digits + "-\(length)-\(label(host))"
    }

    static func parse(name: String) -> (sequence: Int, length: Int64)? {
        let pieces = name.split(separator: "-", maxSplits: 2, omittingEmptySubsequences: false)
        guard pieces.count >= 2, pieces[0].count >= 6,
              pieces[0].allSatisfy({ $0.isASCII && $0.isNumber }), pieces[1].allSatisfy({ $0.isASCII && $0.isNumber }),
              let sequence = Int(pieces[0]), let length = Int64(pieces[1]) else { return nil }
        return (sequence, length)
    }
}

extension Array where Element == Part {
    var totalLength: Int64 { reduce(0) { $0 + $1.length } }
    var tokens: [String] { map(\.token) }
}

typealias RemoteTree = [String: [Part]]

struct IndexEntry: Codable, Equatable {
    var size: Int64
    var mtime: Int64
    var parts: [String]
    var gone: Bool
    var archived: Bool? = nil

    var syncedLength: Int64 {
        parts.reduce(0) { $0 + Part.tokenLength($1) }
    }
}

struct LocalIndex: Codable {
    var remote: String
    var commit: String?
    var files: [String: IndexEntry]
    var follow: [String]?
    var identity: String? = nil
    var readme: String? = nil
    var shared: [String: [String: String]]? = nil
    var pins: [String: Bool]? = nil
    var pinOrder: PinOrderMemory? = nil

    static func commit(_ url: URL, remote: String) -> String? {
        struct Head: Decodable {
            var remote: String
            var commit: String?
        }
        guard let data = try? Data(contentsOf: url), let head = try? JSONDecoder().decode(Head.self, from: data),
              head.remote.lowercased() == remote.lowercased() else { return nil }
        return head.commit
    }

    static func load(_ url: URL, remote: String) -> LocalIndex {
        guard let data = try? Data(contentsOf: url),
              let index = try? JSONDecoder().decode(LocalIndex.self, from: data),
              index.remote.lowercased() == remote.lowercased() else {
            return LocalIndex(remote: remote, commit: nil, files: [:], follow: nil)
        }
        return index
    }

    func follows(_ session: String) -> Bool {
        follow?.contains(session) ?? false
    }

    mutating func setFollow(_ session: String, _ on: Bool) {
        var sessions = Set(follow ?? [])
        if on {
            sessions.insert(session)
        } else {
            sessions.remove(session)
        }
        follow = sessions.isEmpty ? nil : sessions.sorted()
    }

    func save(_ url: URL) throws {
        let data = try JSONEncoder().encode(self)
        try data.write(to: url, options: .atomic)
    }
}

struct Settings: Codable, Equatable {
    var remote: String = ""

    var address: GitAddress? {
        GitAddress(remote).flatMap { $0.isGitHub ? nil : $0 }
    }

    var shown: String {
        address?.shown ?? remote
    }

    var remoteURL: String {
        let name = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        if let address { return address.text }
        if name.contains("://") || name.hasPrefix("/") || name.lowercased().hasPrefix("git@") { return name }
        return "https://github.com/\(name).git"
    }

    var githubName: String? {
        let name = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || address != nil { return nil }
        if GitHub.isAddress(name) { return GitHub.normalized(name, login: nil) }
        return name.contains("://") ? nil : name
    }

    var isGitHub: Bool {
        githubName != nil
    }

    static func load(_ url: URL) -> Settings {
        guard let data = try? Data(contentsOf: url), let settings = try? JSONDecoder().decode(Settings.self, from: data) else {
            return Settings()
        }
        return settings
    }

    func save(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

struct AppPaths {
    var root: URL
    var home: String
    var state: URL
    var remote = ""

    static func standard() -> AppPaths {
        let root = FileManager.default.homeDirectoryForCurrentUser
        return AppPaths(root: root, home: root.path, state: root.appendingPathComponent(".local/share/claude-git-sync", isDirectory: true))
    }

    var claude: URL { root.appendingPathComponent(".claude", isDirectory: true) }
    var projects: URL { claude.appendingPathComponent("projects", isDirectory: true) }
    var fileHistory: URL { claude.appendingPathComponent("file-history", isDirectory: true) }
    var liveSessions: URL { claude.appendingPathComponent("sessions", isDirectory: true) }
    var records: URL { root.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions", isDirectory: true) }
    var repository: URL { state.appendingPathComponent("repo.git", isDirectory: true) }
    var scratch: URL { state.appendingPathComponent("scratch", isDirectory: true) }
    var trash: URL { state.appendingPathComponent("trash", isDirectory: true) }
    var snapshots: URL { state.appendingPathComponent("snapshots", isDirectory: true) }
    func scoped(_ stem: String) -> URL {
        let name = GitAddress(remote)?.shown ?? remote
        return state.appendingPathComponent(remote.isEmpty ? "\(stem).json" : "\(stem)-\(Layout.encode(name.lowercased())).json")
    }

    private struct Owner: Decodable {
        var remote: String
    }

    func earlier(_ stem: String) -> URL? {
        let url = state.appendingPathComponent("\(stem).json")
        guard !remote.isEmpty, FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: state.appendingPathComponent("index.json")),
              let owner = try? JSONDecoder().decode(Owner.self, from: data),
              owner.remote.lowercased() == Settings(remote: remote).remoteURL.lowercased() else { return nil }
        return url
    }

    func adopt(from old: AppPaths) {
        let files = FileManager.default
        for stem in ["index", "last-report", "hosts"] {
            let target = scoped(stem)
            guard !files.fileExists(atPath: target.path) else { continue }
            let source = files.fileExists(atPath: old.scoped(stem).path) ? old.scoped(stem) : old.earlier(stem)
            guard let source else { continue }
            if stem == "index" {
                var index = LocalIndex.load(source, remote: Settings(remote: old.remote).remoteURL)
                guard index.commit != nil || !index.files.isEmpty else { continue }
                index.remote = Settings(remote: remote).remoteURL
                try? index.save(target)
            } else {
                try? files.copyItem(at: source, to: target)
            }
        }
    }

    var indexFile: URL { scoped("index") }
    var settingsFile: URL { state.appendingPathComponent("settings.json") }
    var reportFile: URL { scoped("last-report") }
    var lockFile: URL { state.appendingPathComponent("lock") }
    var parked: URL { state.appendingPathComponent("removed", isDirectory: true) }
    var hostsFile: URL { scoped("hosts") }
    var originsFile: URL { state.appendingPathComponent("origins.json") }
    var containmentFile: URL { state.appendingPathComponent("containment.json") }
    var marksFile: URL { state.appendingPathComponent("marks.json") }
}

struct Layout {
    static let homeMark = "_home"
    static let tempPrefix = ".cgs-tmp-"
    static let recordsRoot = "desktop"

    let paths: AppPaths

    static func encode(_ path: String) -> String {
        String(path.unicodeScalars.map { scalar -> Character in
            let keep = scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar))
            return keep ? Character(scalar) : "-"
        })
    }

    static func isSessionID(_ text: Substring) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.count == 36 else { return false }
        for (index, byte) in bytes.enumerated() {
            if [8, 13, 18, 23].contains(index) {
                if byte != 45 { return false }
            } else if !((48...57).contains(byte) || (97...102).contains(byte)) {
                return false
            }
        }
        return true
    }

    static func startsWithSessionID(_ name: String) -> Bool {
        name.utf8.count >= 36 && isSessionID(name.prefix(36))
    }

    var homeKey: String { Layout.encode(paths.home) }

    func canonicalKey(_ key: String) -> String {
        if key == homeKey { return Layout.homeMark }
        if key.hasPrefix(homeKey + "-") { return Layout.homeMark + key.dropFirst(homeKey.count) }
        return key
    }

    func localKey(_ canonical: String) -> String {
        canonical.hasPrefix(Layout.homeMark) ? homeKey + canonical.dropFirst(Layout.homeMark.count) : canonical
    }

    private func pieces(_ path: String) -> [String]? {
        let pieces = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let bad = pieces.contains { $0.isEmpty || $0 == "." || $0 == ".." || $0 == ".git" || $0.hasPrefix(Layout.tempPrefix) }
        return bad ? nil : pieces
    }

    func localURL(_ path: String) -> URL? {
        guard let pieces = pieces(path), pieces.count >= 2 else { return nil }
        switch pieces[0] {
        case "projects":
            guard pieces.count >= 3, Layout.startsWithSessionID(pieces[2]) else { return nil }
            return pieces.dropFirst(2).reduce(paths.projects.appendingPathComponent(localKey(pieces[1]), isDirectory: true)) {
                $0.appendingPathComponent($1)
            }
        case "file-history":
            guard pieces.count >= 3, Layout.isSessionID(pieces[1][...]) else { return nil }
            return pieces.dropFirst(1).reduce(paths.fileHistory) { $0.appendingPathComponent($1) }
        default:
            return nil
        }
    }

    func session(of path: String) -> String? {
        guard let pieces = pieces(path), pieces.count >= 2 else { return nil }
        switch pieces[0] {
        case "projects":
            return pieces.count >= 3 && Layout.startsWithSessionID(pieces[2]) ? String(pieces[2].prefix(36)) : nil
        case "file-history":
            return Layout.isSessionID(pieces[1][...]) ? pieces[1] : nil
        default:
            return nil
        }
    }

    func isRecord(_ path: String) -> Bool {
        path.hasPrefix(Layout.recordsRoot + "/")
    }

    func follow(_ url: URL, directory: Bool = false) -> URL? {
        let name = url.lastPathComponent
        let stem = directory ? name : (name.hasSuffix(".jsonl") ? String(name.dropLast(6)) : "")
        guard Layout.isSessionID(stem[...]), FileOps.info(url.path)?.isSymlink == true,
              let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) else { return nil }
        let absolute = destination.hasPrefix("/") ? URL(fileURLWithPath: destination) : url.deletingLastPathComponent().appendingPathComponent(destination)
        let parent = absolute.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let real = parent.appendingPathComponent(absolute.lastPathComponent, isDirectory: directory)
        let root = paths.root.resolvingSymlinksInPath().standardizedFileURL.path
        guard real.lastPathComponent == name, real.path.hasPrefix(root + "/") else { return nil }
        var status = stat()
        guard stat(parent.path, &status) == 0, status.st_uid == getuid() else { return nil }
        if let info = FileOps.info(real.path) {
            guard directory ? info.isDirectory : info.isRegular, stat(real.path, &status) == 0, status.st_uid == getuid() else { return nil }
        }
        return real
    }

    static func mainTranscript(_ path: String) -> String? {
        let pieces = path.split(separator: "/")
        guard pieces.count == 3, pieces[0] == "projects", pieces[2].hasSuffix(".jsonl"), pieces[2].utf8.count == 42,
              startsWithSessionID(String(pieces[2])) else { return nil }
        return String(pieces[2].prefix(36))
    }
}
