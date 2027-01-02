import CryptoKit
import Foundation

struct ForkNote: Codable, Identifiable {
    var session: String
    var fork: String
    var name: String
    var keptLocal: Bool

    var id: String { fork }
}

struct Forker {
    static let dropped: Set<String> = [
        "priorCliSessionIds", "priorCliSessionLeftAt", "overflowCliSessionIds", "preClearCliSessionId", "unarchivedCliSessionId",
        "historyOnlyCliSessionId", "rewindEdges",
        "bridgeSessionIds", "bridgeSessionId", "steeredByRemoteClient", "publishedArtifacts", "isStarred", "pinCopyId",
        "sshRemoteProcessId", "sshReattach", "forkedAtMessageUuid",
    ]

    let paths: AppPaths
    let layout: Layout

    static func identifier(_ seed: String) -> String {
        var bytes = Array(SHA256.hash(data: Data(seed.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x40
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        let cuts = [0, 8, 12, 16, 20, 32]
        return zip(cuts, cuts.dropFirst()).map { start, end in
            String(hex[hex.index(hex.startIndex, offsetBy: start)..<hex.index(hex.startIndex, offsetBy: end)])
        }.joined(separator: "-")
    }

    static func lastTimestamp(_ url: URL) -> Date {
        guard let info = FileOps.info(url.path), info.size > 0 else { return .distantPast }
        let window = min(info.size, 2 * 1024 * 1024)
        guard let tail = try? FileOps.read(url, offset: info.size - window, length: window),
              let found = tail.range(of: Data("\"timestamp\":\"".utf8), options: .backwards) else { return .distantPast }
        let rest = tail[found.upperBound...]
        guard let quote = rest.firstIndex(of: 34) else { return .distantPast }
        let text = String(decoding: rest[rest.startIndex..<quote], as: UTF8.self)
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return precise.date(from: text) ?? ISO8601DateFormatter().date(from: text) ?? .distantPast
    }

    func cloneOnce(_ source: URL, to target: URL) {
        guard FileManager.default.fileExists(atPath: source.path), !FileManager.default.fileExists(atPath: target.path) else { return }
        try? FileOps.clone(source, to: target)
    }

    func remoteRecords(session: String, remote: RemoteTree, git: GitStore) throws -> [String: [String: Any]] {
        let records = RecordSync(paths: paths, layout: layout)
        var wanted: [String: [Part]] = [:]
        for record in records.load().values where record.object["cliSessionId"] as? String == session {
            if let parts = remote[record.path] { wanted[record.path] = parts }
        }
        var found: [String: [String: Any]] = [:]
        for (path, data) in try records.fetchContents(wanted, git) {
            if let object = RecordRules.decode(data) {
                found[path] = RecordRules.localized(object, home: paths.home)
            }
        }
        return found
    }

    func writeRecords(session: String, fork: String, host: String, incoming: [String: [String: Any]]) throws -> String {
        let records = RecordSync(paths: paths, layout: layout)
        let record = Forker.identifier("fork-record:\(fork)")
        var name = ""
        for original in records.load().values where original.object["cliSessionId"] as? String == session {
            let template = incoming[original.path] ?? original.object
            var copy = template.filter { !Forker.dropped.contains($0.key) && !$0.key.hasPrefix("remoteControl") }
            let title = (template["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? String(session.prefix(8))
            name = say("\(title) (\(host) fork)", "\(title) (\(host) çatalı)")
            copy["sessionId"] = "local_\(record)"
            copy["cliSessionId"] = fork
            copy["title"] = name
            copy["titleSource"] = "user"
            copy["forkedFromSessionId"] = original.object["sessionId"]
            let target = original.url.deletingLastPathComponent().appendingPathComponent("local_\(record).json")
            if !FileManager.default.fileExists(atPath: target.path) {
                try records.write(copy, to: target, replacing: nil)
            }
        }
        return name
    }
}
