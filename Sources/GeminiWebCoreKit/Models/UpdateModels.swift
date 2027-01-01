import Foundation

public struct CodeSigningStatus: Sendable, Equatable {
    public let isStableSigned: Bool
    public let authority: String
    public let designatedRequirement: String?

    public init(isStableSigned: Bool, authority: String, designatedRequirement: String? = nil) {
        self.isStableSigned = isStableSigned
        self.authority = authority
        self.designatedRequirement = designatedRequirement
    }
}

public struct ParsedGitHubRelease: Sendable, Equatable {
    public let tagName: String
    public let version: String
    public let title: String
    public let notes: String
    public let htmlURL: String?
    public let zipAssetName: String?
    public let zipAssetURL: String?
    public let zipAssetSize: Int64?
    public let checksumURL: String?

    public init(
        tagName: String,
        version: String,
        title: String,
        notes: String,
        htmlURL: String?,
        zipAssetName: String?,
        zipAssetURL: String?,
        zipAssetSize: Int64?,
        checksumURL: String?
    ) {
        self.tagName = tagName
        self.version = version
        self.title = title
        self.notes = notes
        self.htmlURL = htmlURL
        self.zipAssetName = zipAssetName
        self.zipAssetURL = zipAssetURL
        self.zipAssetSize = zipAssetSize
        self.checksumURL = checksumURL
    }
}

public struct AppUpdateStatus: Sendable, Equatable {
    public let currentVersion: String
    public let currentCommit: String?
    public let latestVersion: String?
    public let latestCommit: String?
    public let latestSummary: String?
    public let latestTag: String?
    public let releaseNotes: String?
    public let releaseAssetName: String?
    public let releaseAssetURL: String?
    public let releaseAssetSize: Int64?
    public let releaseChecksumURL: String?
    public let releasePageURL: String?
    public let commitsBehind: Int
    public let updateAvailable: Bool
    public let repoPath: String?
    public let repoDirty: Bool
    public let signing: CodeSigningStatus
    public let checkedAt: Date
    public let errorMessage: String?

    public var canHotUpdateBinary: Bool {
        releaseAssetURL != nil
    }

    public init(
        currentVersion: String,
        currentCommit: String? = nil,
        latestVersion: String? = nil,
        latestCommit: String? = nil,
        latestSummary: String? = nil,
        latestTag: String? = nil,
        releaseNotes: String? = nil,
        releaseAssetName: String? = nil,
        releaseAssetURL: String? = nil,
        releaseAssetSize: Int64? = nil,
        releaseChecksumURL: String? = nil,
        releasePageURL: String? = nil,
        commitsBehind: Int = 0,
        updateAvailable: Bool = false,
        repoPath: String? = nil,
        repoDirty: Bool = false,
        signing: CodeSigningStatus = CodeSigningStatus(isStableSigned: false, authority: "Unknown"),
        checkedAt: Date = Date(),
        errorMessage: String? = nil
    ) {
        self.currentVersion = currentVersion
        self.currentCommit = currentCommit
        self.latestVersion = latestVersion
        self.latestCommit = latestCommit
        self.latestSummary = latestSummary
        self.latestTag = latestTag
        self.releaseNotes = releaseNotes
        self.releaseAssetName = releaseAssetName
        self.releaseAssetURL = releaseAssetURL
        self.releaseAssetSize = releaseAssetSize
        self.releaseChecksumURL = releaseChecksumURL
        self.releasePageURL = releasePageURL
        self.commitsBehind = commitsBehind
        self.updateAvailable = updateAvailable
        self.repoPath = repoPath
        self.repoDirty = repoDirty
        self.signing = signing
        self.checkedAt = checkedAt
        self.errorMessage = errorMessage
    }
}

public struct UpdateApplyResult: Sendable, Equatable {
    public let ok: Bool
    public let message: String
    public let shouldRelaunch: Bool

    public init(ok: Bool, message: String, shouldRelaunch: Bool = false) {
        self.ok = ok
        self.message = message
        self.shouldRelaunch = shouldRelaunch
    }
}

public struct ProcessResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}
