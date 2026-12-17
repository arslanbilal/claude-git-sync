import Darwin
import Foundation

enum PushOutcome {
    case accepted
    case rejected
}

final class GitStore {
    static let branch = "refs/heads/main"
    static let tracking = "refs/remotes/origin/main"

    let paths: AppPaths
    let remote: String
    private let git: String
    private let helper: String?
    private let keychain: Bool
    private let host: String
    var stopper: Stopper?

    static var hostName: String {
        if let forced = ProcessInfo.processInfo.environment["CGS_HOST"], !forced.isEmpty { return forced }
        var buffer = [CChar](repeating: 0, count: 256)
        gethostname(&buffer, 255)
        let name = String(cString: buffer)
        if name.isEmpty { return "Mac" }
        return name.hasSuffix(".local") ? String(name.dropLast(6)) : name
    }

    init(paths: AppPaths, remote: String, host: String) throws {
        guard let git = Shell.find("git") else {
            throw Failure(say("git wasn't found (the Xcode command line tools are required: xcode-select --install)", "git bulunamadı (Xcode komut satırı araçları gerekli: xcode-select --install)"))
        }
        self.paths = paths
        self.remote = remote
        self.git = git
        self.host = host
        let address = GitAddress(remote)
        self.helper = remote.hasPrefix("https://") && address?.isGitHub != false ? Shell.find("gh") : nil
        self.keychain = address?.isWeb == true && address?.carriesPassword == false
    }

    private var objects: URL { paths.repository.appendingPathComponent("objects", isDirectory: true) }
    private var scratchObjects: URL { paths.scratch.appendingPathComponent("objects", isDirectory: true) }

    fileprivate func environment(scratch: Bool) -> [String: String] {
        var values = [
            "GIT_DIR": paths.repository.path,
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_TERMINAL_PROMPT": "0",
            "GIT_NO_LAZY_FETCH": "1",
            "GIT_AUTHOR_NAME": host,
            "GIT_AUTHOR_EMAIL": "claude-git-sync@localhost",
            "GIT_COMMITTER_NAME": host,
            "GIT_COMMITTER_EMAIL": "claude-git-sync@localhost",
            "LC_ALL": "C",
            "HOME": NSHomeDirectory(),
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
        ]
        if let agent = ProcessInfo.processInfo.environment["SSH_AUTH_SOCK"] {
            values["SSH_AUTH_SOCK"] = agent
        }
        if scratch {
            values["GIT_OBJECT_DIRECTORY"] = scratchObjects.path
            values["GIT_ALTERNATE_OBJECT_DIRECTORIES"] = objects.path
            values["GIT_INDEX_FILE"] = paths.scratch.appendingPathComponent("index").path
        }
        return values
    }

    fileprivate var configuration: [String] {
        var values = [
            "-c", "gc.auto=0", "-c", "maintenance.auto=false", "-c", "pack.window=0", "-c", "pack.useSparse=false",
            "-c", "advice.pushUpdateRejected=false",
        ]
        if let helper {
            values += ["-c", "credential.helper=", "-c", "credential.helper=!'\(helper)' auth git-credential"]
        } else if keychain {
            values += ["-c", "credential.helper=osxkeychain"]
        }
        return values
    }

    @discardableResult
    private func run(
        _ arguments: [String],
        scratch: Bool = false,
        input: Data? = nil,
        check: Bool = true,
        onErrorLine: ((String) -> Void)? = nil
    ) throws -> CommandOutput {
        try Shell.run(git, configuration + arguments, environment: environment(scratch: scratch), input: input, check: check, stopper: stopper, onErrorLine: onErrorLine)
    }

    func prepare() throws {
        let manager = FileManager.default
        try FileOps.ensureDirectory(paths.state)
        let head = paths.repository.appendingPathComponent("HEAD").path
        if manager.fileExists(atPath: head) {
            let current = try run(["remote", "get-url", "origin"], check: false).text
            if current != remote {
                try manager.removeItem(at: paths.repository)
            }
        }
        if !manager.fileExists(atPath: head) {
            try run(["init", "--quiet", "--bare", "--initial-branch=main"])
            try run(["remote", "add", "origin", remote])
        }
        clearScratch()
    }

    func clearScratch() {
        try? FileManager.default.removeItem(at: paths.scratch)
        try? FileManager.default.createDirectory(at: scratchObjects, withIntermediateDirectories: true)
    }

