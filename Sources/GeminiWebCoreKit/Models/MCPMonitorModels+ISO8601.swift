import Foundation

private final class LockedISO8601Formatters: @unchecked Sendable {
    static let shared = LockedISO8601Formatters()
    private let lock = NSLock()
    private let fractional: ISO8601DateFormatter
    private let standard: ISO8601DateFormatter

    private init() {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let s = ISO8601DateFormatter()
        s.formatOptions = [.withInternetDateTime]
        self.fractional = f
        self.standard = s
    }

    func parse(_ value: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        return fractional.date(from: value) ?? standard.date(from: value)
    }
}

extension MCPMonitorSnapshot {
    static func parseISO8601Date(_ value: String) -> Date? {
        if let fast = parseFastISO8601UTC(value) {
            return fast
        }
        return LockedISO8601Formatters.shared.parse(value)
    }

    /// Zero-allocation, lock-free parser for `YYYY-MM-DDTHH:MM:SS[.frac](Z|±HH:MM)` timestamps.
    static func parseFastISO8601UTC(_ value: String) -> Date? {
        let utf8 = value.utf8
        guard utf8.count >= 20 else { return nil }
        var idx = utf8.startIndex
        @inline(__always)
        func nextByte() -> UInt8? {
            guard idx < utf8.endIndex else { return nil }
            let b = utf8[idx]
            idx = utf8.index(after: idx)
            return b
        }
        @inline(__always)
        func readDigits(_ count: Int) -> Int? {
            var acc = 0
            for _ in 0..<count {
                guard let b = nextByte(), b >= 48, b <= 57 else { return nil }
                acc = acc * 10 + Int(b - 48)
            }
            return acc
        }
        guard let year = readDigits(4), nextByte() == 45, // '-'
              let month = readDigits(2), nextByte() == 45, // '-'
              let day = readDigits(2),
              let sep = nextByte(), (sep == 84 || sep == 116 || sep == 32), // 'T'/'t'/' '
              let hour = readDigits(2), nextByte() == 58, // ':'
              let minute = readDigits(2), nextByte() == 58, // ':'
              let second = readDigits(2),
              (1...12).contains(month),
              (1...daysInMonth(month, year: year)).contains(day),
              (0...23).contains(hour), (0...59).contains(minute), (0...60).contains(second)
        else { return nil }

        var fracSeconds = 0.0
        var tzOffsetSeconds: Int64 = 0
        guard var next = nextByte() else { return nil }
        if next == 46 { // '.'
            var scale = 0.1
            var sawDigit = false
            while let b = nextByte() {
                if b >= 48 && b <= 57 {
                    sawDigit = true
                    fracSeconds += Double(b - 48) * scale
                    scale *= 0.1
                } else {
                    next = b
                    break
                }
            }
            if !sawDigit || next == 46 { return nil }
        }
        if next == 90 || next == 122 { // 'Z'/'z'
            guard idx == utf8.endIndex else { return nil }
        } else if next == 43 || next == 45 { // '+'/'-'
            let tzSign: Int64 = (next == 43) ? 1 : -1
            guard let tzH = readDigits(2), (0...23).contains(tzH) else { return nil }
            if idx < utf8.endIndex && utf8[idx] == 58 { idx = utf8.index(after: idx) }
            guard let tzM = readDigits(2), (0...59).contains(tzM), idx == utf8.endIndex else { return nil }
            tzOffsetSeconds = tzSign * Int64(tzH * 3600 + tzM * 60)
        } else {
            return nil
        }

        let days = daysFromCivil(year: year, month: month, day: day)
        let whole = days * 86_400 + Int64(hour * 3600 + minute * 60 + second) - tzOffsetSeconds
        return Date(timeIntervalSince1970: Double(whole) + fracSeconds)
    }

    /// Howard Hinnant's branchless civil-date to Unix days algorithm (1970-01-01 == 0).
    @inline(__always)
    private static func daysFromCivil(year: Int, month: Int, day: Int) -> Int64 {
        let y = Int64(month <= 2 ? year - 1 : year)
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let m = Int64(month)
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + Int64(day) - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    @inline(__always)
    private static func daysInMonth(_ month: Int, year: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        case 2:
            let isLeap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
            return isLeap ? 29 : 28
        default: return 0
        }
    }
}
