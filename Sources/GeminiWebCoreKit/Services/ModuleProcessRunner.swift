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
        let exec = await BoundedProcessRunner.run(
            executable: executable,
            arguments: arguments,
            timeoutSeconds: timeoutSeconds,
            killGraceSeconds: killGraceSeconds,
            launchFailureExitCode: -1
        )
        return CommandOutput(exitCode: exec.exitCode, stdout: exec.stdout, stderr: exec.stderr)
    }
}
