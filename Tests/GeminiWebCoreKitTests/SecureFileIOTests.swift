import Darwin
import Foundation
import XCTest
@testable import GeminiWebCoreKit

final class SecureFileIOTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("secure-file-io-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testSecureFileIOReadAndWriteEdgeCases() throws {
        let missingURL = tempDir.appendingPathComponent("missing.json")
        XCTAssertThrowsError(try SecureFileIO.readRegularFileNoFollow(missingURL)) { error in
            guard case let SecureFileIOError.posixFailure(op, errnoVal) = error else {
                XCTFail("Expected posixFailure, got \(error)")
                return
            }
            XCTAssertEqual(op, "open")
            XCTAssertEqual(errnoVal, ENOENT)
        }

        let dirURL = tempDir.appendingPathComponent("subdir")
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        XCTAssertThrowsError(try SecureFileIO.readRegularFileNoFollow(dirURL)) { error in
            guard case let SecureFileIOError.notRegularFile(url) = error else {
                XCTFail("Expected notRegularFile, got \(error)")
                return
            }
            XCTAssertEqual(url.path, dirURL.path)
        }

        let largeFileURL = tempDir.appendingPathComponent("large.bin")
        try Data(repeating: 0x42, count: 128).write(to: largeFileURL)
        XCTAssertThrowsError(try SecureFileIO.readRegularFileNoFollow(largeFileURL, maxBytes: 64)) { error in
            guard case let SecureFileIOError.fileTooLarge(url, size, maxBytes) = error else {
                XCTFail("Expected fileTooLarge, got \(error)")
                return
            }
            XCTAssertEqual(url.path, largeFileURL.path)
            XCTAssertEqual(size, 128)
            XCTAssertEqual(maxBytes, 64)
        }

        let outsideTarget = tempDir.appendingPathComponent("outside.json")
        try "{}".write(to: outsideTarget, atomically: true, encoding: .utf8)
        let symlinkDir = tempDir.appendingPathComponent("symlink-dir")
        try FileManager.default.createSymbolicLink(at: symlinkDir, withDestinationURL: dirURL)
        XCTAssertThrowsError(try SecureFileIO.writeAtomicPrivateFile(Data("x".utf8), to: symlinkDir.appendingPathComponent("a.json"))) { error in
            guard case SecureFileIOError.symlinkRefused = error else {
                XCTFail("Expected symlinkRefused for symlink ancestor dir, got \(error)")
                return
            }
        }

        let fileURL = tempDir.appendingPathComponent("atomic.json")
        try SecureFileIO.writeAtomicPrivateFile(Data("{\"b\":1,\"a\":2}".utf8), to: fileURL)
        let readBack = try SecureFileIO.readRegularFileNoFollow(fileURL)
        XCTAssertEqual(String(data: readBack, encoding: .utf8), "{\"b\":1,\"a\":2}")
    }

    func testSecureFileIORejectsAncestorSymlinkAndOversizedRead() throws {
        let realTargetDir = tempDir.appendingPathComponent("real-dir")
        try FileManager.default.createDirectory(at: realTargetDir, withIntermediateDirectories: true)
        let symlinkParent = tempDir.appendingPathComponent("link-parent")
        try FileManager.default.createSymbolicLink(at: symlinkParent, withDestinationURL: realTargetDir)
        let targetFile = symlinkParent.appendingPathComponent("secret.json")

        XCTAssertThrowsError(try SecureFileIO.writeAtomicPrivateFile(Data("{}".utf8), to: targetFile)) { error in
            guard case SecureFileIOError.symlinkRefused = error else {
                XCTFail("Expected symlinkRefused for ancestor symlink, got \(error)")
                return
            }
        }

        let largeFile = tempDir.appendingPathComponent("large.bin")
        try Data(repeating: 0x42, count: 2048).write(to: largeFile)
        XCTAssertThrowsError(try SecureFileIO.readRegularFileNoFollow(largeFile, maxBytes: 1024)) { error in
            guard case SecureFileIOError.fileTooLarge = error else {
                XCTFail("Expected fileTooLarge, got \(error)")
                return
            }
        }

        let symlinkFile = tempDir.appendingPathComponent("link-file.json")
        try FileManager.default.createSymbolicLink(at: symlinkFile, withDestinationURL: largeFile)
        XCTAssertThrowsError(try SecureFileIO.readRegularFileNoFollow(symlinkFile)) { error in
            guard case SecureFileIOError.symlinkRefused = error else {
                XCTFail("Expected symlinkRefused for symlinked file read, got \(error)")
                return
            }
        }
        XCTAssertThrowsError(try SecureFileIO.writeAtomicPrivateFile(Data("{}".utf8), to: symlinkFile)) { error in
            guard case SecureFileIOError.symlinkRefused = error else {
                XCTFail("Expected symlinkRefused for symlinked file write, got \(error)")
                return
            }
        }
    }
}
