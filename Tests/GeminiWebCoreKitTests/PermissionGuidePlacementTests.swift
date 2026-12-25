import CoreGraphics
@testable import GeminiWebCoreKit
import XCTest

final class PermissionGuidePlacementTests: XCTestCase {
    func testTargetPicksLargestWindowWhenUnpinnedAndSticksToPinnedWhenPresent() {
        let small = PermissionGuideWindow(id: 101, frame: CGRect(x: 50, y: 50, width: 320, height: 240))
        let large = PermissionGuideWindow(id: 102, frame: CGRect(x: 200, y: 120, width: 780, height: 640))
        let medium = PermissionGuideWindow(id: 103, frame: CGRect(x: 100, y: 80, width: 500, height: 400))
        let windows = [small, large, medium]

        XCTAssertEqual(PermissionGuidePlacement.target(in: windows, pinned: nil), large)
        XCTAssertEqual(PermissionGuidePlacement.target(in: windows, pinned: small.id), small)
        XCTAssertNil(PermissionGuidePlacement.target(in: windows, pinned: 999))
        XCTAssertNil(PermissionGuidePlacement.target(in: [], pinned: nil))
    }

    func testNeedsOrderingChecksImmediatePrecedenceAboveTarget() {
        // Guide (10) is immediately above target (20) in front-to-back order.
        XCTAssertFalse(PermissionGuidePlacement.needsOrdering(guide: 10, above: 20, frontToBack: [10, 20, 30]))
        XCTAssertFalse(PermissionGuidePlacement.needsOrdering(guide: 10, above: 20, frontToBack: [5, 10, 20, 30]))

        // Another window sits between guide and target.
        XCTAssertTrue(PermissionGuidePlacement.needsOrdering(guide: 10, above: 20, frontToBack: [10, 15, 20]))

        // Guide is behind target.
        XCTAssertTrue(PermissionGuidePlacement.needsOrdering(guide: 10, above: 20, frontToBack: [20, 10]))

        // Guide is not yet on screen while target is visible.
        XCTAssertTrue(PermissionGuidePlacement.needsOrdering(guide: 10, above: 20, frontToBack: [20, 30]))

        // Target is absent from front-to-back list -> no ordering needed.
        XCTAssertFalse(PermissionGuidePlacement.needsOrdering(guide: 10, above: 20, frontToBack: [10, 30]))
    }

