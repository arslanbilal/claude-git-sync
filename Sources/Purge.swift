import Foundation

enum PurgeScope: String, Codable {
    case disk, all
}

struct PurgeRequest: Codable, Equatable {
    var scope: PurgeScope
    var ids: [String]
    var title: String
}

struct PurgeResult {
    var files = 0
    var records = 0
    var waiting = 0
}

struct Purger {
    static let root = "purged"

    let paths: AppPaths
    let layout: Layout

    var requestsFile: URL { paths.state.appendingPathComponent("purge-requests.json") }

    static func markerPath(_ id: String, _ scope: PurgeScope) -> String {
        "\(root)/\(scope.rawValue)/\(id)"
    }

    static func isMarker(_ path: String) -> Bool {
        path.hasPrefix(root + "/")
    }

    static func marks(_ remote: RemoteTree) -> [PurgeScope: Set<String>] {
        var found: [PurgeScope: Set<String>] = [.disk: [], .all: []]
        for path in remote.keys where isMarker(path) {
            let pieces = path.split(separator: "/")
            guard pieces.count == 3, let scope = PurgeScope(rawValue: String(pieces[1])) else { continue }
            found[scope, default: []].insert(String(pieces[2]))
        }
        return found
    }

    static func content(_ request: PurgeRequest, id: String, host: String) -> Data {
        let object: [String: Any] = ["id": id, "scope": request.scope.rawValue, "title": request.title, "by": host,
                                     "at": Int64(Date().timeIntervalSince1970 * 1000)]
        return RecordRules.encode(object) ?? Data("{}".utf8)
    }

    static func ids(_ row: SessionRow, _ scope: PurgeScope) -> [String] {
        (scope == .disk ? Array(row.transcripts) : Array(row.transcripts) + Array(row.sessions)).sorted()
    }

    func requests() -> [PurgeRequest] {
        guard let data = try? Data(contentsOf: requestsFile) else { return [] }
        return (try? JSONDecoder().decode([PurgeRequest].self, from: data)) ?? []
    }

    func save(_ requests: [PurgeRequest]) {
        try? FileOps.ensureDirectory(paths.state)
        if requests.isEmpty {
            try? FileManager.default.removeItem(at: requestsFile)
        } else {
            try? JSONEncoder().encode(requests).write(to: requestsFile, options: .atomic)
        }
    }

    func add(_ request: PurgeRequest) {
        save(requests() + [request])
    }

    func place(_ rows: [SessionRow], scope: PurgeScope, claudeRunning: Bool) -> (requests: [PurgeRequest], problems: [String]) {
        let copies = scope == .disk ? rows.flatMap { row in row.aside.sorted().map { Assignment(row: row.id, account: $0, on: false) } } : []
        var problems: [String] = []
        var held = Set<String>()
        if !copies.isEmpty {
            do {
                let result = try Assigner(paths: paths).apply(copies, claudeRunning: claudeRunning)
                problems = result.problems
                held = Set(result.failed.map(\.row))
            } catch {
                return ([], [error.localizedDescription])
            }
        }
        return (rows.filter { !held.contains($0.id) }.map { PurgeRequest(scope: scope, ids: Purger.ids($0, scope), title: $0.title) }, problems)
    }

    private var realHome: Bool {
        paths.root.standardizedFileURL.path == FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
    }

    func discard(_ url: URL) -> Bool {
        guard FileOps.info(url.path) != nil else { return false }
        if realHome, (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil { return true }
        let folder = paths.trash.appendingPathComponent("purged", isDirectory: true).appendingPathComponent(FileOps.stamp(), isDirectory: true)
        try? FileOps.ensureDirectory(folder)
        return (try? FileManager.default.moveItem(at: url, to: folder.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent))) != nil
    }

    private func discardFollowing(_ url: URL, directory: Bool) -> Int {
        var count = 0
        if let target = layout.follow(url, directory: directory), discard(target) { count += 1 }
        if discard(url) { count += 1 }
        return count
    }

    func removeLocal(transcripts: Set<String>, sessions: Set<String>, live: Set<String>, context: RecordContext) -> PurgeResult {
        var result = PurgeResult()
        guard !transcripts.isEmpty || !sessions.isEmpty else { return result }
        var deferred = live
        if !sessions.isEmpty {
            let records = RecordSync(paths: paths, layout: layout)
            let belongs = { (record: LocalRecord) -> Bool in
                (record.object["sessionId"] as? String).map(sessions.contains) ?? false
            }
            var touched = Set<URL>()
            var held = Set<String>()
            for record in records.load().values where belongs(record) {
                guard let account = RecordSync.identity(record.path)?.account, !context.holds(account), (try? records.park(record)) != nil else {
                    result.waiting += 1
                    held.insert(record.object["sessionId"] as? String ?? "")
                    deferred.formUnion(RecordRules.transcripts(record.object))
                    continue
                }
                touched.insert(record.url.deletingLastPathComponent())
            }
            for record in records.loadParked().values where belongs(record) && !held.contains(record.object["sessionId"] as? String ?? "") {
                if discard(record.url) { result.records += 1 }
            }
            for folder in touched where !context.holds(folder.deletingLastPathComponent().lastPathComponent) {
                records.refreshArchiveIndex(folder)
            }
        }
        let folders = FileOps.names(in: paths.projects).map { paths.projects.appendingPathComponent($0, isDirectory: true) }
        for id in transcripts.sorted() where !deferred.contains(id) {
            for folder in folders {
                result.files += discardFollowing(folder.appendingPathComponent("\(id).jsonl"), directory: false)
                result.files += discardFollowing(folder.appendingPathComponent(id, isDirectory: true), directory: true)
            }
            result.files += discardFollowing(paths.fileHistory.appendingPathComponent(id, isDirectory: true), directory: true)
        }
        return result
    }
}
