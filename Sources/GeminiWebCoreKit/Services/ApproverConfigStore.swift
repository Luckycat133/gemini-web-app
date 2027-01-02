import Foundation

public enum ApproverConfigStoreError: Error, LocalizedError, Sendable {
    case symlinkRefused(URL)
    case corruptConfig(URL, String)

    public var errorDescription: String? {
        switch self {
        case .symlinkRefused(let url):
            return "Refusing to write config through symlink at \(url.path)"
        case .corruptConfig(let url, let reason):
            return "Refusing to overwrite unreadable or corrupt config at \(url.path): \(reason)"
        }
    }
}

public struct ApproverConfigStore: Sendable {
    public let configURL: URL

    public init(configURL: URL? = nil) {
        self.configURL = configURL ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/gemini-auto-approver/config.json")
    }

    public func load() -> ApproverConfig {
        guard let data = try? SecureFileIO.readRegularFileNoFollow(configURL),
              let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ApproverConfig()
        }
        let def = ApproverConfig()
        return ApproverConfig(
            backend: (d["backend"] as? String) ?? def.backend,
            interval: (d["interval"] as? Double) ?? (d["interval"] as? Int).map(Double.init) ?? def.interval,
            preferPersistentAllow: (d["prefer_persistent_allow"] as? Bool) ?? def.preferPersistentAllow,
            approveAllButtons: (d["approve_all_buttons"] as? Bool) ?? def.approveAllButtons,
            allowDeleteGroup: (d["allow_delete_group"] as? Bool) ?? def.allowDeleteGroup,
            requireLocalContext: (d["require_local_context"] as? Bool) ?? def.requireLocalContext,
            restoreTab: (d["restore_tab"] as? Bool) ?? def.restoreTab,
            skipQuestions: (d["skip_questions"] as? Bool) ?? def.skipQuestions,
            extraAlwaysAllow: (d["extra_always_allow"] as? [String]) ?? def.extraAlwaysAllow,
            extraConversationAllow: (d["extra_conversation_allow"] as? [String]) ?? def.extraConversationAllow,
            extraAllow: (d["extra_allow"] as? [String]) ?? def.extraAllow,
            extraAllowOnce: (d["extra_allow_once"] as? [String]) ?? def.extraAllowOnce,
            extraDeny: (d["extra_deny"] as? [String]) ?? def.extraDeny,
            ignoreLabels: (d["ignore_labels"] as? [String]) ?? def.ignoreLabels
        )
    }

    public func save(_ config: ApproverConfig) throws {
        var merged: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: configURL.path) || SecureFileIO.isSymlinkLstat(at: configURL) {
            let existingData: Data
            do { existingData = try SecureFileIO.readRegularFileNoFollow(configURL) }
            catch SecureFileIOError.symlinkRefused(let sym) { throw ApproverConfigStoreError.symlinkRefused(sym) }
            catch { throw ApproverConfigStoreError.corruptConfig(configURL, error.localizedDescription) }
            guard let existing = try? JSONSerialization.jsonObject(with: existingData) as? [String: Any] else {
                throw ApproverConfigStoreError.corruptConfig(configURL, "invalid JSON object")
            }
            merged = existing
        }

        let fields: [String: Any] = [
            "backend": config.backend, "interval": max(0.2, config.interval),
            "prefer_persistent_allow": config.preferPersistentAllow, "approve_all_buttons": config.approveAllButtons,
            "allow_delete_group": config.allowDeleteGroup, "require_local_context": config.requireLocalContext,
            "restore_tab": config.restoreTab, "skip_questions": config.skipQuestions,
            "extra_always_allow": config.extraAlwaysAllow, "extra_conversation_allow": config.extraConversationAllow,
            "extra_allow": config.extraAllow, "extra_allow_once": config.extraAllowOnce,
            "extra_deny": config.extraDeny, "ignore_labels": config.ignoreLabels,
        ]
        for (k, v) in fields { merged[k] = v }

        if let sym = SecureFileIO.findSymlinkInAncestorsOrTarget(fileURL: configURL, directoryURL: configURL.deletingLastPathComponent()) {
            throw ApproverConfigStoreError.symlinkRefused(sym)
        }
        var data = try JSONSerialization.data(withJSONObject: merged, options: [.prettyPrinted, .sortedKeys])
        data.append(0x0A)
        do { try SecureFileIO.writeAtomicPrivateFile(data, to: configURL) }
        catch SecureFileIOError.symlinkRefused(let sym) { throw ApproverConfigStoreError.symlinkRefused(sym) }
    }
}
