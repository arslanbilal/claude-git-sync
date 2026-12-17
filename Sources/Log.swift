import Foundation

enum Log {
    static let keptDays = 14
    private static let lock = NSLock()
    private static var folder: URL?

    static func use(_ state: URL) {
        lock.lock()
        let chosen = state.appendingPathComponent("logs", isDirectory: true)
        let changed = folder != chosen
        folder = chosen
        lock.unlock()
        if changed { prune(chosen) }
    }

    private static func prune(_ directory: URL) {
        let oldest = stamp(Date().addingTimeInterval(-Double(keptDays - 1) * 86_400), "yyyy-MM-dd")
        for name in FileOps.names(in: directory) where name.hasSuffix(".log") && String(name.dropLast(4)) < oldest {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    static var directory: URL? {
        lock.lock()
        defer { lock.unlock() }
        return folder
    }

    static var latest: URL? {
        guard let directory else { return nil }
        return FileOps.names(in: directory).filter { $0.hasSuffix(".log") }.sorted().last.map { directory.appendingPathComponent($0) }
    }

    static var number: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    static var built: String? {
        Bundle.main.executablePath.flatMap { try? FileManager.default.attributesOfItem(atPath: $0)[.modificationDate] as? Date }
            .map { stamp($0, "yyyy-MM-dd HH:mm") }
    }

    static var version: String {
        say("\(number), build \(built ?? "?")", "\(number), derleme \(built ?? "?")")
    }

    static func write(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let folder else { return }
        let now = Date()
        let line = "\(stamp(now, "yyyy-MM-dd HH:mm:ss.SSS")) [\(ProcessInfo.processInfo.processIdentifier)] \(message)\n"
        let url = folder.appendingPathComponent("\(stamp(now, "yyyy-MM-dd")).log")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: url) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }

    static func describe(_ error: Error) -> String {
        if let failure = error as? CommandFailure {
            let output = failure.output.trimmingCharacters(in: .whitespacesAndNewlines)
            return say("\(failure.command) (exit code \(failure.status)): \(output.suffix(4000))", "\(failure.command) (çıkış kodu \(failure.status)): \(output.suffix(4000))")
        }
        return error.localizedDescription
    }

    private static func stamp(_ date: Date, _ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}
