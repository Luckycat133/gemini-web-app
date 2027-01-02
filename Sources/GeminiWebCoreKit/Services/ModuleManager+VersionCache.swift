import Darwin
import Foundation

/// Per-`ModuleManager` stat-keyed cache for CLI `--version` output so steady-state
/// status polling avoids re-spawning Python CLI binaries whose on-disk metadata is unchanged.
final class BinaryVersionCache: @unchecked Sendable {
    private struct FileFingerprint: Equatable {
        let dev: dev_t
        let ino: ino_t
        let size: off_t
        let mtimeSec: Int
        let mtimeNsec: Int
    }

    private struct Entry {
        let fingerprint: FileFingerprint
        let version: String?
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    func lookup(path: String) -> (hit: Bool, version: String?) {
        guard let fp = Self.fingerprint(atPath: path) else { return (false, nil) }
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[path], entry.fingerprint == fp else {
            return (false, nil)
        }
        return (true, entry.version)
    }

    func store(path: String, version: String?) {
        guard let fp = Self.fingerprint(atPath: path) else { return }
        lock.lock()
        entries[path] = Entry(fingerprint: fp, version: version)
        lock.unlock()
    }

    func invalidate(path: String) {
        lock.lock()
        entries.removeValue(forKey: path)
        lock.unlock()
    }

    private static func fingerprint(atPath path: String) -> FileFingerprint? {
        var st = stat()
        guard stat(path, &st) == 0 else { return nil }
        return FileFingerprint(
            dev: st.st_dev,
            ino: st.st_ino,
            size: st.st_size,
            mtimeSec: st.st_mtimespec.tv_sec,
            mtimeNsec: st.st_mtimespec.tv_nsec
        )
    }
}
