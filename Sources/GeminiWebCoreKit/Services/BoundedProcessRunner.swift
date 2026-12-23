import Darwin
import Foundation
import os

public struct BoundedProcessExecution: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool
    public let launchError: String?

    public init(
        exitCode: Int32,
        stdout: String,
        stderr: String,
        timedOut: Bool = false,
        launchError: String? = nil
    ) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
        self.launchError = launchError
    }
}

/// Unified bounded subprocess execution engine shared across ModuleManager,
/// CookieRefreshService, and UpdateService.
///
/// Eliminates triplicated Process/Pipe/NSLock/SIGKILL runners while guaranteeing:
///   - standardInput isolated to `/dev/null` so child CLIs never block on TTY prompts
///   - bounded `DispatchGroup` pipe-EOF draining so trailing stdout/stderr chunks are never truncated
///   - graceful `SIGTERM` followed by escalated `SIGKILL` after `killGraceSeconds`
///   - explicit pipe file-descriptor closure
public enum BoundedProcessRunner {
    private struct CaptureState: Sendable {
        var finished = false
        var timedOut = false
        var outClosed = false
        var errClosed = false
        var outData = Data()
        var errData = Data()
    }

    public static func defaultAugmentedEnvironment(
        base: [String: String] = ProcessInfo.processInfo.environment,
        extra: [String: String] = [:]
    ) -> [String: String] {
        var env = base
        let home = env["HOME"] ?? NSHomeDirectory()
        let extraBins = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin"
        if let existingPath = env["PATH"], !existingPath.isEmpty {
            env["PATH"] = "\(extraBins):\(existingPath)"
        } else {
            env["PATH"] = "\(extraBins):/usr/bin:/bin:/usr/sbin:/sbin"
        }
        for (key, value) in extra {
            env[key] = value
        }
        return env
    }

    public static func run(
        executable: String,
        arguments: [String],
        workingDirectory: String? = nil,
        environment: [String: String]? = nil,
        timeoutSeconds: TimeInterval = 30,
        killGraceSeconds: TimeInterval = 3,
        launchFailureExitCode: Int32 = -1,
        timeoutExitCode: Int32? = nil
    ) async -> BoundedProcessExecution {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = runSync(
                    executable: executable,
                    arguments: arguments,
                    workingDirectory: workingDirectory,
                    environment: environment,
                    timeoutSeconds: timeoutSeconds,
                    killGraceSeconds: killGraceSeconds,
                    launchFailureExitCode: launchFailureExitCode,
                    timeoutExitCode: timeoutExitCode
                )
                continuation.resume(returning: result)
            }
        }
    }

    public static func runSync(
        executable: String,
        arguments: [String],
        workingDirectory: String? = nil,
        environment: [String: String]? = nil,
        timeoutSeconds: TimeInterval = 30,
        killGraceSeconds: TimeInterval = 3,
        launchFailureExitCode: Int32 = -1,
        timeoutExitCode: Int32? = nil
    ) -> BoundedProcessExecution {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        proc.environment = environment ?? defaultAugmentedEnvironment()
        if let wd = workingDirectory, !wd.isEmpty {
            proc.currentDirectoryURL = URL(fileURLWithPath: wd)
        }
        proc.standardInput = FileHandle.nullDevice

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let outHandle = outPipe.fileHandleForReading
        let errHandle = errPipe.fileHandleForReading
        let state = OSAllocatedUnfairLock(initialState: CaptureState())
        let killQueue = DispatchQueue.global(qos: .utility)

        let timeoutWork = DispatchWorkItem {
            let shouldTerminate = state.withLock { s -> Bool in
                guard !s.finished, proc.isRunning else { return false }
                s.timedOut = true
                return true
            }
            guard shouldTerminate else { return }
            let childPID = proc.processIdentifier
            proc.terminate()
            killQueue.asyncAfter(deadline: .now() + max(0.1, killGraceSeconds)) {
                let stillRunning = state.withLock { !$0.finished }
                if stillRunning && proc.isRunning && childPID > 0 {
                    kill(childPID, SIGKILL)
                }
            }
        }

        do {
            try proc.run()
        } catch {
            try? outHandle.close()
            try? errHandle.close()
            return BoundedProcessExecution(
                exitCode: launchFailureExitCode,
                stdout: "",
                stderr: error.localizedDescription,
                timedOut: false,
                launchError: error.localizedDescription
            )
        }

        killQueue.asyncAfter(deadline: .now() + max(0.1, timeoutSeconds), execute: timeoutWork)

        let group = DispatchGroup()
        group.enter()
        group.enter()

        outHandle.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                let shouldLeave = state.withLock { s -> Bool in
                    if s.outClosed { return false }
                    s.outClosed = true
                    return true
                }
                if shouldLeave { group.leave() }
            } else {
                state.withLock { $0.outData.append(chunk) }
            }
        }

        errHandle.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                let shouldLeave = state.withLock { s -> Bool in
                    if s.errClosed { return false }
                    s.errClosed = true
                    return true
                }
                if shouldLeave { group.leave() }
            } else {
                state.withLock { $0.errData.append(chunk) }
            }
        }

        proc.waitUntilExit()
        timeoutWork.cancel()
        let wasTimedOut = state.withLock { s -> Bool in
            s.finished = true
            return s.timedOut
        }

        if group.wait(timeout: .now() + 1.0) == .timedOut {
            outHandle.readabilityHandler = nil
            errHandle.readabilityHandler = nil
            let (leaveOut, leaveErr) = state.withLock { s -> (Bool, Bool) in
                let lo = !s.outClosed
                let le = !s.errClosed
                s.outClosed = true
                s.errClosed = true
                return (lo, le)
            }
            if leaveOut { group.leave() }
            if leaveErr { group.leave() }
        }

        let (outData, errData) = state.withLock { ($0.outData, $0.errData) }
        try? outHandle.close()
        try? errHandle.close()

        let exitCode: Int32
        if wasTimedOut, let overrideCode = timeoutExitCode {
            exitCode = overrideCode
        } else {
            exitCode = proc.terminationStatus
        }

        return BoundedProcessExecution(
            exitCode: exitCode,
            stdout: String(decoding: outData, as: UTF8.self),
            stderr: String(decoding: errData, as: UTF8.self),
            timedOut: wasTimedOut,
            launchError: nil
        )
    }
}
