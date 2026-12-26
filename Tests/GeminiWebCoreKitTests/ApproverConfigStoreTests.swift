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

    func testSaveRefusesSymlinkTarget() throws {
        let outsideTarget = tempDir.appendingPathComponent("outside.json")
        let originalContent = "{\"sentinel\": true}\n"
        try Data(originalContent.utf8).write(to: outsideTarget)

        let symlinkURL = tempDir.appendingPathComponent("config.json")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: outsideTarget)

        let store = ApproverConfigStore(configURL: symlinkURL)
        var cfg = ApproverConfig()
        cfg.backend = "cua"

        XCTAssertThrowsError(try store.save(cfg)) { error in
            guard case ApproverConfigStoreError.symlinkRefused = error else {
                XCTFail("Expected ApproverConfigStoreError.symlinkRefused, got \(error)")
                return
            }
        }

        let afterData = try Data(contentsOf: outsideTarget)
        XCTAssertEqual(String(data: afterData, encoding: .utf8), originalContent)
    }

    func testSaveRefusesSymlinkAncestorDirectory() throws {
        let realDir = tempDir.appendingPathComponent("real-dir", isDirectory: true)
        try FileManager.default.createDirectory(at: realDir, withIntermediateDirectories: true)

        let symlinkDir = tempDir.appendingPathComponent("link-dir", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: symlinkDir, withDestinationURL: realDir)

        let configURL = symlinkDir.appendingPathComponent("config.json")
        let store = ApproverConfigStore(configURL: configURL)

        XCTAssertThrowsError(try store.save(ApproverConfig())) { error in
            guard case ApproverConfigStoreError.symlinkRefused = error else {
                XCTFail("Expected ApproverConfigStoreError.symlinkRefused, got \(error)")
                return
            }
        }

        XCTAssertFalse(FileManager.default.fileExists(atPath: configURL.path))
    }

    func testCorruptJSONDoesNotOverwriteOrDestroyExistingFile() throws {
        let url = tempDir.appendingPathComponent("config.json")
        let corruptContent = "{not valid json!!!"
        try Data(corruptContent.utf8).write(to: url)

        let store = ApproverConfigStore(configURL: url)
        let loaded = store.load()
        XCTAssertEqual(loaded.backend, "auto")

        var updated = ApproverConfig()
        updated.backend = "cua"
        XCTAssertThrowsError(try store.save(updated)) { error in
            guard case ApproverConfigStoreError.corruptConfig = error else {
                XCTFail("Expected ApproverConfigStoreError.corruptConfig, got \(error)")
                return
            }
        }

        let afterData = try Data(contentsOf: url)
        XCTAssertEqual(String(data: afterData, encoding: .utf8), corruptContent)
    }

    func testSaveFailsWhenParentDirectoryIsNotWritable() throws {
        let lockedDir = tempDir.appendingPathComponent("locked", isDirectory: true)
        try FileManager.default.createDirectory(at: lockedDir, withIntermediateDirectories: true)

        let configURL = lockedDir.appendingPathComponent("config.json")
        let store = ApproverConfigStore(configURL: configURL)

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: lockedDir.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedDir.path)
        }

        // Root bypasses POSIX mode 0555; skip assertion if running as uid 0.
        if geteuid() != 0 {
            XCTAssertThrowsError(try store.save(ApproverConfig()))
            XCTAssertFalse(FileManager.default.fileExists(atPath: configURL.path))
        }
    }

    func testApproverConfigStoreSetsRestrictivePermissionsAndRejectsSymlink() throws {
        let configURL = tempDir.appendingPathComponent("nested/config.json")
        let store = ApproverConfigStore(configURL: configURL)
        try store.save(ApproverConfig())

        let dirAttrs = try FileManager.default.attributesOfItem(atPath: configURL.deletingLastPathComponent().path)
        let dirMode = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(dirMode, 0o700)

        let fileAttrs = try FileManager.default.attributesOfItem(atPath: configURL.path)
        let fileMode = (fileAttrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(fileMode, 0o600)

        let targetURL = tempDir.appendingPathComponent("outside.json")
        try "{}".write(to: targetURL, atomically: true, encoding: .utf8)
        let linkURL = tempDir.appendingPathComponent("symlink-config.json")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: targetURL)

        let linkStore = ApproverConfigStore(configURL: linkURL)
        XCTAssertThrowsError(try linkStore.save(ApproverConfig())) { error in
            guard case ApproverConfigStoreError.symlinkRefused = error else {
                XCTFail("Expected symlinkRefused, got \(error)")
                return
            }
        }
    }
}
