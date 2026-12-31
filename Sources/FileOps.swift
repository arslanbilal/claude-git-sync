import Darwin
import Foundation

struct FileInfo {
    var size: Int64
    var mtime: Int64
    var isRegular: Bool
    var isDirectory: Bool
    var isSymlink = false
}

struct Failure: LocalizedError {
    var message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}

enum FileOps {
    static func info(_ path: String) -> FileInfo? {
        var data = stat()
        guard lstat(path, &data) == 0 else { return nil }
        let kind = data.st_mode & S_IFMT
        return FileInfo(
            size: Int64(data.st_size),
            mtime: Int64(data.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(data.st_mtimespec.tv_nsec),
            isRegular: kind == S_IFREG,
            isDirectory: kind == S_IFDIR,
            isSymlink: kind == S_IFLNK)
    }

    static func names(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    static func ensureDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    static func clone(_ source: URL, to target: URL) throws {
        if clonefile(source.path, target.path, 0) == 0 { return }
        try FileManager.default.copyItem(at: source, to: target)
    }

    static func moveExclusive(_ source: URL, to target: URL) -> Bool {
        renamex_np(source.path, target.path, UInt32(RENAME_EXCL)) == 0
    }

    static func moveOver(_ source: URL, to target: URL) throws {
        guard rename(source.path, target.path) == 0 else {
            throw Failure(say("\(target.lastPathComponent) couldn't be replaced: \(String(cString: strerror(errno)))", "\(target.lastPathComponent) yerine konamadı: \(String(cString: strerror(errno)))"))
        }
    }

    static func moveAside(_ url: URL, into folder: URL, relative: String) throws {
        let target = folder.appendingPathComponent(relative)
        try ensureDirectory(target.deletingLastPathComponent())
        if rename(url.path, target.path) != 0 {
            try FileManager.default.moveItem(at: url, to: target)
        }
    }

    static func read(_ handle: FileHandle, _ length: Int64) throws -> Data {
        var data = Data()
        while Int64(data.count) < length {
            guard let chunk = try handle.read(upToCount: Int(length) - data.count), !chunk.isEmpty else { break }
            data.append(chunk)
        }
        return data
    }

    static func read(_ url: URL, offset: Int64, length: Int64) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(offset))
        let data = try read(handle, length)
        guard Int64(data.count) == length else {
            throw Failure(say("\(url.lastPathComponent) got shorter while being read", "\(url.lastPathComponent) okunurken kısaldı"))
        }
        return data
    }

    static func writePrivate(_ data: Data, to url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw Failure(say("\(url.lastPathComponent) couldn't be written", "\(url.lastPathComponent) yazılamadı"))
        }
    }

    static func stamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"
        return formatter.string(from: date)
    }

    static let keptDays = 30

    /// Removes safety copies older than `keptDays`. Only folders named by `stamp` are touched.
    static func pruneCopies(_ paths: AppPaths) -> Int {
        let oldest = stamp(Date().addingTimeInterval(-Double(keptDays) * 86_400))
        var removed = 0
        for folder in [paths.trash, paths.trash.appendingPathComponent("purged", isDirectory: true), paths.snapshots] {
            for name in names(in: folder) where name < oldest && name.wholeMatch(of: #/\d{4}-\d{2}-\d{2}_\d{6}/#) != nil {
                let copy = folder.appendingPathComponent(name)
                guard info(copy.path)?.isDirectory == true else { continue }
                if (try? FileManager.default.removeItem(at: copy)) != nil { removed += 1 }
            }
        }
        return removed
    }
}

final class FileLock {
    private let descriptor: Int32

    init(_ url: URL, wait: TimeInterval = 0) throws {
        descriptor = open(url.path, O_CREAT | O_RDWR, 0o600)
        guard descriptor >= 0 else {
            throw Failure(say("Another sync is in progress", "Başka bir eşitleme sürüyor"))
        }
        let deadline = Date().addingTimeInterval(wait)
        while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            guard Date() < deadline else {
                close(descriptor)
                throw Failure(say("Another sync is in progress", "Başka bir eşitleme sürüyor"))
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    func release() {
        flock(descriptor, LOCK_UN)
        close(descriptor)
    }
}
