import Foundation
import Darwin

enum SecureFileIOError: Error, LocalizedError, Sendable {
    case symlinkRefused(URL)
    case notRegularFile(URL)
    case fileTooLarge(URL, Int64, Int)
    case posixFailure(String, Int32)

    var errorDescription: String? {
        switch self {
        case .symlinkRefused(let url): return "Refusing symlink at \(url.path)"
        case .notRegularFile(let url): return "Expected regular file at \(url.path)"
        case .fileTooLarge(let url, let size, let maxBytes): return "File at \(url.path) is \(size) bytes (max \(maxBytes))"
        case .posixFailure(let op, let err): return "\(op) failed: \(String(cString: strerror(err))) (errno \(err))"
        }
    }
}

enum SecureFileIO {
    static let sharedJSONEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()
    static let sharedJSONDecoder = JSONDecoder()

    private static let systemRoots: Set<String> = ["/", "/tmp", "/var", "/private", "/private/tmp", "/private/var"]

    static func isSymlinkLstat(at url: URL) -> Bool {
        var st = stat()
        return lstat(url.path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK
    }

    static func findSymlinkInAncestorsOrTarget(fileURL: URL, directoryURL: URL) -> URL? {
        if isSymlinkLstat(at: fileURL) { return fileURL }
        var current = directoryURL.standardizedFileURL
        while !systemRoots.contains(current.path) {
            if isSymlinkLstat(at: current) { return current }
            let parent = current.deletingLastPathComponent().standardizedFileURL
            if parent.path == current.path { break }
            current = parent
        }
        return nil
    }

    private static func verifyRegularFile(_ st: stat, at url: URL) throws {
        let fileType = st.st_mode & S_IFMT
        if fileType == S_IFLNK { throw SecureFileIOError.symlinkRefused(url) }
        if fileType != S_IFREG { throw SecureFileIOError.notRegularFile(url) }
    }

    static func readRegularFileNoFollow(_ fileURL: URL, maxBytes: Int = 4 * 1024 * 1024) throws -> Data {
        if let sym = findSymlinkInAncestorsOrTarget(fileURL: fileURL, directoryURL: fileURL.deletingLastPathComponent()) {
            throw SecureFileIOError.symlinkRefused(sym)
        }
        let fd = open(fileURL.path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else {
            let err = errno
            throw err == ELOOP ? SecureFileIOError.symlinkRefused(fileURL) : SecureFileIOError.posixFailure("open", err)
        }
        defer { close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0 else { throw SecureFileIOError.posixFailure("fstat", errno) }
        try verifyRegularFile(st, at: fileURL)
        if st.st_size > Int64(maxBytes) { throw SecureFileIOError.fileTooLarge(fileURL, st.st_size, maxBytes) }

        var data = Data()
        if st.st_size > 0 { data.reserveCapacity(Int(st.st_size)) }
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = buffer.withUnsafeMutableBytes { ptr -> ssize_t in
                guard let base = ptr.baseAddress else { return 0 }
                return read(fd, base, ptr.count)
            }
            if n > 0 {
                data.append(buffer, count: Int(n))
                if data.count > maxBytes { throw SecureFileIOError.fileTooLarge(fileURL, Int64(data.count), maxBytes) }
            } else if n == 0 {
                break
            } else if errno != EINTR {
                throw SecureFileIOError.posixFailure("read", errno)
            }
        }
        return data
    }

    static func writeAtomicPrivateFile(_ data: Data, to fileURL: URL) throws {
        let dir = fileURL.deletingLastPathComponent()
        if let sym = findSymlinkInAncestorsOrTarget(fileURL: fileURL, directoryURL: dir) {
            throw SecureFileIOError.symlinkRefused(sym)
        }

        let fm = FileManager.default
        let parentExists = fm.fileExists(atPath: dir.path) || isSymlinkLstat(at: dir)
        if !parentExists {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        var dirStat = stat()
        guard lstat(dir.path, &dirStat) == 0 else { throw SecureFileIOError.posixFailure("lstat(dir)", errno) }
        if (dirStat.st_mode & S_IFMT) == S_IFLNK { throw SecureFileIOError.symlinkRefused(dir) }
        if !parentExists { _ = chmod(dir.path, 0o700) }

        if let sym = findSymlinkInAncestorsOrTarget(fileURL: fileURL, directoryURL: dir) {
            throw SecureFileIOError.symlinkRefused(sym)
        }

        let tmpURL = dir.appendingPathComponent(".\(fileURL.lastPathComponent).tmp.\(UUID().uuidString)")
        var committed = false
        defer { if !committed { _ = unlink(tmpURL.path) } }

        let fd = open(tmpURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else {
            let err = errno
            throw err == ELOOP ? SecureFileIOError.symlinkRefused(tmpURL) : SecureFileIOError.posixFailure("open(tmp)", err)
        }
        var fdOpen = true
        defer { if fdOpen { close(fd) } }
        guard fchmod(fd, 0o600) == 0 else { throw SecureFileIOError.posixFailure("fchmod", errno) }

        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var offset = 0
            while offset < rawBuffer.count {
                let written = write(fd, base.advanced(by: offset), rawBuffer.count - offset)
                if written > 0 { offset += written }
                else if written < 0 && errno != EINTR { throw SecureFileIOError.posixFailure("write", errno) }
            }
        }
        while fsync(fd) != 0 {
            if errno != EINTR { throw SecureFileIOError.posixFailure("fsync", errno) }
        }
        fdOpen = false
        guard close(fd) == 0 else { throw SecureFileIOError.posixFailure("close", errno) }

        if isSymlinkLstat(at: fileURL) { throw SecureFileIOError.symlinkRefused(fileURL) }
        var existingDestStat = stat()
        if lstat(fileURL.path, &existingDestStat) == 0 {
            try verifyRegularFile(existingDestStat, at: fileURL)
        }
        if let sym = findSymlinkInAncestorsOrTarget(fileURL: fileURL, directoryURL: dir) {
            throw SecureFileIOError.symlinkRefused(sym)
        }

        // Pin existing destination fd across rename to detect symlink swap races.
        var existingFd: Int32 = -1
        var expectedIno: ino_t = 0
        var expectedDev: dev_t = 0
        let openedFd = open(fileURL.path, O_RDONLY | O_NOFOLLOW)
        if openedFd >= 0 {
            var postOpenStat = stat()
            guard fstat(openedFd, &postOpenStat) == 0 else {
                let err = errno
                close(openedFd)
                throw SecureFileIOError.posixFailure("fstat(dest)", err)
            }
            do {
                try verifyRegularFile(postOpenStat, at: fileURL)
                if existingDestStat.st_ino != 0 && postOpenStat.st_ino != existingDestStat.st_ino {
                    throw SecureFileIOError.symlinkRefused(fileURL)
                }
            } catch {
                close(openedFd)
                throw error
            }
            existingFd = openedFd
            expectedIno = postOpenStat.st_ino
            expectedDev = postOpenStat.st_dev
        } else if errno == ELOOP {
            throw SecureFileIOError.symlinkRefused(fileURL)
        }
        defer { if existingFd >= 0 { close(existingFd) } }

        if existingFd >= 0 {
            var pre = stat()
            if lstat(fileURL.path, &pre) == 0,
               (pre.st_mode & S_IFMT) == S_IFLNK || pre.st_ino != expectedIno || pre.st_dev != expectedDev {
                throw SecureFileIOError.symlinkRefused(fileURL)
            }
            var check = stat()
            if fstat(existingFd, &check) != 0 || check.st_ino != expectedIno || check.st_dev != expectedDev {
                throw SecureFileIOError.symlinkRefused(fileURL)
            }
        }

        guard rename(tmpURL.path, fileURL.path) == 0 else {
            throw SecureFileIOError.posixFailure("rename", errno)
        }
        if existingFd >= 0 && isSymlinkLstat(at: fileURL) {
            throw SecureFileIOError.symlinkRefused(fileURL)
        }
        committed = true
        let dirFd = open(dir.path, O_RDONLY | O_NOFOLLOW)
        if dirFd >= 0 {
            _ = fsync(dirFd)
            _ = close(dirFd)
        }
    }
}
