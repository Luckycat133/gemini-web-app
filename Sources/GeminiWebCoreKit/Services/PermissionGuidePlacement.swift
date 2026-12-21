import CoreGraphics
import Foundation

/// Persisted UI language selection supporting System plus 6 languages (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `es`).
public enum AppLanguageMode: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case en = "en"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case ja = "ja"
    case ko = "ko"
    case es = "es"

    public var id: String { rawValue }

    /// Native display name for language selectors (`Follow System` localized via `lang`).
    public func displayName(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .system: return lang.text(zh: "跟随系统", en: "Follow System")
        case .en: return "English"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .es: return "Español"
        }
    }

    /// Resolves `.system` against `preferredLanguages` in priority order (defaults to `Locale.preferredLanguages`).
    public func resolved(preferredLanguages: [String] = Locale.preferredLanguages) -> ResolvedStudioLanguage {
        switch self {
        case .en:
            return .en
        case .zhHans:
            return .zhHans
        case .zhHant:
            return .zhHant
        case .ja:
            return .ja
        case .ko:
            return .ko
        case .es:
            return .es
        case .system:
            for raw in preferredLanguages {
                let norm = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                    .replacingOccurrences(of: "_", with: "-")
                if norm.isEmpty { continue }
                if norm.hasPrefix("zh-hant")
                    || norm.hasPrefix("zh-tw")
                    || norm.hasPrefix("zh-hk")
                    || norm.hasPrefix("zh-mo")
                {
                    return .zhHant
                }
                if norm == "zh" || norm.hasPrefix("zh-") {
                    return .zhHans
                }
                if norm == "ja" || norm.hasPrefix("ja-") {
                    return .ja
                }
                if norm == "ko" || norm.hasPrefix("ko-") {
                    return .ko
                }
                if norm == "es" || norm.hasPrefix("es-") {
                    return .es
                }
                if norm == "en" || norm.hasPrefix("en-") {
                    return .en
                }
            }
            return .en
        }
    }
}

public enum ResolvedStudioLanguage: String, CaseIterable, Sendable, Equatable {
    case en = "en"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case ja = "ja"
    case ko = "ko"
    case es = "es"

    public var isChinese: Bool { self == .zhHans || self == .zhHant }

    public func text(zh: String, en: String) -> String {
        switch self {
        case .en:
            return en
        case .zhHans:
            return zh
        case .zhHant, .ja, .ko, .es:
            return StudioLocalizationCatalog.translate(en, to: self)
        }
    }
}

/// Window metadata for pinning the docked permission drag bar onto macOS System Settings.
public struct PermissionGuideWindow: Sendable, Equatable {
    public let id: CGWindowID
    public let frame: CGRect

    public init(id: CGWindowID, frame: CGRect) {
        self.id = id
        self.frame = frame
    }
}

/// Guided stage for macOS System Settings permission flows (especially macOS 27.3 Full Disk Access).
public enum PermissionGuideStage: String, Sendable, Equatable {
    case navigateToSubpane   // System Settings is still on parent "隐私与安全" / "Privacy & Security"
    case readyToDrop         // System Settings is inside the target subpane (or unknown on older macOS)
}

/// Pure, unit-testable window docking & ordering math modeled on Codex / DSH's docked permission bar.
public enum PermissionGuidePlacement {
    /// Classify whether System Settings is still on a parent pane or ready for drag-and-drop.
    public static func stage(for kind: PermissionGuideKind, settingsWindowTitle: String?) -> PermissionGuideStage {
        guard kind == .fullDiskAccess else {
            return .readyToDrop
        }
        guard let rawTitle = settingsWindowTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawTitle.isEmpty else {
            return .readyToDrop
        }
        let lower = rawTitle.lowercased()
        if lower.contains("完全磁盘") || lower.contains("full disk") {
            return .readyToDrop
        }
        if lower.contains("隐私与安全") || lower.contains("privacy & security") || lower.contains("privacy and security") {
            return .navigateToSubpane
        }
        return .readyToDrop
    }
    /// Bind to the largest System Settings window once; transient dialogs never replace an existing anchor.
    public static func target(in windows: [PermissionGuideWindow], pinned: CGWindowID?) -> PermissionGuideWindow? {
        if let pinned {
            return windows.first { $0.id == pinned }
        }
        return windows.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// Keep the docked bar immediately above its parent window without repeating an already satisfied order.
    public static func needsOrdering(guide: CGWindowID, above target: CGWindowID, frontToBack: [CGWindowID]) -> Bool {
        guard let targetIndex = frontToBack.firstIndex(of: target) else { return false }
        guard let guideIndex = frontToBack.firstIndex(of: guide) else { return true }
        return guideIndex + 1 != targetIndex
    }

    /// AppKit bottom-left coordinates: centers the drag bar cleanly across the lower margin of System Settings,
    /// clamped inside the visible screen area with a 12pt safety margin.
    public static func frame(settings: CGRect?, visible: CGRect, size: CGSize) -> CGRect {
        let width = min(size.width, max(1, visible.width - 24))
        let height = min(size.height, max(1, visible.height - 24))
        let rawX = (settings?.midX ?? visible.midX) - width / 2
        let rawY = (settings?.minY ?? visible.minY) + 8
        let x = min(max(rawX, visible.minX + 12), visible.maxX - width - 12)
        let y = min(max(rawY, visible.minY + 12), visible.maxY - height - 12)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Side-docked placement beside System Settings (right preferred, then left, then below) so
    /// the companion never covers System Settings' bottom `+` / `–` privacy controls.
    public static func sideDockedFrame(
        settings: CGRect?,
        visible: CGRect,
        size: CGSize,
        gap: CGFloat = 14
    ) -> (frame: CGRect, dockSide: String) {
        let width = min(size.width, max(1, visible.width - 24))
        let height = min(size.height, max(1, visible.height - 24))
        guard let settings else {
            let x = min(max(visible.midX - width / 2, visible.minX + 12), visible.maxX - width - 12)
            let y = min(max(visible.minY + 24, visible.minY + 12), visible.maxY - height - 12)
            return (CGRect(x: x, y: y, width: width, height: height), "bottom")
        }

        let rightX = settings.maxX + gap
        let leftX = settings.minX - gap - width
        let alignedY = min(max(settings.maxY - height, visible.minY + 12), visible.maxY - height - 12)

        if rightX + width <= visible.maxX - 12 {
            return (CGRect(x: rightX, y: alignedY, width: width, height: height), "right")
        }
        if leftX >= visible.minX + 12 {
            return (CGRect(x: leftX, y: alignedY, width: width, height: height), "left")
        }
        // Fallback below System Settings if horizontal space is tight
        let belowY = settings.minY - gap - height
        let centeredX = min(max(settings.midX - width / 2, visible.minX + 12), visible.maxX - width - 12)
        if belowY >= visible.minY + 12 {
            return (CGRect(x: centeredX, y: belowY, width: width, height: height), "bottom")
        }
        return (frame(settings: settings, visible: visible, size: CGSize(width: width, height: height)), "bottom")
    }
}
