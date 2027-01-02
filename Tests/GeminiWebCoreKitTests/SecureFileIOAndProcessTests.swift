import Darwin
import Foundation
import Testing
@testable import GeminiWebCoreKit

struct SecureFileIOAndProcessTests {
    @Test
    func secureFileIOReadWriteSizeLimitsAndSymlinkGuards() throws {
        let dir = try TestHelpers.makeTempDir("secure-io")
        defer { try? FileManager.default.removeItem(at: dir) }

        do {
            _ = try SecureFileIO.readRegularFileNoFollow(dir.appendingPathComponent("missing.json"))
            Issue.record("Expected ENOENT")
        } catch let SecureFileIOError.posixFailure(op, err) {
            #expect(op == "open" && err == ENOENT)
        }

        let sub = dir.appendingPathComponent("subdir")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        #expect(throws: SecureFileIOError.self) { _ = try SecureFileIO.readRegularFileNoFollow(sub) }

        let large = dir.appendingPathComponent("large.bin")
        try Data(repeating: 0x42, count: 128).write(to: large)
        do {
            _ = try SecureFileIO.readRegularFileNoFollow(large, maxBytes: 64)
            Issue.record("Expected fileTooLarge")
        } catch let SecureFileIOError.fileTooLarge(_, size, maxBytes) {
            #expect(size == 128 && maxBytes == 64)
        }

        let symDir = dir.appendingPathComponent("sym-dir")
        try FileManager.default.createSymbolicLink(at: symDir, withDestinationURL: sub)
        #expect(throws: SecureFileIOError.self) { try SecureFileIO.writeAtomicPrivateFile(Data("x".utf8), to: symDir.appendingPathComponent("a.json")) }

        let symFile = dir.appendingPathComponent("sym-file")
        try FileManager.default.createSymbolicLink(at: symFile, withDestinationURL: large)
        #expect(throws: SecureFileIOError.self) { _ = try SecureFileIO.readRegularFileNoFollow(symFile) }
        #expect(throws: SecureFileIOError.self) { try SecureFileIO.writeAtomicPrivateFile(Data("{}".utf8), to: symFile) }

        let target = dir.appendingPathComponent("atomic.json")
        try SecureFileIO.writeAtomicPrivateFile(Data("{\"b\":1,\"a\":2}".utf8), to: target)
        #expect(String(data: try SecureFileIO.readRegularFileNoFollow(target), encoding: .utf8) == "{\"b\":1,\"a\":2}")
    }

    @Test
    func boundedProcessRunnerLargeOutputTimeoutAndMissingBinary() async {
        let large = await BoundedProcessRunner.run(
            executable: "/bin/sh",
            arguments: ["-c", "python3 -c 'import sys; sys.stdout.write(\"A\" * 131072); sys.stderr.write(\"B\" * 65536)'"],
            timeoutSeconds: 10
        )
        #expect(large.exitCode == 0 && !large.timedOut && large.launchError == nil && large.stdout.count == 131072 && large.stderr.count == 65536)

        let timeout = await BoundedProcessRunner.run(executable: "/bin/sh", arguments: ["-c", "sleep 5"], timeoutSeconds: 0.25, killGraceSeconds: 0.2, timeoutExitCode: 124)
        #expect(timeout.timedOut && timeout.exitCode == 124)

        let missing = await BoundedProcessRunner.run(executable: "/nonexistent/gemini-web-missing-binary", arguments: [], launchFailureExitCode: 127)
        #expect(missing.exitCode == 127 && !missing.timedOut && missing.launchError != nil)
    }
}