    func testFrameCentersOverLowerMarginOfSettingsAndClampsWithinVisibleBounds() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: 560, height: 126)

        // Centered over lower margin of settings (+8pt from settings.minY).
        let settings = CGRect(x: 300, y: 150, width: 700, height: 600)
        let normal = PermissionGuidePlacement.frame(settings: settings, visible: visible, size: size)
        XCTAssertEqual(normal.origin.x, 370, accuracy: 0.001)
        XCTAssertEqual(normal.origin.y, 158, accuracy: 0.001)
        XCTAssertEqual(normal.size, size)

        // Clamps to bottom-left 12pt safety margin when settings overhangs off-screen.
        let offBottomLeft = CGRect(x: -100, y: -40, width: 300, height: 400)
        let clampedBL = PermissionGuidePlacement.frame(settings: offBottomLeft, visible: visible, size: size)
        XCTAssertEqual(clampedBL.minX, visible.minX + 12, accuracy: 0.001)
        XCTAssertEqual(clampedBL.minY, visible.minY + 12, accuracy: 0.001)

        // Clamps to top-right 12pt safety margin when settings is pushed to upper-right edge.
        let offTopRight = CGRect(x: 1300, y: 860, width: 400, height: 400)
        let clampedTR = PermissionGuidePlacement.frame(settings: offTopRight, visible: visible, size: size)
        XCTAssertEqual(clampedTR.maxX, visible.maxX - 12, accuracy: 0.001)
        XCTAssertEqual(clampedTR.maxY, visible.maxY - 12, accuracy: 0.001)

        // Nil settings centers horizontally on visible frame and respects 12pt bottom margin.
        let fallback = PermissionGuidePlacement.frame(settings: nil, visible: visible, size: size)
        XCTAssertEqual(fallback.midX, visible.midX, accuracy: 0.001)
        XCTAssertEqual(fallback.minY, visible.minY + 12, accuracy: 0.001)

        // Oversized guide dimensions shrink to fit within visible bounds minus 24pt total margin.
        let compactVisible = CGRect(x: 100, y: 50, width: 400, height: 100)
        let shrunk = PermissionGuidePlacement.frame(settings: nil, visible: compactVisible, size: size)
        XCTAssertEqual(shrunk.width, 376, accuracy: 0.001)
        XCTAssertEqual(shrunk.height, 76, accuracy: 0.001)
        XCTAssertEqual(shrunk.minX, 112, accuracy: 0.001)
        XCTAssertEqual(shrunk.minY, 62, accuracy: 0.001)
    }

    func testAppLanguageModeSystemResolvesChineseAndEnglish() {
        XCTAssertEqual(AppLanguageMode.system.resolved(preferredLanguages: ["zh-Hans-CN", "en-US"]), .zhHans)
        XCTAssertEqual(AppLanguageMode.system.resolved(preferredLanguages: ["en-US", "zh-Hans-CN"]), .en)
        XCTAssertEqual(AppLanguageMode.system.resolved(preferredLanguages: []), .en)

        XCTAssertEqual(AppLanguageMode.zhHans.resolved(preferredLanguages: ["en-US"]), .zhHans)
        XCTAssertEqual(AppLanguageMode.en.resolved(preferredLanguages: ["zh-Hans-CN"]), .en)

        XCTAssertEqual(ResolvedStudioLanguage.zhHans.text(zh: "中文", en: "English"), "中文")
        XCTAssertEqual(ResolvedStudioLanguage.en.text(zh: "中文", en: "English"), "English")
    }

    func testStageClassifiesMacOS27FullDiskAccessWindowTitles() {
        XCTAssertEqual(
            PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: "隐私与安全"),
            .navigateToSubpane
        )
        XCTAssertEqual(
            PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: "Privacy & Security"),
            .navigateToSubpane
        )
        XCTAssertEqual(
            PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: "Privacy and Security"),
            .navigateToSubpane
        )
        XCTAssertEqual(
            PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: "完全磁盘访问权限"),
            .readyToDrop
        )
        XCTAssertEqual(
            PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: "Full Disk Access"),
            .readyToDrop
        )
        XCTAssertEqual(
            PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: nil),
            .readyToDrop
        )
        XCTAssertEqual(
            PermissionGuidePlacement.stage(for: .accessibility, settingsWindowTitle: "隐私与安全"),
            .readyToDrop
        )
        XCTAssertEqual(
            PermissionGuidePlacement.stage(for: .automation, settingsWindowTitle: "Privacy & Security"),
            .readyToDrop
        )
    }

    func testPlacementEdgeCases() {
        XCTAssertEqual(PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: nil), .readyToDrop)
        XCTAssertEqual(
            PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: "Privacy & Security"),
            .navigateToSubpane
        )
        XCTAssertEqual(
            PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: "Full Disk Access"),
            .readyToDrop
        )
        XCTAssertEqual(PermissionGuidePlacement.needsOrdering(guide: 1, above: 99, frontToBack: [1, 2]), false)
        XCTAssertEqual(PermissionGuidePlacement.needsOrdering(guide: 1, above: 2, frontToBack: [1, 2]), false)
        XCTAssertEqual(PermissionGuidePlacement.needsOrdering(guide: 2, above: 1, frontToBack: [1, 2]), true)
    }

    func testSideDockedFramePlacesGuideBesideSettingsWithoutCoveringBottomButtons() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: 324, height: 156)

        // Centered Settings -> docks cleanly to right side with 14pt gap
        let settings = CGRect(x: 300, y: 150, width: 700, height: 600)
        let right = PermissionGuidePlacement.sideDockedFrame(settings: settings, visible: visible, size: size)
        XCTAssertEqual(right.dockSide, "right")
        XCTAssertEqual(right.frame.minX, settings.maxX + 14, accuracy: 0.001)
        XCTAssertFalse(right.frame.intersects(settings))

        // Settings pushed to right edge -> flips cleanly to left side
        let rightEdgeSettings = CGRect(x: 720, y: 150, width: 700, height: 600)
        let left = PermissionGuidePlacement.sideDockedFrame(settings: rightEdgeSettings, visible: visible, size: size)
        XCTAssertEqual(left.dockSide, "left")
        XCTAssertEqual(left.frame.maxX, rightEdgeSettings.minX - 14, accuracy: 0.001)
        XCTAssertFalse(left.frame.intersects(rightEdgeSettings))
    }
}
