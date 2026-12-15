import AppKit
import ApplicationServices
import Foundation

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
        // Test openability without reading or logging any cookie bytes.
        let fd = open(chromeCookiesURL.path, O_RDONLY)
        if fd >= 0 {
            close(fd)
            return true
        }
        return false
    }

    public func isGeminiAppRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.google.GeminiMacOS"
        }
    }

    public func snapshot(cookieService: CookieRefreshService) -> PermissionsSnapshot {
        let cache = cookieService.cookieCacheInfo()
        let bundlePath = Bundle.main.bundlePath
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

    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    public func revealInFinder(url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
