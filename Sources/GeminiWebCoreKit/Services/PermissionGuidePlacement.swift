import CoreGraphics
import Foundation

public enum AppLanguageMode: String, CaseIterable, Identifiable, Sendable {
    case system = "system", en = "en", zhHans = "zh-Hans", zhHant = "zh-Hant", ja = "ja", ko = "ko", es = "es"
    public var id: String { rawValue }

    public func displayName(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .system: lang.text(zh: "跟随系统", en: "Follow System")
        case .en: "English"
        case .zhHans: "简体中文"
        case .zhHant: "繁體中文"
        case .ja: "日本語"
        case .ko: "한국어"
        case .es: "Español"
        }
    }

    public func resolved(preferredLanguages: [String] = Locale.preferredLanguages) -> ResolvedStudioLanguage {
        if let direct = ResolvedStudioLanguage(rawValue: rawValue) { return direct }
        for raw in preferredLanguages {
            let norm = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "_", with: "-")
            if norm.isEmpty { continue }
            if ["zh-hant", "zh-tw", "zh-hk", "zh-mo"].contains(where: { norm.hasPrefix($0) }) { return .zhHant }
            if norm == "zh" || norm.hasPrefix("zh-") { return .zhHans }
            if norm == "ja" || norm.hasPrefix("ja-") { return .ja }
            if norm == "ko" || norm.hasPrefix("ko-") { return .ko }
            if norm == "es" || norm.hasPrefix("es-") { return .es }
            if norm == "en" || norm.hasPrefix("en-") { return .en }
        }
        return .en
    }
}

public enum ResolvedStudioLanguage: String, CaseIterable, Sendable, Equatable {
    case en = "en", zhHans = "zh-Hans", zhHant = "zh-Hant", ja = "ja", ko = "ko", es = "es"
    public var isChinese: Bool { self == .zhHans || self == .zhHant }

    public func text(zh: String, en: String) -> String {
        switch self {
        case .en: en
        case .zhHans: zh
        case .zhHant, .ja, .ko, .es: StudioLocalizationCatalog.translate(en, to: self)
        }
    }
}

public struct PermissionGuideWindow: Sendable, Equatable {
    public let id: CGWindowID
    public let frame: CGRect
    public init(id: CGWindowID, frame: CGRect) { self.id = id; self.frame = frame }
}

public enum PermissionGuideStage: String, Sendable, Equatable {
    case navigateToSubpane, readyToDrop
}

public enum PermissionGuidePlacement {
    public static func stage(for kind: PermissionGuideKind, settingsWindowTitle: String?) -> PermissionGuideStage {
        guard kind == .fullDiskAccess,
              let raw = settingsWindowTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty
        else { return .readyToDrop }
        let lower = raw.lowercased()
        if lower.contains("完全磁盘") || lower.contains("full disk") { return .readyToDrop }
        if lower.contains("隐私与安全") || lower.contains("privacy & security") || lower.contains("privacy and security") { return .navigateToSubpane }
        return .readyToDrop
    }

    public static func target(in windows: [PermissionGuideWindow], pinned: CGWindowID?) -> PermissionGuideWindow? {
        if let pinned { return windows.first { $0.id == pinned } }
        return windows.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    public static func needsOrdering(guide: CGWindowID, above target: CGWindowID, frontToBack: [CGWindowID]) -> Bool {
        guard let targetIdx = frontToBack.firstIndex(of: target) else { return false }
        guard let guideIdx = frontToBack.firstIndex(of: guide) else { return true }
        return guideIdx + 1 != targetIdx
    }

    public static func frame(settings: CGRect?, visible: CGRect, size: CGSize) -> CGRect {
        let w = min(size.width, max(1, visible.width - 24)), h = min(size.height, max(1, visible.height - 24))
        let x = min(max((settings?.midX ?? visible.midX) - w / 2, visible.minX + 12), visible.maxX - w - 12)
        let y = min(max((settings?.minY ?? visible.minY) + 8, visible.minY + 12), visible.maxY - h - 12)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    public static func sideDockedFrame(settings: CGRect?, visible: CGRect, size: CGSize, gap: CGFloat = 14) -> (frame: CGRect, dockSide: String) {
        let w = min(size.width, max(1, visible.width - 24)), h = min(size.height, max(1, visible.height - 24))
        guard let settings else {
            let x = min(max(visible.midX - w / 2, visible.minX + 12), visible.maxX - w - 12)
            let y = min(max(visible.minY + 24, visible.minY + 12), visible.maxY - h - 12)
            return (CGRect(x: x, y: y, width: w, height: h), "bottom")
        }
        let alignedY = min(max(settings.maxY - h, visible.minY + 12), visible.maxY - h - 12)
        if settings.maxX + gap + w <= visible.maxX - 12 { return (CGRect(x: settings.maxX + gap, y: alignedY, width: w, height: h), "right") }
        if settings.minX - gap - w >= visible.minX + 12 { return (CGRect(x: settings.minX - gap - w, y: alignedY, width: w, height: h), "left") }
        let belowY = settings.minY - gap - h
        let centeredX = min(max(settings.midX - w / 2, visible.minX + 12), visible.maxX - w - 12)
        if belowY >= visible.minY + 12 { return (CGRect(x: centeredX, y: belowY, width: w, height: h), "bottom") }
        return (frame(settings: settings, visible: visible, size: CGSize(width: w, height: h)), "bottom")
    }
}
