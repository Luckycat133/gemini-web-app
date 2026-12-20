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
                    private var _outClosed = false
                    private var _errClosed = false
                    private var _outData = Data()
                    private var _errData = Data()

                    func beginTimeout(isRunning: () -> Bool, killItem: DispatchWorkItem) -> Bool {
                        lock.lock()
                        defer { lock.unlock() }
                        guard !_finished, isRunning() else { return false }
                        _sigkillWork = killItem
                        return true
                    }

                    func markFinished() {
                        lock.lock()
                        _finished = true
                        let item = _sigkillWork
                        _sigkillWork = nil
                        lock.unlock()
                        item?.cancel()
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
                        if !state.isFinished && proc.isRunning && childPID > 0 {
                            kill(childPID, SIGKILL)
                        }
                    }
                    guard state.beginTimeout(isRunning: { proc.isRunning }, killItem: killItem) else {
                        return
                    }
                    proc.terminate()
                    killQueue.asyncAfter(deadline: .now() + max(0.1, killGraceSeconds), execute: killItem)
                }

                do {
                    try proc.run()
                } catch {
                    continuation.resume(returning: CommandOutput(exitCode: -1, stdout: "", stderr: error.localizedDescription))
                    return
                }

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
