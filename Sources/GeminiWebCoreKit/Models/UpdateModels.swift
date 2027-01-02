import Foundation

public struct CodeSigningStatus: Sendable, Equatable {
    public let isStableSigned: Bool
    public let authority: String
    public let designatedRequirement: String?

    public init(isStableSigned: Bool, authority: String, designatedRequirement: String? = nil) {
        self.isStableSigned = isStableSigned; self.authority = authority; self.designatedRequirement = designatedRequirement
    }
}

public struct ParsedGitHubRelease: Sendable, Equatable {
    public let tagName, version, title, notes: String
    public let htmlURL, zipAssetName, zipAssetURL, checksumURL: String?
    public let zipAssetSize: Int64?

    public init(
        tagName: String, version: String, title: String, notes: String, htmlURL: String?,
        zipAssetName: String?, zipAssetURL: String?, zipAssetSize: Int64?, checksumURL: String?
    ) {
        self.tagName = tagName; self.version = version; self.title = title; self.notes = notes
        self.htmlURL = htmlURL; self.zipAssetName = zipAssetName; self.zipAssetURL = zipAssetURL
        self.zipAssetSize = zipAssetSize; self.checksumURL = checksumURL
    }
}

public struct AppUpdateStatus: Sendable, Equatable {
    public let currentVersion: String
    public let currentCommit, latestVersion, latestCommit, latestSummary, latestTag, releaseNotes: String?
    public let releaseAssetName, releaseAssetURL, releaseChecksumURL, releasePageURL, repoPath, errorMessage: String?
    public let releaseAssetSize: Int64?
    public let commitsBehind: Int
    public let updateAvailable, repoDirty: Bool
    public let signing: CodeSigningStatus
    public let checkedAt: Date

    public var canHotUpdateBinary: Bool { releaseAssetURL != nil }

    public init(
        currentVersion: String, currentCommit: String? = nil, latestVersion: String? = nil, latestCommit: String? = nil,
        latestSummary: String? = nil, latestTag: String? = nil, releaseNotes: String? = nil,
        releaseAssetName: String? = nil, releaseAssetURL: String? = nil, releaseAssetSize: Int64? = nil,
        releaseChecksumURL: String? = nil, releasePageURL: String? = nil, commitsBehind: Int = 0,
        updateAvailable: Bool = false, repoPath: String? = nil, repoDirty: Bool = false,
        signing: CodeSigningStatus = CodeSigningStatus(isStableSigned: false, authority: "Unknown"),
        checkedAt: Date = Date(), errorMessage: String? = nil
    ) {
        self.currentVersion = currentVersion; self.currentCommit = currentCommit; self.latestVersion = latestVersion
        self.latestCommit = latestCommit; self.latestSummary = latestSummary; self.latestTag = latestTag
        self.releaseNotes = releaseNotes; self.releaseAssetName = releaseAssetName; self.releaseAssetURL = releaseAssetURL
        self.releaseAssetSize = releaseAssetSize; self.releaseChecksumURL = releaseChecksumURL
        self.releasePageURL = releasePageURL; self.commitsBehind = commitsBehind; self.updateAvailable = updateAvailable
        self.repoPath = repoPath; self.repoDirty = repoDirty; self.signing = signing
        self.checkedAt = checkedAt; self.errorMessage = errorMessage
    }
}

public struct UpdateApplyResult: Sendable, Equatable {
    public let ok, shouldRelaunch: Bool
    public let message: String

    public init(ok: Bool, message: String, shouldRelaunch: Bool = false) {
        self.ok = ok; self.message = message; self.shouldRelaunch = shouldRelaunch
    }
}

public struct ProcessResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout, stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode; self.stdout = stdout; self.stderr = stderr
    }
}
