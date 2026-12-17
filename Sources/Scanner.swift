import Darwin
import Foundation

struct LocalFile {
    var url: URL
    var size: Int64
    var mtime: Int64
}

struct ScanResult {
    var files: [String: LocalFile] = [:]
    var stale: [URL] = []
    var aliases: [String] = []
    var links: [String] = []
    var broken: [String] = []
}

struct Scanner {
    let paths: AppPaths
    let layout: Layout

    func scan() -> ScanResult {
        var result = ScanResult()
        let keys = FileOps.names(in: paths.projects)
        let home = paths.projects.resolvingSymlinksInPath().standardizedFileURL.path
        var covered = Set<String>()
        var aliases: [(key: String, target: URL)] = []
        for key in keys where layout.canonicalKey(key).hasPrefix(Layout.homeMark) {
            let folder = paths.projects.appendingPathComponent(key, isDirectory: true)
            guard FileOps.info(folder.path)?.isSymlink == true else { continue }
            let target = folder.resolvingSymlinksInPath().standardizedFileURL
            guard FileOps.info(target.path)?.isDirectory == true else { continue }
            if target.deletingLastPathComponent().path == home {
                guard !layout.canonicalKey(target.lastPathComponent).hasPrefix(Layout.homeMark),
                      covered.insert(target.lastPathComponent).inserted else { continue }
            }
            aliases.append((key, target))
            result.aliases.append("\(key) → \(target.path)")
        }
        for key in keys where !covered.contains(key) {
            let folder = paths.projects.appendingPathComponent(key, isDirectory: true)
            guard let info = FileOps.info(folder.path), info.isDirectory else { continue }
            let prefix = "projects/" + layout.canonicalKey(key)
            for name in FileOps.names(in: folder) where Layout.startsWithSessionID(name) || name.hasPrefix(Layout.tempPrefix) {
                visit(folder.appendingPathComponent(name), path: prefix + "/" + name, into: &result)
            }
        }
        for alias in aliases {
            let prefix = "projects/" + layout.canonicalKey(alias.key)
            for name in FileOps.names(in: alias.target) where Layout.startsWithSessionID(name) || name.hasPrefix(Layout.tempPrefix) {
                visit(alias.target.appendingPathComponent(name), path: prefix + "/" + name, into: &result)
            }
        }
        for name in FileOps.names(in: paths.fileHistory) where Layout.isSessionID(name[...]) {
            visit(paths.fileHistory.appendingPathComponent(name), path: "file-history/" + name, into: &result)
        }
        return result
    }

    private func visit(_ url: URL, path: String, into result: inout ScanResult) {
        let name = url.lastPathComponent
        if name.hasPrefix(Layout.tempPrefix) {
            result.stale.append(url)
            return
        }
        guard name != ".DS_Store", name != ".git", let info = FileOps.info(url.path) else { return }
        if info.isRegular {
            result.files[path] = LocalFile(url: url, size: info.size, mtime: info.mtime)
        } else if info.isDirectory {
            for child in FileOps.names(in: url) {
                visit(url.appendingPathComponent(child), path: path + "/" + child, into: &result)
            }
        } else if info.isSymlink {
            if let real = layout.follow(url), let target = FileOps.info(real.path), target.isRegular {
                result.files[path] = LocalFile(url: real, size: target.size, mtime: target.mtime)
                result.links.append("\(path) → \(real.path)")
            } else if let real = layout.follow(url, directory: true), FileOps.info(real.path)?.isDirectory == true {
                result.links.append("\(path)/ → \(real.path)")
                for child in FileOps.names(in: real) {
                    visit(real.appendingPathComponent(child), path: path + "/" + child, into: &result)
                }
            } else {
                result.broken.append(path)
            }
        }
    }

    func transcripts() -> Set<String> {
        var found = Set<String>()
        for key in FileOps.names(in: paths.projects) {
            let folder = paths.projects.appendingPathComponent(key, isDirectory: true)
            for name in FileOps.names(in: folder) where name.hasSuffix(".jsonl") && name.utf8.count == 42 && Layout.startsWithSessionID(name) {
                found.insert(String(name.prefix(36)))
            }
        }
        return found
    }
}

enum LiveSessions {
    static func busy(_ folder: URL) -> Set<String> {
        read(folder) { $0["status"] as? String == "busy" }
    }

    static func read(_ folder: URL, where matches: ([String: Any]) -> Bool = { _ in true }) -> Set<String> {
        var found = Set<String>()
        for name in FileOps.names(in: folder) where name.hasSuffix(".json") {
            let stem = name.dropLast(5)
            guard !stem.isEmpty, stem.allSatisfy({ $0.isASCII && $0.isNumber }) else { continue }
            let url = folder.appendingPathComponent(name)
            guard let info = FileOps.info(url.path), info.isRegular, info.size <= 1 << 20,
                  let data = try? Data(contentsOf: url),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pid = (object["pid"] as? NSNumber)?.int32Value, pid > 0,
                  let session = object["sessionId"] as? String, matches(object) else { continue }
            if kill(pid, 0) == 0 || errno == EPERM {
                found.insert(session)
            }
        }
        return found
    }
}
