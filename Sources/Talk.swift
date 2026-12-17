import Foundation

enum Talk {
    static let probe: Int64 = 4 << 20
    static let peek: Int64 = 256 << 10

    private static let spoken: Set<String> = ["user", "assistant", "system", "attachment"]

    static func key(_ line: Data) -> String? {
        guard let object = RecordRules.decode(line) else { return "?" + GitHash.blob(line) }
        if let id = object["uuid"] as? String { return id }
        let type = object["type"] as? String ?? ""
        if spoken.contains(type) { return "=" + GitHash.blob(line) }
        if type == "queue-operation", object["operation"] as? String == "enqueue",
           let content = object["content"] as? String, !content.hasPrefix("<") { return "=" + GitHash.blob(line) }
        return nil
    }

    static func keys(_ data: Data) -> Set<String> {
        var found = Set<String>()
        for line in data.split(separator: 10) where !line.allSatisfy({ $0 == 32 || $0 == 13 }) {
            if let key = key(Data(line)) { found.insert(key) }
        }
        return found
    }

    static func keys(_ url: URL, from offset: Int64 = 0) throws -> Set<String> {
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw Failure(say("\(url.lastPathComponent) couldn't be read", "\(url.lastPathComponent) okunamadı")) }
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(offset))
        var found = Set<String>()
        var rest = Data()
        while true {
            let chunk = try autoreleasepool { try handle.read(upToCount: 16 << 20) ?? Data() }
            if chunk.isEmpty { break }
            rest.append(chunk)
            guard let end = rest.lastIndex(of: 10) else { continue }
            autoreleasepool { found.formUnion(keys(Data(rest[rest.startIndex..<end]))) }
            rest = Data(rest[rest.index(after: end)...])
        }
        found.formUnion(keys(rest))
        return found
    }

    static func isQuiet(_ path: String) -> Bool {
        path.hasPrefix("file-history/") || path.contains("/tool-results/")
    }
}
