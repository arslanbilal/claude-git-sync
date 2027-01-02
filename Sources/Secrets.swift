import CryptoKit
import Foundation

struct SecretHold: Codable, Equatable, Identifiable {
    var session: String
    var title: String
    var kinds: [String]
    var marks: [String]

    var id: String { session }
}

/// Finds access tokens of well-known services by their fixed prefixes, so a session holding one can be held back before it is pushed.
enum Secrets {
    struct Finding: Hashable {
        var kind: String
        /// SHA-256 of the token; the token itself is never stored, logged or shown.
        var mark: String
    }

    private struct Rule {
        var kind: String
        var prefix: [UInt8]
        var least: Int
        var extra: [UInt8]

        init(_ kind: String, _ prefix: String, _ least: Int, _ extra: String = "") {
            (self.kind, self.prefix, self.least, self.extra) = (kind, Array(prefix.utf8), least, Array(extra.utf8))
        }
    }

    private static let rules = ["ghp_", "gho_", "ghu_", "ghs_", "ghr_"].map { Rule("GitHub", $0, 36) } + [
        Rule("GitHub", "github_pat_", 60, "_"), Rule("GitLab", "glpat-", 20, "_-"),
        Rule("Anthropic", "sk-ant-", 40, "_-"), Rule("OpenAI", "sk-proj-", 40, "_-"),
        Rule("Stripe", "sk_live_", 24), Rule("Stripe", "rk_live_", 24), Rule("AWS", "AKIA", 16),
        Rule("Slack", "xoxb-", 24, "-"), Rule("Slack", "xoxp-", 24, "-"), Rule("npm", "npm_", 36),
        Rule("SSH/TLS", "-----BEGIN ", 64),
    ]
    /// Whether a prefix starts with this pair of bytes; most of the text is passed over with this one look.
    private static let starts: [Bool] = rules.reduce(into: Array(repeating: false, count: 1 << 16)) { $0[Int($1.prefix[0]) << 8 | Int($1.prefix[1])] = true }

    private static func isWord(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
    }

    /// Leaves out what ends before `after`, and with `more` to come what touches the end, since only its first half is here.
    static func find(_ data: Data, after: Int = 0, more: Bool = false) -> Set<Finding> {
        var found = Set<Finding>()
        let (rules, starts) = (rules, starts)
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            let count = bytes.count
            var at = 0
            while at + 1 < count {
                defer { at += 1 }
                guard starts[Int(bytes[at]) << 8 | Int(bytes[at + 1])] else { continue }
                // A letter just before means the middle of a longer word, unless it belongs to a JSON escape such as \n.
                if at > 0, isWord(bytes[at - 1]), !(at > 1 && bytes[at - 2] == 92) { continue }
                for rule in rules where at + rule.prefix.count + rule.least <= count && rule.prefix.indices.allSatisfy({ bytes[at + $0] == rule.prefix[$0] }) {
                    let start = at + rule.prefix.count
                    var end = start
                    if rule.kind == "SSH/TLS" {
                        guard let body = key(bytes, from: start) else { continue }
                        (at, end) = (body.lowerBound, body.upperBound)
                    } else {
                        while end < count, isWord(bytes[end]) || rule.extra.contains(bytes[end]) { end += 1 }
                        if rule.kind == "AWS", end - start != rule.least { continue }
                    }
                    let token = Data(bytes[at..<end])
                    // Placeholders in docs and examples: ghp_xxxxxxxx, AKIAIOSFODNN7EXAMPLE.
                    guard end - start >= rule.least, Set(bytes[start..<end]).count >= 10, token.range(of: Data("EXAMPLE".utf8)) == nil else { continue }
                    if end > after, !(more && end == count) { found.insert(Finding(kind: rule.kind, mark: SHA256.hash(data: token).map { String(format: "%02x", $0) }.joined())) }
                    at = end - 1
                    break
                }
            }
        }
        return found
    }

    /// The body of a PEM private key: from after its first line to the dashes that close it.
    private static func key(_ bytes: UnsafeRawBufferPointer, from start: Int) -> Range<Int>? {
        let title = Data(bytes[start..<min(start + 40, bytes.count)])
        guard let line = title.range(of: Data("PRIVATE KEY-----".utf8)) else { return nil }
        let body = start + line.upperBound
        var end = body
        while end < bytes.count, end - body < reach, bytes[end] != 45 { end += 1 }
        return end - body >= 64 ? body..<end : nil
    }

    private static let reach = 16 << 10

    /// Searches an upload in the parts it will be pushed in. A little of what comes before each is read too, for a token that began there.
    static func find(_ upload: inout Upload, parts: [(offset: Int64, length: Int64)]) throws -> Set<Finding> {
        if let data = upload.data { return find(data) }
        guard let file = upload.file else { return [] }
        var found = Set<Finding>()
        for part in parts {
            let before = min(Int64(reach), part.offset)
            let bytes = try FileOps.read(file, offset: part.offset - before, length: before + part.length)
            upload.searched[part.offset] = GitHash.blob(bytes.dropFirst(Int(before)))
            found.formUnion(find(bytes, after: Int(before), more: part.offset + part.length < upload.end))
        }
        return found
    }
}

struct AllowedSecrets {
    let paths: AppPaths

    private var file: URL { paths.state.appendingPathComponent("allowed-secrets.json") }

    func marks() -> Set<String> {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode(Set<String>.self, from: data)) ?? []
    }

    func add(_ marks: [String]) {
        try? FileOps.ensureDirectory(paths.state)
        try? JSONEncoder().encode(self.marks().union(marks).sorted()).write(to: file, options: .atomic)
    }
}
