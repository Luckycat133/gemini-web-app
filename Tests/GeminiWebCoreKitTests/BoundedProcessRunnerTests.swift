import Foundation
@testable import GeminiWebCoreKit
import XCTest

final class BoundedProcessRunnerTests: XCTestCase {
    func testRunCapturesLargeStdoutAndStderrWithoutTruncation() async {
        let exec = await BoundedProcessRunner.run(
            executable: "/bin/sh",
            arguments: ["-c", "python3 -c 'import sys; sys.stdout.write(\"A\" * 131072); sys.stderr.write(\"B\" * 65536)'"],
            timeoutSeconds: 10
        )
        XCTAssertEqual(exec.exitCode, 0)
        XCTAssertFalse(exec.timedOut)
        XCTAssertNil(exec.launchError)
        XCTAssertEqual(exec.stdout.count, 131072)
        XCTAssertEqual(exec.stderr.count, 65536)
    }

    func testRunEnforcesTimeoutAndReturnsConfiguredTimeoutExitCode() async {
        let exec = await BoundedProcessRunner.run(
            executable: "/bin/sh",
            arguments: ["-c", "sleep 5"],
            timeoutSeconds: 0.25,
            killGraceSeconds: 0.2,
            timeoutExitCode: 124
        )
        XCTAssertTrue(exec.timedOut)
        XCTAssertEqual(exec.exitCode, 124)
    }

    func testRunReportsLaunchFailureExitCodeForMissingExecutable() async {
        let exec = await BoundedProcessRunner.run(
            executable: "/nonexistent/gemini-web-missing-binary",
            arguments: [],
            launchFailureExitCode: 127
        )
        XCTAssertEqual(exec.exitCode, 127)
        XCTAssertFalse(exec.timedOut)
        XCTAssertNotNil(exec.launchError)
    }
}
