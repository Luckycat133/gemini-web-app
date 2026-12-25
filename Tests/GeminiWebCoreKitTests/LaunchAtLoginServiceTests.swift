import XCTest
@testable import GeminiWebCoreKit

final class LaunchAtLoginServiceTests: XCTestCase {
    func testLaunchAtLoginServiceGuardsNonAppBundle() throws {
        let service = LaunchAtLoginService(
            isAppBundleProvider: { false },
            statusProvider: { .enabled },
            registerAction: { XCTFail("Should not register outside .app bundle") },
            unregisterAction: { XCTFail("Should not unregister outside .app bundle") }
        )
        XCTAssertFalse(service.isEnabled())
        try service.setEnabled(true)
        XCTAssertFalse(service.isEnabled())
    }
}
