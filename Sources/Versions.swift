import Foundation

struct MacVersion: Codable, Equatable, Identifiable {
    var host: String
    var version: String
    var built: String
    var system: String

    var id: String { host }

    static func here(_ host: String) -> MacVersion {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let patch = system.patchVersion > 0 ? ".\(system.patchVersion)" : ""
        return MacVersion(host: host, version: Log.number, built: Log.built ?? "", system: "\(system.majorVersion).\(system.minorVersion)\(patch)")
    }
}

struct VersionSync {
    static let root = "\(Layout.recordsRoot)/macs/"

    let paths: AppPaths
    let layout: Layout

    static func owns(_ path: String) -> Bool {
        path.hasPrefix(root)
    }

    private var file: URL { paths.scoped("macs") }

    func load() -> [MacVersion] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([MacVersion].self, from: data)) ?? []
    }

    func run(remote: RemoteTree, git: GitStore, host: String) throws -> [Upload] {
        let mine = MacVersion.here(host)
        let path = "\(VersionSync.root)\(host).json"
        var all: [String: MacVersion] = [:]
        for data in try SmallFiles(paths: paths, layout: layout).read(VersionSync.root, remote: remote, git: git, keep: true).values {
            if let version = try? JSONDecoder().decode(MacVersion.self, from: data) { all[version.host] = version }
        }
        let known = all[host]
        all[host] = mine
        try? JSONEncoder().encode(all.values.sorted { $0.host < $1.host }).write(to: file, options: .atomic)
        guard known != mine else { return [] }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(mine)
        return [Upload(path: path, file: nil, data: data, offset: 0, end: Int64(data.count), removes: (remote[path] ?? []).map(\.name), size: 0, mtime: 0)]
    }
}
