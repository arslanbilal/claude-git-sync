import Foundation

struct CommandFailure: LocalizedError {
    var command: String
    var status: Int32
    var output: String

    var errorDescription: String? {
        let detail = CommandFailure.meaningful(output)
        return detail.isEmpty ? say("\(command) failed (exit code \(status))", "\(command) başarısız oldu (çıkış kodu \(status))") : "\(command): \(detail)"
    }

    static func meaningful(_ text: String) -> String {
        let lines = text.components(separatedBy: CharacterSet(charactersIn: "\r\n")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let noise = ["Enumerating objects", "Counting objects", "Compressing objects", "Writing objects", "Receiving objects",
                     "Resolving deltas", "Delta compression", "Total ", "remote: Enumerating objects", "remote: Counting objects",
                     "remote: Compressing objects", "remote: Total "]
        let kept = lines.filter { line in !noise.contains { line.hasPrefix($0) } && line.range(of: #"\d+% \(\d+/\d+\)"#, options: .regularExpression) == nil }
        return (kept.isEmpty ? Array(lines.suffix(3)) : kept).joined(separator: "\n")
    }
}

struct CommandOutput {
    var status: Int32
    var data: Data
    var errors: String

    var text: String {
        String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

final class LineCollector {
    private let lock = NSLock()
    private var pending = Data()
    private var collected = Data()
    private let onLine: ((String) -> Void)?

    init(onLine: ((String) -> Void)?) {
        self.onLine = onLine
    }

    func feed(_ chunk: Data) {
        lock.lock()
        collected.append(chunk)
        if collected.count > 256 * 1024 {
            collected.removeSubrange(0..<(collected.count - 128 * 1024))
        }
        pending.append(chunk)
        var lines: [String] = []
        while let index = pending.firstIndex(where: { $0 == 10 || $0 == 13 }) {
            let line = pending.subdata(in: pending.startIndex..<index)
            pending.removeSubrange(pending.startIndex...index)
            if !line.isEmpty {
                lines.append(String(decoding: line, as: UTF8.self))
            }
        }
        lock.unlock()
        if let onLine {
            lines.forEach(onLine)
        }
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: collected, as: UTF8.self)
    }
}

struct Stopped: LocalizedError {
    var errorDescription: String? { say("Sync stopped", "Eşitleme durduruldu") }
}

final class Stopper {
    private let lock = NSLock()
    private var stopped = false
    private var running: [ObjectIdentifier: Process] = [:]

    var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    func stop() {
        lock.lock()
        stopped = true
        let processes = Array(running.values)
        lock.unlock()
        processes.forEach { if $0.isRunning { $0.terminate() } }
    }

    func check() throws {
        if isStopped { throw Stopped() }
    }

    func attach(_ process: Process) {
        lock.lock()
        running[ObjectIdentifier(process)] = process
        let late = stopped
        lock.unlock()
        if late && process.isRunning { process.terminate() }
    }

    func detach(_ process: Process) {
        lock.lock()
        running[ObjectIdentifier(process)] = nil
        lock.unlock()
    }
}

final class DataBox {
    var data = Data()
}

final class Expiry {
    private let lock = NSLock()
    private var expired = false

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return expired
    }

    func mark() {
        lock.lock()
        expired = true
        lock.unlock()
    }
}

final class ProcessExit {
    private let group = DispatchGroup()

    init(_ process: Process) {
        let group = group
        group.enter()
        process.terminationHandler = { _ in group.leave() }
    }

    func wait() {
        group.wait()
    }
}

enum Shell {
    @discardableResult
    static func run(
        _ executable: String,
        _ arguments: [String],
        environment: [String: String]? = nil,
        input: Data? = nil,
        check: Bool = true,
        timeout: TimeInterval? = nil,
        stopper: Stopper? = nil,
        onErrorLine: ((String) -> Void)? = nil
    ) throws -> CommandOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment {
            process.environment = environment
        }
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        let inputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        process.standardInput = input == nil ? FileHandle.nullDevice : inputPipe
        let exit = ProcessExit(process)
        try process.run()
        stopper?.attach(process)
        let expiry = Expiry()
        let watchdog = timeout.map { seconds -> DispatchWorkItem in
            let item = DispatchWorkItem {
                guard process.isRunning else { return }
                expiry.mark()
                process.terminate()
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: item)
            return item
        }
        let group = DispatchGroup()
        let box = DataBox()
        let collector = LineCollector(onLine: onErrorLine)
        group.enter()
        DispatchQueue.global().async {
            box.data = outputPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global().async {
            let handle = errorPipe.fileHandleForReading
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                collector.feed(chunk)
            }
            group.leave()
        }
        if let input {
            DispatchQueue.global().async {
                try? inputPipe.fileHandleForWriting.write(contentsOf: input)
                try? inputPipe.fileHandleForWriting.close()
            }
        }
        exit.wait()
        stopper?.detach(process)
        watchdog?.cancel()
        group.wait()
        if stopper?.isStopped == true { throw Stopped() }
        if expiry.value, let timeout {
            throw Failure(say("\(URL(fileURLWithPath: executable).lastPathComponent) didn't respond within \(Int(timeout)) seconds; check your network connection and try again", "\(URL(fileURLWithPath: executable).lastPathComponent) \(Int(timeout)) saniyede yanıt vermedi; ağ bağlantısını denetleyip yeniden deneyin"))
        }
        let result = CommandOutput(status: process.terminationStatus, data: box.data, errors: collector.text)
        if check && result.status != 0 {
            var rest = arguments[...]
            while rest.first == "-c", rest.count >= 2 { rest = rest.dropFirst(2) }
            let name = ([URL(fileURLWithPath: executable).lastPathComponent] + rest.prefix(rest.count == arguments.count ? 3 : 1)).joined(separator: " ")
            throw CommandFailure(command: name, status: result.status, output: result.errors.isEmpty ? result.text : result.errors)
        }
        return result
    }

    static func find(_ name: String) -> String? {
        let folders = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        return folders.map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}

final class StreamProcess {
    private let process = Process()
    private let exit: ProcessExit
    private let collector = LineCollector(onLine: nil)
    private let drained = DispatchGroup()
    private let name: String
    private let stopper: Stopper?
    let input: FileHandle
    let output: FileHandle?

    init(_ executable: String, _ arguments: [String], environment: [String: String], readsOutput: Bool, stopper: Stopper? = nil) throws {
        self.stopper = stopper
        exit = ProcessExit(process)
        name = ([URL(fileURLWithPath: executable).lastPathComponent] + arguments.prefix(3)).joined(separator: " ")
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        let inputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardInput = inputPipe
        process.standardError = errorPipe
        if readsOutput {
            let outputPipe = Pipe()
            process.standardOutput = outputPipe
            output = outputPipe.fileHandleForReading
        } else {
            process.standardOutput = FileHandle.nullDevice
            output = nil
        }
        input = inputPipe.fileHandleForWriting
        try process.run()
        stopper?.attach(process)
        let collector = collector
        drained.enter()
        let group = drained
        DispatchQueue.global().async {
            let handle = errorPipe.fileHandleForReading
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                collector.feed(chunk)
            }
            group.leave()
        }
    }

    func finish() throws {
        try? input.close()
        exit.wait()
        stopper?.detach(process)
        drained.wait()
        if stopper?.isStopped == true { throw Stopped() }
        if process.terminationStatus != 0 {
            throw CommandFailure(command: name, status: process.terminationStatus, output: collector.text)
        }
    }

    func abandon() {
        try? input.close()
        if process.isRunning {
            process.terminate()
        }
        exit.wait()
        stopper?.detach(process)
    }
}

final class ByteReader {
    private let handle: FileHandle
    private var buffer = Data()

    init(_ handle: FileHandle) {
        self.handle = handle
    }

    private func fill() throws -> Bool {
        guard let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
        buffer.append(chunk)
        return true
    }

    func line() throws -> String? {
        while true {
            if let index = buffer.firstIndex(of: 10) {
                let line = buffer.subdata(in: buffer.startIndex..<index)
                buffer.removeSubrange(buffer.startIndex...index)
                return String(decoding: line, as: UTF8.self)
            }
            if try !fill() {
                return nil
            }
        }
    }

    func bytes(_ count: Int) throws -> Data {
        while buffer.count < count {
            if try !fill() {
                throw CommandFailure(command: "git cat-file", status: 0, output: say("the expected data didn't arrive", "beklenen veri gelmedi"))
            }
        }
        let result = buffer.subdata(in: buffer.startIndex..<(buffer.startIndex + count))
        buffer.removeSubrange(buffer.startIndex..<(buffer.startIndex + count))
        return result
    }
}
