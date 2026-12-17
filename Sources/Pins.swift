import Foundation

struct PinSync {
    let paths: AppPaths
    let layout: Layout

    private static let root = "\(Layout.recordsRoot)/pins"

    static func content(_ pinned: Bool) -> Data {
        Data("{\"pinned\":\(pinned)}".utf8)
    }

    static func path(_ session: String) -> String {
        "\(root)/local_\(session).json"
    }

    static func session(of path: String) -> String? {
        guard path.hasPrefix(root + "/local_"), path.hasSuffix(".json") else { return nil }
        let session = path.dropFirst(root.count + 7).dropLast(5)
        return Layout.isSessionID(session) ? String(session) : nil
    }

    static func states(_ remote: RemoteTree) -> [String: Bool] {
        let known = [GitHash.blob(content(true)): true, GitHash.blob(content(false)): false]
        var found: [String: Bool] = [:]
        for (path, parts) in remote {
            guard let session = session(of: path), let pinned = parts.last.flatMap({ known[$0.oid] }) else { continue }
            found[session] = pinned
        }
        return found
    }

    static func decide(shared: Bool?, copies: [(now: Bool, before: Bool?)]) -> Bool {
        let truth = shared ?? false
        if copies.contains(where: { $0.before != nil && $0.now != $0.before && $0.now != truth }) { return !truth }
        if let shared { return shared }
        let known = copies.filter { $0.before != nil }
        return (known.isEmpty ? copies : known).contains { $0.now }
    }

    func run(remote: RemoteTree, index: LocalIndex, report: inout SyncReport, context: RecordContext,
             skip: Set<String> = []) -> (uploads: [Upload], pins: [String: Bool], wanted: [String: Bool], activity: [String: Int64]) {
        let records = RecordSync(paths: paths, layout: layout)
        var groups: [String: [LocalRecord]] = [:]
        for record in records.load().values {
            guard let identity = RecordSync.identity(record.path), !skip.contains("local_" + identity.session) else { continue }
            groups[identity.session, default: []].append(record)
        }
        let shared = PinSync.states(remote)
        let before = index.pins ?? [:]
        let stamp = FileOps.stamp()
        var pins: [String: Bool] = [:]
        var decided: [String: Bool] = [:]
        var activity: [String: Int64] = [:]
        var uploads: [Upload] = []
        for (session, group) in groups.sorted(by: { $0.key < $1.key }) {
            let wanted = PinSync.decide(shared: shared[session], copies: group.map { (RecordRules.isPinned($0.object), before[$0.path]) })
            decided[session] = wanted
            activity[session] = group.flatMap { record in ["lastActivityAt", "workedElsewhereAt"].compactMap { (record.object[$0] as? NSNumber)?.int64Value } }.max() ?? 0
            for record in group.sorted(by: { $0.path < $1.path }) {
                let now = RecordRules.isPinned(record.object)
                pins[record.path] = now
                guard now != wanted, let account = RecordSync.identity(record.path)?.account else { continue }
                if context.holds(account) {
                    report.recordsWaiting += 1
                    continue
                }
                records.snapshot(stamp)
                var desired = record.object
                desired["isStarred"] = wanted
                desired["pinCopyId"] = nil
                do {
                    try records.write(desired, to: record.url, replacing: record.mtime)
                    pins[record.path] = wanted
                    report.recordsShared += 1
                    report.accounts[account, default: AccountActivity()].updated += 1
                } catch {
                    report.problems.append("\(record.path): \(error.localizedDescription)")
                }
            }
            guard wanted != (shared[session] ?? false) else { continue }
            let path = PinSync.path(session)
            let data = PinSync.content(wanted)
            uploads.append(Upload(path: path, file: nil, data: data, offset: 0, end: Int64(data.count), removes: (remote[path] ?? []).map(\.name), size: 0, mtime: 0))
        }
        return (uploads, pins, decided, activity)
    }
}
