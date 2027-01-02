import os
import Darwin
import Foundation

public enum ApproverHostService {
    public static let knownSubcommands: Set<String> = ["watch", "once", "doctor"]
    private static let topLevelFlags: Set<String> = ["--help", "-h", "--version"]

    public static func defaultConfigURL(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        homeDirectory.appendingPathComponent(".config/gemini-auto-approver/config.json")
    }

    public static func resolveApproverBinary(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        let fm = FileManager.default
        let localBin = homeDirectory.appendingPathComponent(".local/bin/gemini-auto-approve")
        if fm.isExecutableFile(atPath: localBin.path) { return localBin }
        let pathEnv = environment["PATH"] ?? "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        for dir in pathEnv.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(dir)).appendingPathComponent("gemini-auto-approve")
            if fm.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    public static func parseArguments(
        _ arguments: [String],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> (configPath: String, extraArgs: [String]) {
        let defaultConfig = defaultConfigURL(homeDirectory: homeDirectory).path
        guard let flagIndex = arguments.firstIndex(of: "--run-approver") else { return (defaultConfig, []) }
        var configPath = defaultConfig
        var extraArgs: [String] = []
        var idx = flagIndex + 1
        while idx < arguments.count {
            let arg = arguments[idx]
            if arg == "--config", idx + 1 < arguments.count {
                configPath = arguments[idx + 1]
                idx += 2
            } else if arg.hasPrefix("--config=") {
                configPath = String(arg.dropFirst("--config=".count))
                idx += 1
            } else {
                extraArgs.append(arg)
                idx += 1
            }
        }
        return (configPath, extraArgs)
    }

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
        if let first = rawArgs.first, topLevelFlags.contains(first) { return rawArgs }

        let subcommand = rawArgs.first.flatMap { knownSubcommands.contains($0) ? $0 : nil } ?? "watch"
        let remaining = rawArgs.first.map { knownSubcommands.contains($0) } == true ? Array(rawArgs.dropFirst()) : rawArgs
        let hasConfig = remaining.contains { $0 == "--config" || $0.hasPrefix("--config=") || $0 == "--no-config" }
        var forwarded = [subcommand]
        if !hasConfig && (subcommand == "watch" || fileExists(defaultConfig)) {
            forwarded += ["--config", defaultConfig]
        }
        return forwarded + remaining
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

        let signalState = SignalForwardingState()
        let sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInitiated))
        let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global(qos: .userInitiated))
        SignalHandlerGuard.shared.acquire()
        sigterm.setEventHandler { signalState.forwardSignal(SIGTERM) }
        sigint.setEventHandler { signalState.forwardSignal(SIGINT) }
        sigterm.resume()
        sigint.resume()
        defer {
            sigterm.cancel()
            sigint.cancel()
            SignalHandlerGuard.shared.release()
        }

        do {
            try proc.run()
            signalState.registerLaunched(pid: proc.processIdentifier)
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
        private struct GuardState: Sendable {
            var activeCount = 0
            var previousTerm: (@convention(c) (Int32) -> Void)?
            var previousInt: (@convention(c) (Int32) -> Void)?
        }
        private let state = OSAllocatedUnfairLock(initialState: GuardState())

        func acquire() {
            state.withLock { s in
                if s.activeCount == 0 {
                    s.previousTerm = signal(SIGTERM, SIG_IGN)
                    s.previousInt = signal(SIGINT, SIG_IGN)
                }
                s.activeCount += 1
            }
        }

        func release() {
            state.withLock { s in
                guard s.activeCount > 0 else { return }
                s.activeCount -= 1
                if s.activeCount == 0 {
                    if let prev = s.previousTerm { _ = signal(SIGTERM, prev) }
                    if let prev = s.previousInt { _ = signal(SIGINT, prev) }
                    s.previousTerm = nil
                    s.previousInt = nil
                }
            }
        }
    }

    private struct SignalForwardingState: Sendable {
        private struct Target: Sendable { var pid: pid_t = 0; var exited = false }
        private let state = OSAllocatedUnfairLock(initialState: Target())

        func registerLaunched(pid: pid_t) { state.withLock { if !$0.exited { $0.pid = pid } } }
        func forwardSignal(_ sig: Int32) {
            let pid = state.withLock { (!$0.exited && $0.pid > 0) ? $0.pid : 0 }
            if pid > 0 { kill(pid, sig) }
        }
        func markExited() { state.withLock { $0.exited = true; $0.pid = 0 } }
    }
}
