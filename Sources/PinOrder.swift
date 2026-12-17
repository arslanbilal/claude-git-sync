import Foundation

struct PinOrderMemory: Codable, Equatable {
    var shared: [String]
    var local: [String]
    var oid: String?
    var unsent: Bool? = nil
}

struct ClaudeSidebar {
    let file: URL

    func order() -> [String]? {
        guard let data = try? Data(contentsOf: file), let object = RecordRules.decode(data),
              let preferences = object["preferences"] as? [String: Any], let stored = preferences["epitaxyPrefs"] as? [String: Any] else { return nil }
        let slice = stored["dframe-local-slice"] as? [String: Any]
        return (slice?["pinnedOrder"] as? [Any])?.compactMap { $0 as? String } ?? []
    }
}

struct PinOrder {
    let paths: AppPaths
    let layout: Layout

    static let path = "\(Layout.recordsRoot)/pins/order.json"
    static let prefix = "code:local_"

    static func content(_ order: [String]) -> Data {
        RecordRules.encode(["order": order]) ?? Data("{\"order\":[]}".utf8)
    }

    static func decode(_ data: Data) -> [String]? {
        (RecordRules.decode(data)?["order"] as? [Any])?.compactMap { $0 as? String }
    }

    static func merge(_ primary: [String], _ secondary: [String]) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for item in primary where seen.insert(item).inserted { result.append(item) }
        for (position, item) in secondary.enumerated() where seen.insert(item).inserted {
            let anchor = secondary[..<position].last { result.contains($0) }
            result.insert(item, at: anchor.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        }
        return result
    }

    static func sessions(_ keys: [String]) -> [String] {
        keys.compactMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil }
    }

    func run(remote: RemoteTree, git: GitStore, memory: PinOrderMemory?, pinned: [String: Bool],
             activity: [String: Int64]) -> (uploads: [Upload], memory: PinOrderMemory?) {
        let sidebar = ClaudeSidebar(file: paths.records.deletingLastPathComponent().appendingPathComponent("claude_desktop_config.json"))
        let local = sidebar.order().map(PinOrder.sessions) ?? memory?.local ?? []
        let parts = remote[PinOrder.path] ?? []
        var shared: [String]?
        if !parts.isEmpty {
            if let memory, parts.count == 1, memory.oid == parts[0].oid {
                shared = memory.shared
            } else if parts.count == 1, let data = try? RecordSync(paths: paths, layout: layout).fetchContents([PinOrder.path: parts], git)[PinOrder.path] {
                shared = PinOrder.decode(data)
            }
            guard shared != nil else { return ([], memory) }
        }
        let localChanged = memory.map { $0.unsent == true || $0.local != local } ?? (shared == nil)
        var order = localChanged ? PinOrder.merge(local, shared ?? []) : PinOrder.merge(shared ?? [], local)
        let listed = Set(order)
        order += activity.keys.filter { pinned[$0] == true && !listed.contains($0) }.sorted { (activity[$0] ?? 0, $1) > (activity[$1] ?? 0, $0) }
        order = order.filter { pinned[$0] == true }
        var uploads: [Upload] = []
        if order != (shared ?? []) {
            let data = PinOrder.content(order)
            uploads.append(Upload(path: PinOrder.path, file: nil, data: data, offset: 0, end: Int64(data.count), removes: parts.map(\.name), size: 0, mtime: 0))
        }
        let oid = uploads.isEmpty ? parts.first?.oid : GitHash.blob(PinOrder.content(order))
        return (uploads, PinOrderMemory(shared: order, local: local, oid: oid, unsent: localChanged && !uploads.isEmpty ? true : nil))
    }
}
