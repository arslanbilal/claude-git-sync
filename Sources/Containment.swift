import Foundation

struct Containment: Codable, Equatable {
    var inside: [String: [String]] = [:]
    var hosts: [String: [String]] = [:]
    var parts: [String: [String: Int64]] = [:]
    var at: Date?

    static func load(_ paths: AppPaths) -> Containment {
        guard let data = try? Data(contentsOf: paths.containmentFile) else { return Containment() }
        return (try? JSONDecoder().decode(Containment.self, from: data)) ?? Containment()
    }

    func sizes(_ paths: AppPaths, _ layout: Layout) -> [String: Int64] {
        guard !parts.isEmpty else { return [:] }
        let files = OriginSync(paths: paths, layout: layout).files()
        var found: [String: Int64] = [:]
        for id in Set(parts.values.flatMap(\.keys)) {
            found[id] = files[id].flatMap { FileOps.info((layout.follow($0) ?? $0).path)?.size }
        }
        return found
    }

    func unchanged(_ sessions: Set<String>, _ transcripts: Set<String>, _ sizes: [String: Int64]) -> Bool {
        sessions.contains { session in
            parts[session].map { seen in Set(seen.keys) == transcripts && seen.allSatisfy { sizes[$0.key] == $0.value } } ?? false
        }
    }

    func intact(_ sessions: Set<String>, _ transcripts: Set<String>, _ sizes: [String: Int64]) -> Bool {
        sessions.contains { session in
            parts[session].map { seen in Set(seen.keys).isSubset(of: transcripts) && seen.allSatisfy { (sizes[$0.key] ?? -1) >= $0.value } } ?? false
        }
    }
}

enum Holding: Equatable {
    case checking
    case held(String, Int)
    case together(String)
    case alone
}

struct ContainmentScan {
    static let rule = 1
    private static let gate = NSLock()

    private struct Entry: Codable {
        var size: Int64
        var mtime: Int64
        var read: Int64
        var edge: Data
        var keys: Data
        var tail: Data
    }

    private struct Store: Codable {
        var rule: Int
        var entries: [String: Entry]
    }

    let paths: AppPaths
    let layout: Layout

    private static let heads = ["user", "assistant", "attachment", "queue-operation"].map { Data("{\"type\":\"\($0)\"".utf8) }
    private static let typed = Data("{\"type\":\"".utf8)

    static func human(_ text: String) -> Bool {
        var rest = text
        for tag in ["system-reminder", "task-notification"] where rest.contains("<\(tag)>") {
            rest = rest.replacingOccurrences(of: "<\(tag)>[\\s\\S]*?</\(tag)>", with: "", options: .regularExpression)
        }
        rest = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        return !rest.isEmpty && !rest.hasPrefix("[Request interrupted by user")
    }

    private static func human(_ content: Any?) -> Bool {
        if let text = content as? String { return human(text) }
        guard let blocks = content as? [Any] else { return content != nil && !(content is NSNull) }
        var text = ""
        for block in blocks {
            guard let block = block as? [String: Any], block["type"] as? String == "text", let piece = block["text"] as? String else { return true }
            text += piece + "\n"
        }
        return human(text)
    }

    static func spoken(_ line: Data) -> String? {
        if line.starts(with: typed), !heads.contains(where: { line.starts(with: $0) }) { return nil }
        let itself = { "=" + GitHash.blob(line) }
        guard let object = RecordRules.decode(line) else { return itself() }
        let id = object["uuid"] as? String
        switch object["type"] as? String {
        case "assistant":
            guard let message = object["message"] as? [String: Any], message["model"] as? String != "<synthetic>" else { return nil }
            return id ?? itself()
        case "user":
            guard object["isMeta"] as? Bool != true, human((object["message"] as? [String: Any])?["content"]) else { return nil }
            return id ?? itself()
        case "attachment":
            guard let attachment = object["attachment"] as? [String: Any], let type = attachment["type"] as? String else { return nil }
            if type == "queued_command" { return human(attachment["prompt"]) ? id ?? itself() : nil }
            return type == "file" || type == "inlined_image_paths" ? id ?? itself() : nil
        case "queue-operation":
            guard object["operation"] as? String == "enqueue", let content = object["content"] as? String, human(content) else { return nil }
            return "queue " + (object["timestamp"] as? String ?? "") + " " + content
        default:
            return nil
        }
    }

