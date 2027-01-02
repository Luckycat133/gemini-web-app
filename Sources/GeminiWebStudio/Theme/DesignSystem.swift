import GeminiWebCoreKit
import SwiftUI

private struct StudioLanguageKey: EnvironmentKey {
    static let defaultValue: ResolvedStudioLanguage = AppLanguageMode.system.resolved()
}

extension EnvironmentValues {
    var studioLang: ResolvedStudioLanguage {
        get { self[StudioLanguageKey.self] }
        set { self[StudioLanguageKey.self] = newValue }
    }
}

enum StudioMotion {
    static func spring(
        reduceMotion: Bool,
        response: Double = 0.28,
        dampingFraction: Double = 0.86
    ) -> Animation? {
        reduceMotion ? nil : .spring(response: response, dampingFraction: dampingFraction)
    }

    static func easeInOut(reduceMotion: Bool, duration: Double = 0.16) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: duration)
    }
}

extension AppLanguageMode {
    func shortLabel(in lang: ResolvedStudioLanguage) -> String {
        displayName(in: lang)
    }
}

extension AppUpdateStatus {
    /// Semver comparison between `latestVersion` and `currentVersion` (`>0` upgrade, `0` same, `<0` newer local build).
    var semverComparison: Int? {
        guard let latest = latestVersion, !latest.isEmpty else { return nil }
        return UpdateService.compareSemver(latest, currentVersion)
    }

    /// Single source of truth across sidebar badges and SettingsView to prevent badge drift or downgrade prompts.
    var hasEffectiveUpdate: Bool {
        if let cmp = semverComparison {
            return cmp > 0
        }
        return updateAvailable
    }

    var isExactSameRelease: Bool {
        !hasEffectiveUpdate && semverComparison == 0
    }

    var isNewerThanPublishedRelease: Bool {
        !hasEffectiveUpdate && (semverComparison.map { $0 < 0 } ?? false)
    }
}

enum Formatters {
    static func duration(ms: Int) -> String {
        if ms < 1000 {
            return "\(ms)ms"
        }
        let seconds = Double(ms) / 1000.0
        if seconds < 60 {
            return String(format: "%.1fs", seconds)
        }
        let mins = Int(seconds) / 60
        let rem = Int(seconds) % 60
        return "\(mins)m \(rem)s"
    }

    static func tokens(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.2fM", Double(count) / 1_000_000.0)
        }
        if count >= 1_000 {
            return String(format: "%.1fK", Double(count) / 1_000.0)
        }
        return "\(count)"
    }

    private final class LockedByteCountFormatter: @unchecked Sendable {
        static let shared = LockedByteCountFormatter()
        private let lock = NSLock()
        private let formatter: ByteCountFormatter

        private init() {
            let f = ByteCountFormatter()
            f.allowedUnits = [.useMB, .useKB]
            f.countStyle = .file
            self.formatter = f
        }

        func string(fromByteCount count: Int64) -> String {
            lock.lock()
            defer { lock.unlock() }
            return formatter.string(fromByteCount: count)
        }
    }

    static func bytes(_ count: Int64) -> String {
        LockedByteCountFormatter.shared.string(fromByteCount: count)
    }

    static func uptime(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        if h > 0 {
            return "\(h)h \(m)m"
        }
        if m > 0 {
            return "\(m)m \(s)s"
        }
        return "\(s)s"
    }

    private static let clockStyle = Date.VerbatimFormatStyle(
        format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
        timeZone: .autoupdatingCurrent,
        calendar: .autoupdatingCurrent
    )

    static func relativeTime(
        _ date: Date?,
        relativeTo now: Date = Date(),
        lang: ResolvedStudioLanguage = .en
    ) -> String {
        guard let date else { return lang.text(zh: "从未", en: "Never") }
        let delta = Int(now.timeIntervalSince(date))
        if delta < 5 { return lang.text(zh: "刚刚", en: "Just now") }
        if delta < 60 { return lang.text(zh: "\(delta) 秒前", en: "\(delta)s ago") }
        if delta < 3600 { return lang.text(zh: "\(delta / 60) 分钟前", en: "\(delta / 60)m ago") }
        return lang.text(zh: "\(delta / 3600) 小时前", en: "\(delta / 3600)h ago")
    }

    static func clockTime(_ epoch: Double) -> String {
        Date(timeIntervalSince1970: epoch).formatted(clockStyle)
    }

    static func percent(_ ratio: Double) -> String {
        String(format: "%.0f%%", max(0, min(1, ratio)) * 100.0)
    }

    private static let shortResetRegex = try? NSRegularExpression(
        pattern: #"(?:^|[T\s])(\d{2}:\d{2})(?::\d{2})?"#
    )

    static func shortReset(_ raw: String) -> String {
        if let regex = shortResetRegex,
           let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
           let range = Range(match.range(at: 1), in: raw) {
            return String(raw[range])
        }
        return raw
    }
}