    func fetchTip() throws -> String? {
        let listing = try run(["ls-remote", "--heads", "origin"]).text
        guard !listing.isEmpty else { return nil }
        let heads = listing.split(separator: "\n").compactMap { $0.split(separator: "\t").last.map(String.init) }
        guard heads.contains(GitStore.branch) else {
            let names = heads.map { $0.replacingOccurrences(of: "refs/heads/", with: "") }
            throw Failure(say("This repo has no '\(GitHub.branch)' branch (branches: \(names.joined(separator: ", "))). Claude Git Sync only uses the '\(GitHub.branch)' branch.", "Bu repoda '\(GitHub.branch)' dalı yok (dallar: \(names.joined(separator: ", "))). Claude Git Sync yalnız '\(GitHub.branch)' dalını kullanır."))
        }
        try run(["fetch", "--quiet", "--depth=1", "--filter=blob:none", "--no-tags", "origin", "+\(GitStore.branch):\(GitStore.tracking)"])
        return try run(["rev-parse", "--verify", GitStore.tracking]).text
    }

    func peekTip() throws -> String? {
        var values = environment(scratch: false)
        values["GIT_DIR"] = nil
        let listing = try Shell.run(git, configuration + ["ls-remote", "--heads", remote, GitStore.branch], environment: values, timeout: 20).text
        return listing.split(separator: "\n").compactMap { line -> String? in
            let pieces = line.split(separator: "\t")
            return pieces.count == 2 && pieces[1] == GitStore.branch ? String(pieces[0]) : nil
        }.first
    }

    func author(of commit: String) throws -> (name: String, date: Date) {
        let fields = try run(["log", "-1", "--format=%an%x09%ct", commit]).text.split(separator: "\t")
        guard fields.count == 2, let seconds = TimeInterval(fields[1]) else {
            throw Failure(say("couldn't read the details of the last push", "son gönderimin bilgisi okunamadı"))
        }
        return (String(fields[0]), Date(timeIntervalSince1970: seconds))
    }

    func tree(_ commit: String) throws -> RemoteTree {
        let output = try run(["ls-tree", "-r", "-z", commit])
        var found: [String: [(sequence: Int, part: Part)]] = [:]
        for record in output.data.split(separator: 0) {
            guard let tab = record.firstIndex(of: 9) else { continue }
            let head = String(decoding: record[record.startIndex..<tab], as: UTF8.self).split(separator: " ")
            let path = String(decoding: record[record.index(after: tab)...], as: UTF8.self)
            guard head.count == 3, head[1] == "blob", let slash = path.lastIndex(of: "/") else { continue }
            let name = String(path[path.index(after: slash)...])
            guard let parsed = Part.parse(name: name) else { continue }
            found[String(path[..<slash]), default: []].append((parsed.sequence, Part(name: name, length: parsed.length, oid: String(head[2]))))
        }
        var tree: RemoteTree = [:]
        for (path, entries) in found {
            let ordered = entries.sorted { $0.sequence < $1.sequence }
            if ordered.enumerated().allSatisfy({ $0.offset == $0.element.sequence }) {
                tree[path] = ordered.map(\.part)
            }
        }
        return tree
    }

    func rootEntries(_ commit: String) throws -> [(name: String, oid: String)] {
        let output = try run(["ls-tree", "-z", commit])
        return output.data.split(separator: 0).compactMap { record in
            guard let tab = record.firstIndex(of: 9) else { return nil }
            let head = String(decoding: record[record.startIndex..<tab], as: UTF8.self).split(separator: " ")
            guard head.count == 3 else { return nil }
            return (String(decoding: record[record.index(after: tab)...], as: UTF8.self), String(head[2]))
        }
    }

    func text(_ oid: String) throws -> String? {
        try fetch([oid])
        var found: String?
        try read([oid]) { _, data in
            found = data.map { String(decoding: $0, as: UTF8.self) }
        }
        return found
    }

    func fetch(_ oids: [String], onProgress: ((String) -> Void)? = nil) throws {
        guard !oids.isEmpty else { return }
        let arguments = [
            "-c", "fetch.negotiationAlgorithm=noop", "fetch", "--progress", "origin", "--no-tags", "--no-write-fetch-head",
            "--recurse-submodules=no", "--filter=blob:none", "--stdin",
        ]
        try run(arguments, scratch: true, input: Data((oids.joined(separator: "\n") + "\n").utf8), onErrorLine: onProgress)
    }

    func read(_ oids: [String], each: (String, Data?) throws -> Void) throws {
        guard !oids.isEmpty else { return }
        let stream = try StreamProcess(git, configuration + ["cat-file", "--batch"], environment: environment(scratch: true), readsOutput: true, stopper: stopper)
        let request = Data((oids.joined(separator: "\n") + "\n").utf8)
        let writer = stream.input
        DispatchQueue.global().async {
            try? writer.write(contentsOf: request)
            try? writer.close()
        }
        guard let output = stream.output else { return }
        let reader = ByteReader(output)
        do {
            for oid in oids {
                guard let header = try reader.line() else {
                    throw Failure(say("git exited before returning the parts", "git parçaları vermeden kapandı"))
                }
                let fields = header.split(separator: " ")
                if fields.count == 2 {
                    try each(oid, nil)
                    continue
                }
                guard fields.count == 3, let size = Int(fields[2]) else {
                    throw Failure(say("unexpected response from git: \(header)", "git'ten beklenmeyen yanıt: \(header)"))
                }
                let content = try reader.bytes(size)
                _ = try reader.bytes(1)
                try each(oid, content)
            }
        } catch {
            stream.abandon()
            throw error
        }
        try stream.finish()
    }

