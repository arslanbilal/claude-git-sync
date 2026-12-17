import Foundation

struct SmallFiles {
    private struct Kept: Codable {
        var oid: String
        var data: Data
    }

    let paths: AppPaths
    let layout: Layout

    func read(_ prefix: String, remote: RemoteTree, git: GitStore, keep: Bool) throws -> [String: Data] {
        let wanted = remote.filter { $0.key.hasPrefix(prefix) && $0.value.count == 1 }
        let file = paths.scoped("small-" + Layout.encode(prefix))
        let stored = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Kept].self, from: $0) } ?? [:]
        var found: [String: Data] = [:]
        var missing: [String: [Part]] = [:]
        for (path, parts) in wanted {
            if let kept = stored[path], kept.oid == parts[0].oid { found[path] = kept.data } else { missing[path] = parts }
        }
        for (path, data) in try RecordSync(paths: paths, layout: layout).fetchContents(missing, git) { found[path] = data }
        if keep, !missing.isEmpty || stored.count != wanted.count {
            let fresh = found.compactMap { path, data in wanted[path].map { (path, Kept(oid: $0[0].oid, data: data)) } }
            try? JSONEncoder().encode(Dictionary(uniqueKeysWithValues: fresh)).write(to: file, options: .atomic)
        }
        return found
    }
}