    private static func key(_ text: String) -> UInt64 {
        text.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }

    private static func add(_ line: Data, to keys: inout Data) {
        guard !line.allSatisfy({ $0 == 32 || $0 == 13 }), let found = spoken(line) else { return }
        withUnsafeBytes(of: key(found)) { keys.append(contentsOf: $0) }
    }

    private static func numbers(_ data: Data) -> Set<UInt64> {
        var found = Set<UInt64>()
        data.withUnsafeBytes { raw in
            for offset in stride(from: 0, to: raw.count - 7, by: 8) { found.insert(raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self)) }
        }
        return found
    }

    private func scan(_ url: URL, _ earlier: Entry?, _ advance: (Int64) -> Void) -> Entry? {
        guard let info = FileOps.info(url.path) else { return nil }
        if let earlier, earlier.size == info.size, earlier.mtime == info.mtime { return earlier }
        var entry = Entry(size: info.size, mtime: info.mtime, read: 0, edge: Data(), keys: Data(), tail: Data())
        if let earlier, earlier.read <= info.size, !earlier.edge.isEmpty,
           let edge = try? FileOps.read(url, offset: earlier.read - Int64(earlier.edge.count), length: Int64(earlier.edge.count)), edge == earlier.edge {
            entry.read = earlier.read
            entry.keys = earlier.keys
            entry.edge = earlier.edge
        }
        guard let handle = try? FileHandle(forReadingFrom: url), (try? handle.seek(toOffset: UInt64(entry.read))) != nil else { return nil }
        defer { try? handle.close() }
        var rest = Data()
        while true {
            let chunk = autoreleasepool { (try? handle.read(upToCount: 8 << 20)) ?? Data() }
            if chunk.isEmpty { break }
            advance(Int64(chunk.count))
            rest.append(chunk)
            guard let end = rest.lastIndex(of: 10) else { continue }
            let whole = rest[...end]
            for line in whole.split(separator: 10) {
                autoreleasepool { ContainmentScan.add(Data(line), to: &entry.keys) }
            }
            entry.read += Int64(whole.count)
            entry.edge = Data(whole.suffix(64))
            rest = Data(rest[rest.index(after: end)...])
        }
        ContainmentScan.add(rest, to: &entry.tail)
        return entry
    }

    func refresh(progress: ((Double) -> Void)? = nil) {
        ContainmentScan.gate.lock()
        defer { ContainmentScan.gate.unlock() }
        let rows = Assigner(paths: paths).rows()
        let files = OriginSync(paths: paths, layout: layout).files()
        let cache = paths.state.appendingPathComponent("messages.json")
        let kept = (try? Data(contentsOf: cache)).flatMap { try? JSONDecoder().decode(Store.self, from: $0) }
        let stored = kept.flatMap { $0.rule == ContainmentScan.rule ? $0.entries : nil } ?? [:]
        let wanted = Set(rows.flatMap(\.transcripts)).filter { files[$0] != nil }.sorted()
        let total = wanted.reduce(Int64(0)) { sum, id in
            guard let url = files[id], let info = FileOps.info((layout.follow(url) ?? url).path) else { return sum }
            guard let earlier = stored[id] else { return sum + info.size }
            if earlier.size == info.size, earlier.mtime == info.mtime { return sum }
            return sum + info.size - (earlier.read <= info.size ? earlier.read : 0)
        }
        var entries: [String: Entry] = [:]
        var done: Int64 = 0
        var shown = -1
        let lock = NSLock()
        let advance = { (bytes: Int64) in
            lock.lock()
            done += bytes
            let percent = total > 0 ? min(99, Int(done * 100 / total)) : 99
            let fresh = percent > shown
            if fresh { shown = percent }
            lock.unlock()
            if fresh { progress?(Double(percent) / 100) }
        }
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = max(2, ProcessInfo.processInfo.activeProcessorCount - 2)
        queue.qualityOfService = .userInitiated
        for id in wanted {
            queue.addOperation {
                guard let url = files[id], let entry = self.scan(self.layout.follow(url) ?? url, stored[id], advance) else { return }
                lock.lock()
                entries[id] = entry
                lock.unlock()
            }
        }
        queue.waitUntilAllOperationsAreFinished()
        try? FileOps.ensureDirectory(paths.state)
        let same = stored.count == entries.count && entries.allSatisfy { id, entry in
            stored[id].map { $0.size == entry.size && $0.mtime == entry.mtime } ?? false
        }
        if !same { try? JSONEncoder().encode(Store(rule: ContainmentScan.rule, entries: entries)).write(to: cache, options: .atomic) }
        let talks = rows.map { row in row.transcripts.reduce(into: Set<UInt64>()) { found, id in entries[id].map { found.formUnion(ContainmentScan.numbers($0.keys + $0.tail)) } } }
        var made = Containment()
        made.at = Date()
        let note = { (row: SessionRow) in
            let seen = row.transcripts.reduce(into: [String: Int64]()) { found, id in found[id] = entries[id]?.size }
            for session in row.sessions { made.parts[session] = seen }
        }
        for (index, row) in rows.enumerated() {
            let mine = talks[index]
            guard !mine.isEmpty, row.transcripts.allSatisfy({ entries[$0] != nil }) else { continue }
            let around = rows.indices.filter { $0 != index && talks[$0].count >= mine.count && mine.isSubset(of: talks[$0]) }
                .sorted { (talks[$0].count, rows[$1].id) > (talks[$1].count, rows[$0].id) }
            guard !around.isEmpty else { continue }
            let born = (row.created ?? .max, row.id)
            let above = around.filter { talks[$0].count > mine.count || (rows[$0].created ?? .max, rows[$0].id) < born }
            note(row)
            around.forEach { note(rows[$0]) }
            for session in row.sessions {
                made.inside[session] = around.flatMap { rows[$0].sessions.sorted() }
                if !above.isEmpty { made.hosts[session] = above.flatMap { rows[$0].sessions.sorted() } }
            }
        }
        try? JSONEncoder().encode(made).write(to: paths.containmentFile, options: .atomic)
    }

    private func sides(_ transcripts: Set<String>) -> [(url: URL, size: Int64)] {
        let files = OriginSync(paths: paths, layout: layout).files()
        var found: [(URL, Int64)] = []
        for id in transcripts.sorted() {
            var folders = [paths.fileHistory.appendingPathComponent(id, isDirectory: true)]
            if let url = files[id] { folders.append(url.deletingLastPathComponent().appendingPathComponent(id, isDirectory: true)) }
            for folder in folders.map({ layout.follow($0, directory: true) ?? $0 }) {
                let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])
                while let url = walker?.nextObject() as? URL {
                    guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), values.isRegularFile == true,
                          url.lastPathComponent != "custom-title.json" else { continue }
                    found.append((url, Int64(values.fileSize ?? 0)))
                }
            }
        }
        return found
    }

    func holdings(_ ids: [String]) -> [String: Holding] {
        refresh()
        let rows = Assigner(paths: paths).rows()
        let inside = Containment.load(paths).inside
        let found = ids.map { id in (id, rows.first { $0.id == id || $0.transcripts.contains(id) }) }
        let doomed = Set(found.compactMap { $0.1?.id })
        return Dictionary(found.map { id, row in (id, row.map { holding($0, rows, inside, doomed) } ?? .alone) }, uniquingKeysWith: { first, _ in first })
    }

    private func holding(_ row: SessionRow, _ rows: [SessionRow], _ inside: [String: [String]], _ doomed: Set<String>) -> Holding {
        let around = row.sessions.sorted().flatMap { inside[$0] ?? [] }.compactMap { session in rows.first { $0.sessions.contains(session) } }
        let holders = around.filter { !doomed.contains($0.id) }
        guard let holder = holders.first(where: { $0.id == row.parent }) ?? holders.first(where: { !$0.on.isEmpty }) ?? holders.first else {
            return around.first { $0.id != row.id }.map { .together($0.title) } ?? .alone
        }
        let there = Dictionary(grouping: sides(holder.transcripts), by: \.size)
        var hashes: [String: String] = [:]
        let hash = { (url: URL) -> String in
            if let known = hashes[url.path] { return known }
            let made = (try? Data(contentsOf: url, options: .alwaysMapped)).map(GitHash.blob) ?? "?" + url.path
            hashes[url.path] = made
            return made
        }
        let missing = sides(row.transcripts).filter { side in
            let mine = hash(side.url)
            return !(there[side.size] ?? []).contains { hash($0.url) == mine }
        }
        return .held(holder.title, missing.count)
    }
}
