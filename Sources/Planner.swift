import Foundation

struct Upload {
    var path: String
    var file: URL?
    var data: Data?
    var offset: Int64
    var end: Int64
    var kept: [Part] = []
    var links: [Part] = []
    var removes: [String] = []
    var size: Int64
    var mtime: Int64
    var archived: Bool? = nil
    /// The hash of every part searched for access tokens, by offset; only those very bytes may be pushed.
    var searched: [Int64: String] = [:]

    var bytes: Int64 { end - offset }
    var isBare: Bool { file == nil && data == nil && links.isEmpty }
}

enum DownloadMode {
    case create
    case extend
    case rebase
}

struct Download {
    var path: String
    var target: URL
    var mode: DownloadMode
    var seed: URL?
    var parts: [Part]
    var matched: Int
    var offset: Int64
    var localSize: Int64
    var localMtime: Int64

    var wanted: ArraySlice<Part> { parts[matched...] }
    var bytes: Int64 { wanted.reduce(0) { $0 + $1.length } }
}

struct Diverged {
    var path: String
    var file: LocalFile
    var parts: [Part]
    var matched: Int
    var offset: Int64
}

struct Plan {
    var uploads: [Upload] = []
    var downloads: [Download] = []
    var diverged: [Diverged] = []
    var unreadable: [String] = []
    var live: [String] = []
    var entries: [String: IndexEntry] = [:]
    var forgotten: [String] = []
    var matched = 0
}

enum Relation {
    case identical
    case ahead(Int64)
    case behind(Int, Int64)
    case diverged(Int, Int64)
    case unreadable
}

struct Planner {
    let layout: Layout
    let forced: Set<String>
    var halted: () -> Bool = { false }

    private struct Candidate {
        var path: String
        var local: LocalFile
        var parts: [Part]
        var base: IndexEntry?
    }

    static func relate(_ file: LocalFile, _ parts: [Part], halted: () -> Bool = { false }) -> Relation {
        guard let handle = try? FileHandle(forReadingFrom: file.url) else { return .unreadable }
        defer { try? handle.close() }
        var offset: Int64 = 0
        for (index, part) in parts.enumerated() {
            if halted() { return .unreadable }
            if offset + part.length > file.size {
                return .behind(index, offset)
            }
            guard let data = try? FileOps.read(handle, part.length), Int64(data.count) == part.length else { return .unreadable }
            if GitHash.blob(data) != part.oid {
                return .diverged(index, offset)
            }
            offset += part.length
        }
        return offset == file.size ? .identical : .ahead(offset)
    }

    func sendableEnd(_ file: LocalFile, path: String, live: Set<String>) -> Int64 {
        guard path.hasSuffix(".jsonl"), file.size > 0, let session = layout.session(of: path), live.contains(session) else {
            return file.size
        }
        let window = min(file.size, 4 << 20)
        guard let tail = try? FileOps.read(file.url, offset: file.size - window, length: window),
              tail.last != 10, let index = tail.lastIndex(of: 10) else { return file.size }
        return file.size - window + Int64(index - tail.startIndex) + 1
    }

    private func isLive(_ path: String, _ live: Set<String>) -> Bool {
        layout.session(of: path).map(live.contains) ?? false
    }

    private func reachable(_ path: String) -> URL? {
        guard let url = layout.localURL(path) else { return nil }
        let pieces = path.split(separator: "/")
        if pieces[0] == "projects" && layout.canonicalKey(layout.localKey(String(pieces[1]))) != pieces[1] {
            return nil
        }
        return url
    }

