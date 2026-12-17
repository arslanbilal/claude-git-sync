import Foundation

struct ContextUse: Equatable {
    var tokens: Int64
    var model: String?
    var limit: Int64?
    var at: String?
    var compactions = 0
    var justCompacted = false

    var share: Double? {
        limit.map { Double(tokens) / Double($0) }
    }

    private static let million = ["claude-fable-5", "claude-mythos-5", "claude-opus-5", "claude-sonnet-5", "claude-haiku-5",
                                  "claude-opus-4-8", "claude-opus-4-7", "claude-opus-4-6", "claude-sonnet-4-6"]
    private static let small = ["claude-haiku-4-5"]

    static func limit(_ model: String) -> Int64? {
        if model.hasSuffix("[1m]") { return 1_000_000 }
        let matches = { (name: String) in model == name || model.hasPrefix(name + "-") }
        if million.contains(where: matches) { return 1_000_000 }
        return small.contains(where: matches) ? 200_000 : nil
    }

    private static func total(_ usage: [String: Any]) -> Int64 {
        let last = (usage["iterations"] as? [Any])?.compactMap { $0 as? [String: Any] }.last ?? usage
        return ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"]
            .reduce(0) { $0 + ((last[$1] as? NSNumber)?.int64Value ?? 0) }
    }

    static func read(_ url: URL) -> ContextUse? {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        let newline = Data([10])
        let answer = Data("\"assistant\"".utf8)
        let boundary = Data("\"subtype\":\"compact_boundary\"".utf8)
        var found: ContextUse?
        var end = data.endIndex
        while end > data.startIndex {
            let start = data.range(of: newline, options: .backwards, in: data.startIndex..<end)?.upperBound ?? data.startIndex
            let line = start..<end
            end = start > data.startIndex ? start - 1 : data.startIndex
            guard !line.isEmpty, data.range(of: answer, in: line) != nil || data.range(of: boundary, in: line) != nil,
                  let object = RecordRules.decode(Data(data[line])) else { continue }
            if object["type"] as? String == "system", object["subtype"] as? String == "compact_boundary", found == nil {
                guard let tokens = ((object["compactMetadata"] as? [String: Any])?["postTokens"] as? NSNumber)?.int64Value else { continue }
                found = ContextUse(tokens: tokens, at: object["timestamp"] as? String, justCompacted: true)
                continue
            }
            guard object["type"] as? String == "assistant", object["isSidechain"] as? Bool != true, let message = object["message"] as? [String: Any],
                  let model = message["model"] as? String, model != "<synthetic>", let usage = message["usage"] as? [String: Any] else { continue }
            let tokens = total(usage)
            guard tokens > 0 else { continue }
            if found == nil { found = ContextUse(tokens: tokens, at: object["timestamp"] as? String) }
            found?.model = model
            break
        }
        guard var use = found else { return nil }
        use.limit = use.model.flatMap(limit)
        if let limit = use.limit, use.tokens > limit * 11 / 10 { use.limit = nil }
        var from = data.startIndex
        while let next = data.range(of: boundary, in: from..<data.endIndex) {
            use.compactions += 1
            from = next.upperBound
        }
        return use
    }
}
