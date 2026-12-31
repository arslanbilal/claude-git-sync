import Foundation

/// Sessions and folders the user keeps on this Mac only: they are neither pushed nor pulled.
/// A mark is a transcript id, a `local_…` session id or an absolute folder path.
struct KeptHere {
    let paths: AppPaths
    let layout: Layout

    private var file: URL { paths.state.appendingPathComponent("kept-here.json") }

    init(paths: AppPaths) {
        self.paths = paths
        layout = Layout(paths: paths)
    }

    // An unreadable list stops the sync: treating it as empty would push what the user asked to keep here.
    func marks() throws -> Set<String> {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        do {
            return try JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: file))
        } catch {
            throw Failure(say("The list of sessions kept on this Mac couldn't be read: \(file.path)", "Bu Mac'te kalan oturumların listesi okunamadı: \(file.path)"))
        }
    }

    func set(_ names: Set<String>, kept: Bool) throws {
        let marks = try kept ? marks().union(names) : marks().subtracting(names)
        try FileOps.ensureDirectory(paths.state)
        try JSONEncoder().encode(marks.sorted()).write(to: file, options: .atomic)
    }

    static func names(_ row: SessionRow) -> Set<String> {
        row.transcripts.union(row.sessions)
    }

    /// The marked folder that holds `path`; the home folder only stands for itself, not for everything under it.
    func folder(of path: String, _ marks: Set<String>) -> String? {
        marks.first { $0.hasPrefix("/") && (path == $0 || ($0 != paths.home && path.hasPrefix($0 + "/"))) }
    }

    func attach(_ rows: inout [SessionRow], _ marks: Set<String>) {
        var kept = Set<String>()
        for index in rows.indices {
            let row = rows[index]
            guard !marks.isDisjoint(with: KeptHere.names(row)) || folder(of: row.folder, marks) != nil || row.parent.map(kept.contains) ?? false else { continue }
            rows[index].keptHere = true
            kept.insert(row.id)
        }
    }

    /// Every transcript and session id the sync must leave alone, including ones created after the mark was set.
    func ids(local: [String: LocalFile], remote: RemoteTree, records: [String: Data]) throws -> Set<String> {
        var marks = try marks()
        guard !marks.isEmpty else { return [] }
        let folders = marks.filter { $0.hasPrefix("/") }.map { layout.canonicalKey(Layout.encode($0)) }
        if !folders.isEmpty {
            for path in Set(local.keys).union(remote.keys) {
                let pieces = path.split(separator: "/")
                guard pieces.count > 2, pieces[0] == "projects", let id = layout.session(of: path), !marks.contains(id) else { continue }
                // Folder names lose their slashes, so "a-b" may be "a/b" or a neighbour of "a"; the transcript itself says which.
                if folders.contains(String(pieces[1]))
                    || (Layout.mainTranscript(path) != nil && folders.contains { pieces[1].hasPrefix($0 + "-") }
                        && local[path].flatMap { FolderMaker.firstFolder($0.url) }.flatMap { folder(of: $0, marks) } != nil) {
                    marks.insert(id)
                }
            }
        }
        var rows = Assigner(paths: paths, adopts: false).rows()
        attach(&rows, marks)
        for row in rows where row.keptHere { marks.formUnion(KeptHere.names(row)) }
        for data in records.values {
            guard let object = RecordRules.decode(data) else { continue }
            let names = Set(RecordRules.transcripts(object) + [object["sessionId"] as? String].compactMap { $0 })
            if !marks.isDisjoint(with: names) { marks.formUnion(names) }
        }
        return marks.filter { !$0.hasPrefix("/") }
    }
}
