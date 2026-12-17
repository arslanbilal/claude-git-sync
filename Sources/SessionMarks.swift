import Foundation

struct SessionMarks {
    let paths: AppPaths
    let layout: Layout

    static let root = "\(Layout.recordsRoot)/marks"

    static func path(host: String, record: String) -> String? {
        guard let identity = RecordSync.identity(record) else { return nil }
        return "\(root)/\(host)/\(identity.account)/\(identity.organization)/local_\(identity.session).json"
    }

    static func sidebarPath(host: String) -> String {
        "\(root)/\(host)/sidebar.json"
    }

    static func owns(_ path: String) -> Bool {
        path.hasPrefix(root + "/")
    }

    static func session(of path: String) -> String? {
        let pieces = path.split(separator: "/", omittingEmptySubsequences: false)
        guard owns(path), pieces.count == 6, pieces[5].hasPrefix("local_"), pieces[5].hasSuffix(".json") else { return nil }
        let session = pieces[5].dropFirst(6).dropLast(5)
        return Layout.isSessionID(session) ? String(session) : nil
    }

    static func fields(_ object: [String: Any], home: String) -> [String: Any] {
        RecordRules.swapPrefix(object.filter { RecordRules.isAccountBound($0.key) }, from: home, to: RecordRules.placeholder)
    }

    func sidebar() -> [String: Any]? {
        let file = paths.records.deletingLastPathComponent().appendingPathComponent("claude_desktop_config.json")
        guard let data = try? Data(contentsOf: file), let object = RecordRules.decode(data),
              let preferences = object["preferences"] as? [String: Any], let stored = preferences["epitaxyPrefs"] as? [String: Any] else { return nil }
        return stored.filter { $0.key.hasPrefix("dframe-") || $0.key.hasPrefix("starred-") }
    }

    func run(remote: RemoteTree, host: String, skip: Set<String> = []) -> [Upload] {
        let records = RecordSync(paths: paths, layout: layout)
        var wanted: [String: [String: Any]] = [:]
        for record in Array(records.loadParked().values) + Array(records.load().values) {
            guard let path = SessionMarks.path(host: host, record: record.path),
                  !((record.object["sessionId"] as? String).map(skip.contains) ?? false) else { continue }
            wanted[path] = SessionMarks.fields(record.object, home: paths.home)
        }
        if let sidebar = sidebar() { wanted[SessionMarks.sidebarPath(host: host)] = sidebar }
        var uploads: [Upload] = []
        for (path, object) in wanted.sorted(by: { $0.key < $1.key }) {
            let parts = remote[path] ?? []
            guard !(object.isEmpty && parts.isEmpty), let data = RecordRules.encode(object),
                  !(parts.count == 1 && parts[0].oid == GitHash.blob(data)) else { continue }
            uploads.append(Upload(path: path, file: nil, data: data, offset: 0, end: Int64(data.count), removes: parts.map(\.name), size: 0, mtime: 0))
        }
        return uploads
    }
}
