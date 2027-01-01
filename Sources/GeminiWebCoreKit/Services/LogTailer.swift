import Darwin
import Foundation

private struct LogFileFingerprint: Equatable, Sendable {
    let inode: UInt64
    let size: Int64
    let mtimeSec: Int
    let mtimeNsec: Int
    let maxLines: Int
}

private final class LogTailCache: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [LogSource: (fingerprint: LogFileFingerprint, parsed: [ParsedLogEntry])] = [:]
    private var readCounts: [LogSource: Int] = [:]

    func cached(for source: LogSource, matching fingerprint: LogFileFingerprint) -> [ParsedLogEntry]? {
        lock.lock()
        defer { lock.unlock() }
        guard let hit = entries[source], hit.fingerprint == fingerprint else {
            return nil
        }
        return hit.parsed
    }

    func store(_ parsed: [ParsedLogEntry], fingerprint: LogFileFingerprint, for source: LogSource, countedAsRead: Bool) {
        lock.lock()
        defer { lock.unlock() }
        entries[source] = (fingerprint, parsed)
        if countedAsRead {
            readCounts[source, default: 0] += 1
        }
    }

    func clear(for source: LogSource) {
        lock.lock()
        defer { lock.unlock() }
        entries.removeValue(forKey: source)
    }

    func diskReads(for source: LogSource) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return readCounts[source, default: 0]
    }
}

public struct LogTailer: Sendable {
    public let gatewayLogURL: URL
    public let approverLogURL: URL
    private let maxTailBytes: Int
    private let maxLineBytes: Int
    private let cache = LogTailCache()

    public init(
        gatewayLogURL: URL? = nil,
        approverLogURL: URL? = nil,
        maxTailBytes: Int = 262_144,
        maxLineBytes: Int = 65_536
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.gatewayLogURL = gatewayLogURL
            ?? home.appendingPathComponent(".local/state/crouter/logs/gemini-web-api.log")
        self.approverLogURL = approverLogURL
            ?? home.appendingPathComponent(".local/state/crouter/logs/gemini-auto-approver.log")
        self.maxTailBytes = max(4096, maxTailBytes)
        self.maxLineBytes = max(1024, maxLineBytes)
    }

    public func logURL(for source: LogSource) -> URL {
        switch source {
        case .gateway: return gatewayLogURL
        case .approver: return approverLogURL
        }
    }

    func diskReadCount(for source: LogSource) -> Int {
        cache.diskReads(for: source)
    }

    public func tail(source: LogSource, maxLines: Int = 250) -> [ParsedLogEntry] {
        let url = logURL(for: source)
        var st = stat()
        guard stat(url.path, &st) == 0 else {
            cache.clear(for: source)
            return []
        }
        let fingerprint = LogFileFingerprint(
            inode: st.st_ino,
            size: Int64(st.st_size),
            mtimeSec: st.st_mtimespec.tv_sec,
            mtimeNsec: st.st_mtimespec.tv_nsec,
            maxLines: maxLines
        )
        if let cached = cache.cached(for: source, matching: fingerprint) {
            return cached
        }
        if st.st_size <= 0 {
            cache.store([], fingerprint: fingerprint, for: source, countedAsRead: false)
            return []
        }

        guard let handle = try? FileHandle(forReadingFrom: url) else {
            cache.clear(for: source)
            return []
        }
        defer { try? handle.close() }

        let fileSize = (try? handle.seekToEnd()) ?? 0
        if fileSize == 0 {
            cache.store([], fingerprint: fingerprint, for: source, countedAsRead: true)
            return []
        }
        let readOffset = fileSize > UInt64(maxTailBytes) ? (fileSize - UInt64(maxTailBytes)) : 0
        try? handle.seek(toOffset: readOffset)
        let data = (try? handle.readToEnd()) ?? Data()
        let boundedData = data.count > maxTailBytes ? Data(data.suffix(maxTailBytes)) : data
        let text = String(decoding: boundedData, as: UTF8.self)

        var lines = text.split(whereSeparator: \.isNewline).map(String.init)
        if readOffset > 0 && !lines.isEmpty {
            lines.removeFirst() // drop partial leading line
        }
        if lines.count > maxLines {
            lines = Array(lines.suffix(maxLines))
        }

        let maxLineScalars = maxLineBytes * 2
        let parsed: [ParsedLogEntry] = lines.enumerated().map { idx, raw in
            let bounded: String
            if raw.count > maxLineScalars || raw.utf8.count > maxLineBytes {
                var truncated = String.UnicodeScalarView()
                var usedBytes = 0
                for scalar in raw.unicodeScalars {
                    let scalarBytes = scalar.utf8.count
                    if usedBytes + scalarBytes > maxLineBytes {
                        break
                    }
                    truncated.append(scalar)
                    usedBytes += scalarBytes
                }
                bounded = String(truncated) + "…"
            } else {
                bounded = raw
            }
            return parse(line: bounded, index: idx, source: source)
        }
        cache.store(parsed, fingerprint: fingerprint, for: source, countedAsRead: true)
        return parsed
    }
}
