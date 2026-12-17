import Foundation

struct HiddenMark: Codable, Equatable {
    var hidden: Bool
    var at: Int64
}

struct HiddenAccounts {
    static let root = "\(Layout.recordsRoot)/accounts/"

    let paths: AppPaths

    private var file: URL { paths.state.appendingPathComponent("hidden-accounts.json") }

    static func owns(_ path: String) -> Bool {
        path.hasPrefix(root)
    }

    func marks() -> [String: HiddenMark] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String: HiddenMark].self, from: data)) ?? [:]
    }

    func ids() -> Set<String> {
        Set(marks().filter(\.value.hidden).keys)
    }

    private func save(_ marks: [String: HiddenMark]) {
        try? FileOps.ensureDirectory(paths.state)
        try? JSONEncoder().encode(marks).write(to: file, options: .atomic)
    }

    func set(_ account: String, hidden: Bool) {
        var marks = marks()
        marks[account] = HiddenMark(hidden: hidden, at: Int64(Date().timeIntervalSince1970 * 1000))
        save(marks)
    }

    func run(remote: RemoteTree, git: GitStore, layout: Layout) throws -> [Upload] {
        let mine = marks()
        var theirs: [String: HiddenMark] = [:]
        for (path, data) in try SmallFiles(paths: paths, layout: layout).read(HiddenAccounts.root, remote: remote, git: git, keep: true) {
            let account = path.dropFirst(HiddenAccounts.root.count).dropLast(5)
            if Layout.isSessionID(account), let mark = try? JSONDecoder().decode(HiddenMark.self, from: data) { theirs[String(account)] = mark }
        }
        let merged = mine.merging(theirs) { $1.at > $0.at ? $1 : $0 }
        if merged != mine { save(merged) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try merged.filter { theirs[$0.key] != $0.value }.sorted { $0.key < $1.key }.map { account, mark in
            let path = "\(HiddenAccounts.root)\(account).json"
            let data = try encoder.encode(mark)
            return Upload(path: path, file: nil, data: data, offset: 0, end: Int64(data.count), removes: (remote[path] ?? []).map(\.name), size: 0, mtime: 0)
        }
    }
}
