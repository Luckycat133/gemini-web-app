import Foundation
import XCTest
@testable import GeminiWebCoreKit

final class ApproverConfigStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("approver-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testLoadReturnsDefaultsWhenFileMissing() {
        let url = tempDir.appendingPathComponent("missing/config.json")
        let store = ApproverConfigStore(configURL: url)
        let cfg = store.load()
        XCTAssertEqual(cfg.backend, "auto")
        XCTAssertEqual(cfg.interval, 3.0)
        XCTAssertTrue(cfg.preferPersistentAllow)
        XCTAssertTrue(cfg.skipQuestions)
        XCTAssertFalse(cfg.allowDeleteGroup)
    }

    func testSaveAndLoadPreservesUnknownKeysAndClampsInterval() throws {
        let url = tempDir.appendingPathComponent("config.json")
        let initial = #"{"custom_flag": true, "nested": {"k": "v"}, "backend": "ax"}"#
        try Data(initial.utf8).write(to: url)

        let store = ApproverConfigStore(configURL: url)
        var cfg = store.load()
        XCTAssertEqual(cfg.backend, "ax")

        cfg.backend = "cua"
        cfg.interval = 0.05 // below 0.2 minimum
        cfg.allowDeleteGroup = true
        cfg.extraAllow = ["Confirm"]
        try store.save(cfg)

        let reloaded = store.load()
        XCTAssertEqual(reloaded.backend, "cua")
        XCTAssertEqual(reloaded.interval, 0.2, accuracy: 0.0001)
        XCTAssertTrue(reloaded.allowDeleteGroup)
        XCTAssertEqual(reloaded.extraAllow, ["Confirm"])

        let rawData = try Data(contentsOf: url)
        let rawObj = try XCTUnwrap(JSONSerialization.jsonObject(with: rawData) as? [String: Any])
        XCTAssertEqual(rawObj["custom_flag"] as? Bool, true)
        XCTAssertEqual((rawObj["nested"] as? [String: Any])?["k"] as? String, "v")
    }
}
