import AppKit
import ApplicationServices
import Foundation

public enum PermissionGuideKind: String, Sendable, CaseIterable, Identifiable {
    case accessibility
    case fullDiskAccess
    case automation

    public var id: String { rawValue }

    public var settingsURLString: String {
        switch self {
        case .accessibility:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .fullDiskAccess:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        case .automation:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
        }
    }
}

public struct PermissionsService: Sendable {
    public let chromeCookiesURL: URL

    public init(chromeCookiesURL: URL? = nil) {
        if let chromeCookiesURL {
            self.chromeCookiesURL = chromeCookiesURL
        } else {
            self.chromeCookiesURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/Google/Chrome/Default/Cookies")
        }
    }

    public func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    public func isChromeCookiesReadable() -> Bool {
        // Test openability without reading or logging any cookie bytes or following symlinks.
        let fd = open(chromeCookiesURL.path, O_RDONLY | O_NOFOLLOW)
        if fd >= 0 {
            close(fd)
            return true
        }
        let safariBookmarks = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Safari/Bookmarks.plist")
        let safariFd = open(safariBookmarks.path, O_RDONLY | O_NOFOLLOW)
        if safariFd >= 0 {
            close(safariFd)
            return true
        }
        return false
    }

    public func isGranted(_ kind: PermissionGuideKind) -> Bool {
        switch kind {
        case .accessibility: return isAccessibilityTrusted()
        case .fullDiskAccess: return isChromeCookiesReadable()
        case .automation: return isGeminiAppRunning()
        }
    }

    public func isGeminiAppRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.google.GeminiMacOS"
        }
    }

    public func resolvedAppBundleURL() -> URL {
        let current = Bundle.main.bundleURL
        if current.pathExtension == "app" {
            return current
        }
        let userApp = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications/Gemini Web Studio.app")
        if FileManager.default.fileExists(atPath: userApp.path) {
            return userApp
        }
        return URL(fileURLWithPath: "/Applications/Gemini Web Studio.app")
    }

    public func snapshot(cookieService: CookieRefreshService) -> PermissionsSnapshot {
        let cache = cookieService.cookieCacheInfo()
        let bundlePath = resolvedAppBundleURL().path
        return PermissionsSnapshot(
            accessibilityTrusted: isAccessibilityTrusted(),
            chromeCookiesReadable: isChromeCookiesReadable(),
            cookieCacheFresh: cache.fresh,
            cookieCacheModifiedAt: cache.modifiedAt,
            lastCookieRefresh: cookieService.readLastStatus(),
            geminiAppRunning: isGeminiAppRunning(),
            appBundlePath: bundlePath
        )
    }

    public func openSettings(for kind: PermissionGuideKind) {
        if let url = URL(string: kind.settingsURLString) {
            NSWorkspace.shared.open(url)
        }
    }

    public func openAccessibilitySettings() {
        openSettings(for: .accessibility)
    }

    public func openFullDiskAccessSettings() {
        openSettings(for: .fullDiskAccess)
    }

    public func revealInFinder(url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