    func plan(local: [String: LocalFile], remote: RemoteTree, index: LocalIndex, live: Set<String>) -> Plan {
        var plan = Plan()
        var candidates: [Candidate] = []
        let known = index.files.keys.filter { !layout.isRecord($0) }
        for path in Set(local.keys).union(remote.keys).union(known).sorted() {
            let base = index.files[path]
            switch (local[path], remote[path]) {
            case (nil, nil):
                plan.forgotten.append(path)
            case (let file?, nil):
                addUpload(&plan, path: path, file: file, from: 0, kept: [], removes: [], live: live)
            case (nil, let parts?):
                let place = reachable(path).map { layout.follow($0) ?? $0 }
                if let target = place, let info = FileOps.info(target.path), info.isRegular {
                    candidates.append(Candidate(path: path, local: LocalFile(url: target, size: info.size, mtime: info.mtime), parts: parts, base: base))
                } else if let base {
                    if !base.gone {
                        plan.entries[path] = IndexEntry(size: base.size, mtime: base.mtime, parts: base.parts, gone: true)
                    }
                } else if let target = place {
                    if isLive(path, live) {
                        plan.live.append(path)
                    } else {
                        plan.downloads.append(Download(path: path, target: target, mode: .create, seed: nil, parts: parts, matched: 0, offset: 0, localSize: 0, localMtime: 0))
                    }
                }
            case (let file?, let parts?):
                let tokens = parts.tokens
                if !forced.contains(path), let base, !base.gone, base.size == file.size, base.mtime == file.mtime, base.syncedLength == file.size {
                    if base.parts == tokens {
                        plan.matched += 1
                    } else if isLive(path, live) {
                        plan.live.append(path)
                    } else {
                        let common = zip(base.parts, tokens).prefix { $0 == $1 }.count
                        let offset = Array(parts.prefix(common)).totalLength
                        let mode: DownloadMode = common == base.parts.count ? .extend : .rebase
                        plan.downloads.append(Download(path: path, target: file.url, mode: mode, seed: file.url, parts: parts, matched: common, offset: offset, localSize: file.size, localMtime: file.mtime))
                    }
                } else {
                    candidates.append(Candidate(path: path, local: file, parts: parts, base: base))
                }
            }
        }
        var relations = [Relation](repeating: .unreadable, count: candidates.count)
        let lock = NSLock()
        let halted = halted
        DispatchQueue.concurrentPerform(iterations: candidates.count) { position in
            guard !halted() else { return }
            let relation = Planner.relate(candidates[position].local, candidates[position].parts, halted: halted)
            lock.lock()
            relations[position] = relation
            lock.unlock()
        }
        guard !halted() else { return plan }
        for (candidate, relation) in zip(candidates, relations) {
            settle(&plan, candidate, relation, live)
        }
        return plan
    }

    private func addUpload(_ plan: inout Plan, path: String, file: LocalFile, from offset: Int64, kept: [Part], removes: [String], live: Set<String>) {
        let end = sendableEnd(file, path: path, live: live)
        if end > offset || (file.size == 0 && kept.isEmpty) || (!removes.isEmpty && end >= offset) {
            plan.uploads.append(Upload(path: path, file: file.url, data: nil, offset: offset, end: end, kept: kept, removes: removes, size: file.size, mtime: file.mtime))
        } else if !kept.isEmpty {
            plan.entries[path] = IndexEntry(size: file.size, mtime: file.mtime, parts: kept.tokens, gone: false)
        }
    }

    private func settle(_ plan: inout Plan, _ candidate: Candidate, _ relation: Relation, _ live: Set<String>) {
        let (path, file, parts) = (candidate.path, candidate.local, candidate.parts)
        switch relation {
        case .unreadable:
            plan.unreadable.append(path)
        case .identical:
            plan.matched += 1
            plan.entries[path] = IndexEntry(size: file.size, mtime: file.mtime, parts: parts.tokens, gone: false)
        case .ahead(let offset):
            addUpload(&plan, path: path, file: file, from: offset, kept: parts, removes: [], live: live)
        case .behind(let matched, let offset):
            let remoteUnchanged = candidate.base.map { !$0.gone && $0.parts == parts.tokens } ?? false
            if remoteUnchanged && !path.hasSuffix(".jsonl") {
                addUpload(&plan, path: path, file: file, from: offset, kept: Array(parts.prefix(matched)), removes: parts.dropFirst(matched).map(\.name), live: live)
            } else if isLive(path, live) {
                plan.live.append(path)
            } else if forced.contains(path) {
                plan.diverged.append(Diverged(path: path, file: file, parts: parts, matched: matched, offset: offset))
            } else {
                plan.downloads.append(Download(path: path, target: file.url, mode: .extend, seed: file.url, parts: parts, matched: matched, offset: offset, localSize: file.size, localMtime: file.mtime))
            }
        case .diverged(let matched, let offset):
            let remoteUnchanged = candidate.base.map { !$0.gone && $0.parts == parts.tokens } ?? false
            if remoteUnchanged && Layout.mainTranscript(path) == nil {
                addUpload(&plan, path: path, file: file, from: offset, kept: Array(parts.prefix(matched)), removes: parts.dropFirst(matched).map(\.name), live: live)
            } else if isLive(path, live) {
                plan.live.append(path)
            } else {
                plan.diverged.append(Diverged(path: path, file: file, parts: parts, matched: matched, offset: offset))
            }
        }
    }
}
