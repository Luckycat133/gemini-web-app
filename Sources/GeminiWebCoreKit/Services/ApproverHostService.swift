import Darwin
import Foundation

public enum ApproverHostService {
    public static func defaultConfigURL(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        homeDirectory.appendingPathComponent(".config/gemini-auto-approver/config.json")
    }

    public static func resolveApproverBinary(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        let fm = FileManager.default
        let localBin = homeDirectory.appendingPathComponent(".local/bin/gemini-auto-approve")
        if fm.isExecutableFile(atPath: localBin.path) {
            return localBin
        }

        let pathEnv = environment["PATH"] ?? "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        for dir in pathEnv.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(dir)).appendingPathComponent("gemini-auto-approve")
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    public static let knownSubcommands: Set<String> = ["watch", "once", "doctor"]
    private static let topLevelFlags: Set<String> = ["--help", "-h", "--version"]

    public static func parseArguments(
        _ arguments: [String],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> (configPath: String, extraArgs: [String]) {
        let defaultConfig = defaultConfigURL(homeDirectory: homeDirectory).path
        guard let flagIndex = arguments.firstIndex(of: "--run-approver") else {
            return (defaultConfig, [])
        }

        var configPath = defaultConfig
        var extraArgs: [String] = []
        var idx = flagIndex + 1
        while idx < arguments.count {
            let arg = arguments[idx]
            if arg == "--config", idx + 1 < arguments.count {
                configPath = arguments[idx + 1]
                idx += 2
                continue
            }
            if arg.hasPrefix("--config=") {
                configPath = String(arg.dropFirst("--config=".count))
                idx += 1
                continue
            }
            extraArgs.append(arg)
            idx += 1
        }
        return (configPath, extraArgs)
    }

    /// Builds forwarded `gemini-auto-approve` CLI arguments from `GeminiWebStudio --run-approver ...`.
    /// Supports `watch` (default), `once`, `doctor`, and top-level `--help`/`--version` cleanly.
    public static func buildForwardedArguments(
        _ arguments: [String],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> [String] {
        let defaultConfig = defaultConfigURL(homeDirectory: homeDirectory).path
        guard let flagIndex = arguments.firstIndex(of: "--run-approver") else {
            return ["watch", "--config", defaultConfig]
        }

        let rawArgs = Array(arguments[(flagIndex + 1)...])
        if let first = rawArgs.first, topLevelFlags.contains(first) {
            return rawArgs
        }

        let subcommand: String
        let remaining: [String]
        if let first = rawArgs.first, knownSubcommands.contains(first) {
            subcommand = first
            remaining = Array(rawArgs.dropFirst())
        } else {
            subcommand = "watch"
            remaining = rawArgs
        }

        let hasExplicitConfig = remaining.contains {
            $0 == "--config" || $0.hasPrefix("--config=") || $0 == "--no-config"
        }

        var forwarded = [subcommand]
        if !hasExplicitConfig {
            if subcommand == "watch" || fileExists(defaultConfig) {
                forwarded += ["--config", defaultConfig]
            }
        }
        forwarded += remaining
        return forwarded
    }

    public static func runApproverHostSync(
        arguments: [String] = CommandLine.arguments,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Int32 {
        guard let binaryURL = resolveApproverBinary(homeDirectory: homeDirectory, environment: environment) else {
            fputs("ApproverHostService: gemini-auto-approve binary not found.\n", stderr)
            return 127
        }

        let proc = Process()
        proc.executableURL = binaryURL
        proc.arguments = buildForwardedArguments(arguments, homeDirectory: homeDirectory)

        var env = ProcessInfo.processInfo.environment
        let pathEnv = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = "\(homeDirectory.appendingPathComponent(".local/bin").path):/opt/homebrew/bin:/usr/local/bin:\(pathEnv)"
        env["PYTHONUNBUFFERED"] = "1"
        proc.environment = env

        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.standardOutput
        proc.standardError = FileHandle.standardError

        let signalState = SignalForwardingState(process: proc)
        let sigtermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInitiated))
        let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global(qos: .userInitiated))

        SignalHandlerGuard.shared.acquire()

        sigtermSource.setEventHandler { signalState.forwardSignal(SIGTERM) }
        sigintSource.setEventHandler { signalState.forwardSignal(SIGINT) }
        sigtermSource.resume()
        sigintSource.resume()

        defer {
            sigtermSource.cancel()
            sigintSource.cancel()
            SignalHandlerGuard.shared.release()
        }

        do {
            try proc.run()
        } catch {
            fputs("ApproverHostService: failed to launch gemini-auto-approve: \(error.localizedDescription)\n", stderr)
            signalState.markExited()
            return 1
        }

        proc.waitUntilExit()
        signalState.markExited()
        return proc.terminationStatus
    }

    private final class SignalHandlerGuard: @unchecked Sendable {
        static let shared = SignalHandlerGuard()
        private let lock = NSLock()
        private var activeCount = 0
        private var previousTermHandler: (@convention(c) (Int32) -> Void)?
        private var previousIntHandler: (@convention(c) (Int32) -> Void)?

        func acquire() {
            lock.lock()
            defer { lock.unlock() }
            if activeCount == 0 {
                previousTermHandler = signal(SIGTERM, SIG_IGN)
                previousIntHandler = signal(SIGINT, SIG_IGN)
            }
            activeCount += 1
        }

        func release() {
            lock.lock()
            defer { lock.unlock() }
            guard activeCount > 0 else { return }
            activeCount -= 1
            if activeCount == 0 {
                if let prevTerm = previousTermHandler {
                    _ = signal(SIGTERM, prevTerm)
                }
                if let prevInt = previousIntHandler {
                    _ = signal(SIGINT, prevInt)
                }
                previousTermHandler = nil
                previousIntHandler = nil
            }
        }
    }

    private final class SignalForwardingState: @unchecked Sendable {
        private let lock = NSLock()
        private weak var process: Process?
        private var pid: pid_t?
        private var exited = false

        init(process: Process) {
            self.process = process
            let candidatePID = process.processIdentifier
            self.pid = candidatePID > 0 ? candidatePID : nil
        }

        func forwardSignal(_ sig: Int32) {
            lock.lock()
            defer { lock.unlock() }
            guard !exited, let proc = process, proc.isRunning else {
                pid = nil
                return
            }
            let currentPID = proc.processIdentifier
            guard currentPID > 0 else { return }
            if let trackedPID = pid, trackedPID != currentPID {
                pid = nil
                return
            }
            pid = currentPID
            kill(currentPID, sig)
        }

        func markExited() {
            lock.lock()
            exited = true
            pid = nil
            process = nil
            lock.unlock()
        }
    }
}
