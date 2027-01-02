import Foundation
import Testing
@testable import GeminiWebCoreKit

struct ApproverConfigStoreTests {
    @Test
    func defaultsSaveClampPreservesUnknownKeysAndPermissions() throws {
        let dir = try TestHelpers.makeTempDir("approver-cfg")
        defer { try? FileManager.default.removeItem(at: dir) }

        let missing = ApproverConfigStore(configURL: dir.appendingPathComponent("missing/config.json")).load()
        #expect(missing.backend == "auto" && missing.interval == 3.0 && missing.preferPersistentAllow && missing.skipQuestions && !missing.allowDeleteGroup)

        let url = dir.appendingPathComponent("nested/config.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"custom_flag": true, "nested": {"k": "v"}, "backend": "ax"}"#.utf8).write(to: url)

        let store = ApproverConfigStore(configURL: url)
        var cfg = store.load()
        #expect(cfg.backend == "ax")
        cfg.backend = "cua"
        cfg.interval = 0.05
        cfg.allowDeleteGroup = true
        cfg.extraAllow = ["Confirm"]
        try store.save(cfg)

        let reloaded = store.load()
        #expect(reloaded.backend == "cua" && abs(reloaded.interval - 0.2) < 0.0001 && reloaded.allowDeleteGroup && reloaded.extraAllow == ["Confirm"])
        let raw = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(raw["custom_flag"] as? Bool == true && (raw["nested"] as? [String: Any])?["k"] as? String == "v")
        #expect((try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue == 0o600)

        let freshURL = dir.appendingPathComponent("fresh/config.json")
        try ApproverConfigStore(configURL: freshURL).save(ApproverConfig())
        #expect((try FileManager.default.attributesOfItem(atPath: freshURL.deletingLastPathComponent().path)[.posixPermissions] as? NSNumber)?.intValue == 0o700)
    }

    @Test
    func refusesSymlinksCorruptJSONAndReadOnlyParent() throws {
        let dir = try TestHelpers.makeTempDir("approver-sec")
        defer { try? FileManager.default.removeItem(at: dir) }

        let outside = dir.appendingPathComponent("outside.json")
        try "{\"sentinel\": true}\n".write(to: outside, atomically: true, encoding: .utf8)
        let symFile = dir.appendingPathComponent("config.json")
        try FileManager.default.createSymbolicLink(at: symFile, withDestinationURL: outside)
        #expect(throws: ApproverConfigStoreError.self) { try ApproverConfigStore(configURL: symFile).save(ApproverConfig()) }
        #expect(try String(contentsOf: outside, encoding: .utf8) == "{\"sentinel\": true}\n")

        let realDir = dir.appendingPathComponent("real", isDirectory: true)
        try FileManager.default.createDirectory(at: realDir, withIntermediateDirectories: true)
        let symDir = dir.appendingPathComponent("link-dir", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: symDir, withDestinationURL: realDir)
        let ancestorFile = symDir.appendingPathComponent("config.json")
        #expect(throws: ApproverConfigStoreError.self) { try ApproverConfigStore(configURL: ancestorFile).save(ApproverConfig()) }
        #expect(!FileManager.default.fileExists(atPath: ancestorFile.path))

        let corruptURL = dir.appendingPathComponent("corrupt.json")
        try "{not valid json!!!".write(to: corruptURL, atomically: true, encoding: .utf8)
        let corruptStore = ApproverConfigStore(configURL: corruptURL)
        #expect(corruptStore.load().backend == "auto")
        #expect(throws: ApproverConfigStoreError.self) { try corruptStore.save(ApproverConfig()) }
        #expect(try String(contentsOf: corruptURL, encoding: .utf8) == "{not valid json!!!")

        let lockedDir = dir.appendingPathComponent("locked", isDirectory: true)
        try FileManager.default.createDirectory(at: lockedDir, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: lockedDir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedDir.path) }
        if geteuid() != 0 {
            let lockedCfg = lockedDir.appendingPathComponent("config.json")
            #expect(throws: Error.self) { try ApproverConfigStore(configURL: lockedCfg).save(ApproverConfig()) }
            #expect(!FileManager.default.fileExists(atPath: lockedCfg.path))
        }
    }
}
