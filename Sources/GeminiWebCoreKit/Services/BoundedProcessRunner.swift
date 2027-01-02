import Darwin
import Foundation
import os

public struct BoundedProcessExecution: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout, stderr: String
    public let timedOut: Bool
    public let launchError: String?

    public init(exitCode: Int32, stdout: String, stderr: String, timedOut: Bool = false, launchError: String? = nil) {
        self.exitCode = exitCode; self.stdout = stdout; self.stderr = stderr
        self.timedOut = timedOut; self.launchError = launchError
    }
}

/// Unified bounded subprocess execution engine with `/dev/null` stdin, pipe-EOF draining, and SIGTERM -> SIGKILL escalation.
public enum BoundedProcessRunner {
    private struct CaptureState: Sendable {
        var finished = false
        var timedOut = false
        var closed = (out: false, err: false)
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
        env["PATH"] = (env["PATH"].flatMap { $0.isEmpty ? nil : "\(extraBins):\($0)" }) ?? "\(extraBins):/usr/bin:/bin:/usr/sbin:/sbin"
        for (k, v) in extra { env[k] = v }
        return env
    }

    public static func run(
        executable: String, arguments: [String], workingDirectory: String? = nil, environment: [String: String]? = nil,
        timeoutSeconds: TimeInterval = 30, killGraceSeconds: TimeInterval = 3, launchFailureExitCode: Int32 = -1, timeoutExitCode: Int32? = nil
    ) async -> BoundedProcessExecution {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: runSync(
                    executable: executable, arguments: arguments, workingDirectory: workingDirectory, environment: environment,
                    timeoutSeconds: timeoutSeconds, killGraceSeconds: killGraceSeconds, launchFailureExitCode: launchFailureExitCode, timeoutExitCode: timeoutExitCode
                ))
            }
        }
    }

    public static func runSync(
        executable: String, arguments: [String], workingDirectory: String? = nil, environment: [String: String]? = nil,
        timeoutSeconds: TimeInterval = 30, killGraceSeconds: TimeInterval = 3, launchFailureExitCode: Int32 = -1, timeoutExitCode: Int32? = nil
    ) -> BoundedProcessExecution {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        proc.environment = environment ?? defaultAugmentedEnvironment()
        if let wd = workingDirectory, !wd.isEmpty { proc.currentDirectoryURL = URL(fileURLWithPath: wd) }
        proc.standardInput = FileHandle.nullDevice

        let outPipe = Pipe(), errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        let outHandle = outPipe.fileHandleForReading, errHandle = errPipe.fileHandleForReading
        let state = OSAllocatedUnfairLock(initialState: CaptureState())
        let killQueue = DispatchQueue.global(qos: .utility)

        let timeoutWork = DispatchWorkItem {
            guard state.withLock({ s in guard !s.finished, proc.isRunning else { return false }; s.timedOut = true; return true }) else { return }
            let pid = proc.processIdentifier
            proc.terminate()
            killQueue.asyncAfter(deadline: .now() + max(0.1, killGraceSeconds)) {
                if state.withLock({ !$0.finished }) && proc.isRunning && pid > 0 { kill(pid, SIGKILL) }
            }
        }

        do { try proc.run() } catch {
            try? outHandle.close(); try? errHandle.close()
            return BoundedProcessExecution(exitCode: launchFailureExitCode, stdout: "", stderr: error.localizedDescription, launchError: error.localizedDescription)
        }
        killQueue.asyncAfter(deadline: .now() + max(0.1, timeoutSeconds), execute: timeoutWork)

        let group = DispatchGroup()
        func attachPipe(_ handle: FileHandle, isStdErr: Bool) {
            group.enter()
            handle.readabilityHandler = { h in
                let chunk = h.availableData
                if chunk.isEmpty {
                    h.readabilityHandler = nil
                    let shouldLeave = state.withLock { s -> Bool in
                        if isStdErr { guard !s.closed.err else { return false }; s.closed.err = true }
                        else { guard !s.closed.out else { return false }; s.closed.out = true }
                        return true
                    }
                    if shouldLeave { group.leave() }
                } else {
                    state.withLock { if isStdErr { $0.errData.append(chunk) } else { $0.outData.append(chunk) } }
                }
            }
        }
        attachPipe(outHandle, isStdErr: false)
        attachPipe(errHandle, isStdErr: true)

        proc.waitUntilExit()
        timeoutWork.cancel()
        let wasTimedOut = state.withLock { s in s.finished = true; return s.timedOut }

        if group.wait(timeout: .now() + 1.0) == .timedOut {
            outHandle.readabilityHandler = nil; errHandle.readabilityHandler = nil
            let (lo, le) = state.withLock { s -> (Bool, Bool) in
                let r = (!s.closed.out, !s.closed.err); s.closed = (true, true); return r
            }
            if lo { group.leave() }; if le { group.leave() }
        }

        let (outData, errData) = state.withLock { ($0.outData, $0.errData) }
        try? outHandle.close(); try? errHandle.close()
        return BoundedProcessExecution(
            exitCode: (wasTimedOut ? timeoutExitCode : nil) ?? proc.terminationStatus,
            stdout: String(decoding: outData, as: UTF8.self),
            stderr: String(decoding: errData, as: UTF8.self),
            timedOut: wasTimedOut
        )
    }
}
