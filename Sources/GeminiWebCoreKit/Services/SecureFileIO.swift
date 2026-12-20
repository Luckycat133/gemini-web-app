import Foundation
import Darwin

enum SecureFileIOError: Error, LocalizedError, Sendable {
    case symlinkRefused(URL)
    case notRegularFile(URL)
    case fileTooLarge(URL, Int64, Int)
    case posixFailure(String, Int32)

    var errorDescription: String? {
        switch self {
        case .symlinkRefused(let url):
            return "Refusing symlink at \(url.path)"
        case .notRegularFile(let url):
            return "Expected regular file at \(url.path)"
        case .fileTooLarge(let url, let size, let maxBytes):
            return "File at \(url.path) is \(size) bytes (max \(maxBytes))"
        case .posixFailure(let op, let errnoVal):
            return "\(op) failed: \(String(cString: strerror(errnoVal))) (errno \(errnoVal))"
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

    private static let systemRoots: Set<String> = [
        "/", "/tmp", "/var", "/private", "/private/tmp", "/private/var"
    ]

    static func isSymlinkLstat(at url: URL) -> Bool {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFLNK
    }

    static func findSymlinkInAncestorsOrTarget(fileURL: URL, directoryURL: URL) -> URL? {
        if isSymlinkLstat(at: fileURL) {
            return fileURL
        }
        var current = directoryURL.standardizedFileURL
        while true {
            let path = current.path
            if systemRoots.contains(path) {
                break
            }
            if isSymlinkLstat(at: current) {
                return current
            }
            let parent = current.deletingLastPathComponent().standardizedFileURL
            if parent.path == current.path {
                break
            }
            current = parent
        }
        return nil
    }

    static func readRegularFileNoFollow(_ fileURL: URL, maxBytes: Int = 4 * 1024 * 1024) throws -> Data {
        let dir = fileURL.deletingLastPathComponent()
        if let symlinkURL = findSymlinkInAncestorsOrTarget(fileURL: fileURL, directoryURL: dir) {
            throw SecureFileIOError.symlinkRefused(symlinkURL)
        }

        let flags = O_RDONLY | O_NOFOLLOW
        let fd = open(fileURL.path, flags)
        guard fd >= 0 else {
            let err = errno
            if err == ELOOP {
                throw SecureFileIOError.symlinkRefused(fileURL)
            }
            throw SecureFileIOError.posixFailure("open", err)
        }
        defer { close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0 else {
            throw SecureFileIOError.posixFailure("fstat", errno)
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            throw SecureFileIOError.notRegularFile(fileURL)
        }
        if st.st_size > Int64(maxBytes) {
            throw SecureFileIOError.fileTooLarge(fileURL, st.st_size, maxBytes)
        }

        var data = Data()
        if st.st_size > 0 {
            data.reserveCapacity(Int(st.st_size))
        }
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = buffer.withUnsafeMutableBytes { ptr -> ssize_t in
                guard let base = ptr.baseAddress else { return 0 }
                return read(fd, base, ptr.count)
            }
            if n > 0 {
                data.append(buffer, count: Int(n))
                if data.count > maxBytes {
                    throw SecureFileIOError.fileTooLarge(fileURL, Int64(data.count), maxBytes)
                }
            } else if n == 0 {
                break
            } else {
                let err = errno
                if err == EINTR { continue }
                throw SecureFileIOError.posixFailure("read", err)
            }
        }
        return data
    }

    static func writeAtomicPrivateFile(_ data: Data, to fileURL: URL) throws {
        let dir = fileURL.deletingLastPathComponent()
        if let symlinkURL = findSymlinkInAncestorsOrTarget(fileURL: fileURL, directoryURL: dir) {
            throw SecureFileIOError.symlinkRefused(symlinkURL)
        }

        let fm = FileManager.default
        let parentExists = fm.fileExists(atPath: dir.path) || isSymlinkLstat(at: dir)
        if !parentExists {
            try fm.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        var dirStat = stat()
        guard lstat(dir.path, &dirStat) == 0 else {
            throw SecureFileIOError.posixFailure("lstat(dir)", errno)
        }
        if (dirStat.st_mode & S_IFMT) == S_IFLNK {
            throw SecureFileIOError.symlinkRefused(dir)
        }
        if !parentExists {
            _ = chmod(dir.path, 0o700)
        }

        if let symlinkURL = findSymlinkInAncestorsOrTarget(fileURL: fileURL, directoryURL: dir) {
            throw SecureFileIOError.symlinkRefused(symlinkURL)
        }

        let tmpURL = dir.appendingPathComponent(".\(fileURL.lastPathComponent).tmp.\(UUID().uuidString)")
        var committed = false
        defer {
            if !committed {
                _ = unlink(tmpURL.path)
            }
        }

        let openFlags = O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW
        let fd = open(tmpURL.path, openFlags, mode_t(0o600))
        guard fd >= 0 else {
            let err = errno
            if err == ELOOP {
                throw SecureFileIOError.symlinkRefused(tmpURL)
            }
            throw SecureFileIOError.posixFailure("open(tmp)", err)
        }
        var fdOpen = true
        defer {
            if fdOpen {
                close(fd)
            }
        }

        if fchmod(fd, 0o600) != 0 {
            throw SecureFileIOError.posixFailure("fchmod", errno)
        }

        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var offset = 0
            let total = rawBuffer.count
            while offset < total {
                let written = write(fd, base.advanced(by: offset), total - offset)
                if written > 0 {
                    offset += written
                } else if written < 0 {
                    let err = errno
                    if err == EINTR { continue }
                    throw SecureFileIOError.posixFailure("write", err)
                }
            }
        }

        while fsync(fd) != 0 {
            let err = errno
            if err == EINTR { continue }
            throw SecureFileIOError.posixFailure("fsync", err)
        }

        fdOpen = false
        if close(fd) != 0 {
            throw SecureFileIOError.posixFailure("close", errno)
        }

        if isSymlinkLstat(at: fileURL) {
            throw SecureFileIOError.symlinkRefused(fileURL)
        }
        var existingDestStat = stat()
        if lstat(fileURL.path, &existingDestStat) == 0 {
            let destType = existingDestStat.st_mode & S_IFMT
            if destType == S_IFLNK {
                throw SecureFileIOError.symlinkRefused(fileURL)
            }
            if destType != S_IFREG {
                throw SecureFileIOError.notRegularFile(fileURL)
            }
        }

        if let symlinkURL = findSymlinkInAncestorsOrTarget(fileURL: fileURL, directoryURL: dir) {
            throw SecureFileIOError.symlinkRefused(symlinkURL)
        }

        // Open existing regular destination (if any) with O_NOFOLLOW and keep fd open across rename.
        var existingFd: Int32 = -1
        var expectedDestIno: ino_t = 0
        var expectedDestDev: dev_t = 0
        let openedFd = open(fileURL.path, O_RDONLY | O_NOFOLLOW)
        if openedFd >= 0 {
            var postOpenStat = stat()
            let fstatOk = fstat(openedFd, &postOpenStat) == 0
            if !fstatOk {
                close(openedFd)
                throw SecureFileIOError.posixFailure("fstat(dest)", errno)
            }
            let postType = postOpenStat.st_mode & S_IFMT
            if postType == S_IFLNK {
                close(openedFd)
                throw SecureFileIOError.symlinkRefused(fileURL)
            }
            if postType != S_IFREG {
                close(openedFd)
                throw SecureFileIOError.notRegularFile(fileURL)
            }
            if existingDestStat.st_ino != 0 && postOpenStat.st_ino != existingDestStat.st_ino {
                close(openedFd)
                throw SecureFileIOError.symlinkRefused(fileURL)
            }
            existingFd = openedFd
            expectedDestIno = postOpenStat.st_ino
            expectedDestDev = postOpenStat.st_dev
        } else if errno == ELOOP {
            throw SecureFileIOError.symlinkRefused(fileURL)
        }
        defer {
            if existingFd >= 0 {
                close(existingFd)
            }
        }

        if existingFd >= 0 {
            var preRenameStat = stat()
            if lstat(fileURL.path, &preRenameStat) == 0 {
                if (preRenameStat.st_mode & S_IFMT) == S_IFLNK
                    || preRenameStat.st_ino != expectedDestIno
                    || preRenameStat.st_dev != expectedDestDev {
                    throw SecureFileIOError.symlinkRefused(fileURL)
                }
            }
            var fdCheckStat = stat()
            if fstat(existingFd, &fdCheckStat) != 0
                || fdCheckStat.st_ino != expectedDestIno
                || fdCheckStat.st_dev != expectedDestDev {
                throw SecureFileIOError.symlinkRefused(fileURL)
            }
        }

        if rename(tmpURL.path, fileURL.path) != 0 {
            throw SecureFileIOError.posixFailure("rename", errno)
        }
        if existingFd >= 0 {
            var postRenameStat = stat()
            if lstat(fileURL.path, &postRenameStat) == 0 {
                if (postRenameStat.st_mode & S_IFMT) == S_IFLNK {
                    throw SecureFileIOError.symlinkRefused(fileURL)
                }
            }
        }
        committed = true
        let dirFd = open(fileURL.deletingLastPathComponent().path, O_RDONLY | O_NOFOLLOW)
        if dirFd >= 0 {
            _ = fsync(dirFd)
            _ = close(dirFd)
        }
    }
}