    func importer() throws -> BlobImport {
        let lanes = max(1, min(6, ProcessInfo.processInfo.activeProcessorCount - 2))
        return try BlobImport(executable: git, arguments: configuration + ["fast-import", "--quiet"], environment: environment(scratch: true), lanes: lanes, stopper: stopper)
    }

    func commit(base: String?, adds: [(path: String, oid: String)], removes: [String], message: String) throws -> String {
        try run(base.map { ["read-tree", $0] } ?? ["read-tree", "--empty"], scratch: true)
        var input = Data()
        for path in removes {
            input.append(Data("0 0000000000000000000000000000000000000000\t\(path)\0".utf8))
        }
        for item in adds {
            input.append(Data("100644 \(item.oid)\t\(item.path)\0".utf8))
        }
        try run(["update-index", "-z", "--index-info"], scratch: true, input: input)
        let tree = try run(["write-tree", "--missing-ok"], scratch: true).text
        var arguments = ["commit-tree", tree, "-m", message]
        if let base {
            arguments += ["-p", base]
        }
        return try run(arguments, scratch: true).text
    }

    func push(_ commit: String, onProgress: ((String) -> Void)? = nil) throws -> PushOutcome {
        let pauses: [TimeInterval] = [3, 10, 30]
        var attempt = 0
        while true {
            let output = try run(
                ["push", "--porcelain", "--progress", "--no-thin", "origin", "\(commit):\(GitStore.branch)"],
                scratch: true, check: false, onErrorLine: onProgress)
            if output.status == 0 { return .accepted }
            let text = output.text + "\n" + output.errors
            if text.contains("[rejected]") || text.contains("fetch first") || text.contains("non-fast-forward") {
                return .rejected
            }
            let failure = CommandFailure(command: "git push", status: output.status, output: output.errors.isEmpty ? output.text : output.errors)
            let transient = ["RPC failed", "curl 55", "curl 56", "curl 92", "remote end hung up", "early EOF", "Connection reset",
                             "unexpected disconnect", "timed out", "The requested URL returned error: 5"].contains { text.contains($0) }
            guard transient, attempt < pauses.count else { throw failure }
            Log.write(say("push interrupted (attempt \(attempt + 1)), retrying in \(Int(pauses[attempt])) s: \(Log.describe(failure))", "gönderim yarıda kesildi (\(attempt + 1). deneme), \(Int(pauses[attempt])) sn sonra yeniden denenecek: \(Log.describe(failure))"))
            Thread.sleep(forTimeInterval: pauses[attempt])
            try stopper?.check()
            attempt += 1
        }
    }
}

final class BlobImport {
    private let streams: [StreamProcess]
    private let queues: [DispatchQueue]
    private let slots: DispatchSemaphore
    private let lock = NSLock()
    private var failure: Error?
    private var next = 0

    init(executable: String, arguments: [String], environment: [String: String], lanes: Int, stopper: Stopper? = nil) throws {
        var started: [StreamProcess] = []
        do {
            for _ in 0..<lanes {
                started.append(try StreamProcess(executable, arguments, environment: environment, readsOutput: false, stopper: stopper))
            }
        } catch {
            started.forEach { $0.abandon() }
            throw error
        }
        streams = started
        queues = (0..<lanes).map { DispatchQueue(label: "claude-git-sync.import.\($0)") }
        slots = DispatchSemaphore(value: lanes * 2)
    }

    func add(_ content: Data) throws {
        lock.lock()
        let failed = failure
        lock.unlock()
        if let failed { throw failed }
        slots.wait()
        let lane = next % streams.count
        next += 1
        let stream = streams[lane]
        queues[lane].async {
            do {
                try stream.input.write(contentsOf: Data("blob\ndata \(content.count)\n".utf8))
                try stream.input.write(contentsOf: content)
                try stream.input.write(contentsOf: Data("\n".utf8))
            } catch {
                self.lock.lock()
                self.failure = self.failure ?? error
                self.lock.unlock()
            }
            self.slots.signal()
        }
    }

    func finish() throws {
        queues.forEach { $0.sync {} }
        var first = failure
        for stream in streams {
            do {
                try stream.finish()
            } catch {
                first = first ?? error
            }
        }
        if let first { throw first }
    }

    func abandon() {
        queues.forEach { $0.sync {} }
        streams.forEach { $0.abandon() }
    }
}
