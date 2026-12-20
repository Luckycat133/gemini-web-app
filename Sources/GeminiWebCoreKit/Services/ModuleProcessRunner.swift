import Darwin
import Foundation

public struct CommandOutput: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public typealias CommandRunner = @Sendable (String, [String]) async -> CommandOutput

extension ModuleManager {
    public static let defaultRunner: CommandRunner = { executable, arguments in
        await runProcess(executable: executable, arguments: arguments)
    }

    internal static func runProcess(
        executable: String,
        arguments: [String],
        timeoutSeconds: TimeInterval = 30,
        killGraceSeconds: TimeInterval = 3
    ) async -> CommandOutput {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                var env = ProcessInfo.processInfo.environment
                let home = NSHomeDirectory()
                let basePath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
                env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:\(basePath)"
                proc.environment = env
                proc.standardInput = FileHandle.nullDevice
                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe

                final class RunnerState: @unchecked Sendable {
                    private let lock = NSLock()
                    private var _finished = false
                    private var _sigkillWork: DispatchWorkItem?
                    private var _timeoutWork: DispatchWorkItem?
                    private var _processGroupID: pid_t = 0
                    private var _pgidRegistered = false
                    private var _outClosed = false
                    private var _errClosed = false
                    private var _outData = Data()
                    private var _errData = Data()

                    func registerProcessGroup(_ pgid: pid_t) {
                        lock.lock()
                        _processGroupID = pgid
                        _pgidRegistered = pgid > 0
                        lock.unlock()
                    }

                    func setTimeoutWork(_ work: DispatchWorkItem) {
                        lock.lock()
                        let shouldCancel = _finished
                        if !shouldCancel {
                            _timeoutWork = work
                        }
                        lock.unlock()
                        if shouldCancel {
                            work.cancel()
                        }
                    }

                    func beginTimeout(isRunning: () -> Bool, killItem: DispatchWorkItem?) -> (allowed: Bool, pgid: pid_t) {
                        lock.lock()
                        defer { lock.unlock() }
                        guard !_finished, _pgidRegistered, isRunning() else { return (false, 0) }
                        if let killItem {
                            _sigkillWork = killItem
                        }
                        return (true, _processGroupID)
                    }

                    func activeProcessGroupForKill(isRunning: () -> Bool) -> pid_t {
                        lock.lock()
                        defer { lock.unlock() }
                        guard !_finished, _pgidRegistered, isRunning() else { return 0 }
                        return _processGroupID
                    }

                    func markFinished() {
                        lock.lock()
                        _finished = true
                        let killItem = _sigkillWork
                        let timeoutItem = _timeoutWork
                        _sigkillWork = nil
                        _timeoutWork = nil
                        lock.unlock()
                        killItem?.cancel()
                        timeoutItem?.cancel()
                    }

                    var isFinished: Bool {
                        lock.lock()
                        defer { lock.unlock() }
                        return _finished
                    }

                    func appendOut(_ chunk: Data) {
                        lock.lock()
                        _outData.append(chunk)
                        lock.unlock()
                    }

                    func appendErr(_ chunk: Data) {
                        lock.lock()
                        _errData.append(chunk)
                        lock.unlock()
                    }

                    func markOutEOF() -> Bool {
                        lock.lock()
                        defer { lock.unlock() }
                        if _outClosed { return false }
                        _outClosed = true
                        return true
                    }

                    func markErrEOF() -> Bool {
                        lock.lock()
                        defer { lock.unlock() }
                        if _errClosed { return false }
                        _errClosed = true
                        return true
                    }

                    func snapshotOutputs() -> (out: Data, err: Data) {
                        lock.lock()
                        defer { lock.unlock() }
                        return (_outData, _errData)
                    }
                }

                let state = RunnerState()
                let killQueue = DispatchQueue.global(qos: .utility)
                let timeoutWork = DispatchWorkItem {
                    let childPID = proc.processIdentifier
                    let killItem = DispatchWorkItem {
                        guard !state.isFinished, childPID > 0 else { return }
                        let pgid = state.activeProcessGroupForKill(isRunning: { proc.isRunning })
                        if pgid > 0 {
                            _ = kill(-pgid, SIGKILL)
                        }
                    }
                    let timeoutCheck = state.beginTimeout(isRunning: { proc.isRunning }, killItem: killItem)
                    guard timeoutCheck.allowed else {
                        return
                    }
                    if timeoutCheck.pgid > 0 {
                        _ = kill(-timeoutCheck.pgid, SIGTERM)
                    }
                    proc.terminate()
                    killQueue.asyncAfter(deadline: .now() + max(0.1, killGraceSeconds), execute: killItem)
                }

                do {
                    try proc.run()
                } catch {
                    state.markFinished()
                    continuation.resume(returning: CommandOutput(exitCode: -1, stdout: "", stderr: error.localizedDescription))
                    return
                }

                let pid = proc.processIdentifier
                if pid > 0 {
                    let pgidResult = setpgid(pid, pid)
                    if pgidResult == 0 {
                        state.registerProcessGroup(pid)
                    } else {
                        let currentPGID = getpgid(pid)
                        if currentPGID > 0 && currentPGID != getpgrp() {
                            state.registerProcessGroup(currentPGID)
                        }
                    }
                }
                state.setTimeoutWork(timeoutWork)
                killQueue.asyncAfter(deadline: .now() + max(0.1, timeoutSeconds), execute: timeoutWork)

                let group = DispatchGroup()
                let outHandle = outPipe.fileHandleForReading
                let errHandle = errPipe.fileHandleForReading
                group.enter()
                group.enter()

                outHandle.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    if chunk.isEmpty {
                        handle.readabilityHandler = nil
                        if state.markOutEOF() {
                            group.leave()
                        }
                    } else {
                        state.appendOut(chunk)
                    }
                }
                errHandle.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    if chunk.isEmpty {
                        handle.readabilityHandler = nil
                        if state.markErrEOF() {
                            group.leave()
                        }
                    } else {
                        state.appendErr(chunk)
                    }
                }

                proc.waitUntilExit()
                timeoutWork.cancel()
                state.markFinished()

                if group.wait(timeout: .now() + 1.0) == .timedOut {
                    outHandle.readabilityHandler = nil
                    errHandle.readabilityHandler = nil
                    if state.markOutEOF() {
                        group.leave()
                    }
                    if state.markErrEOF() {
                        group.leave()
                    }
                }

                let outputs = state.snapshotOutputs()
                try? outHandle.close()
                try? errHandle.close()
                let out = String(decoding: outputs.out, as: UTF8.self)
                let err = String(decoding: outputs.err, as: UTF8.self)
                continuation.resume(returning: CommandOutput(exitCode: proc.terminationStatus, stdout: out, stderr: err))
            }
        }
    }
}
