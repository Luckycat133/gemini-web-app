import Foundation

public struct ApproverConfigStore: Sendable {
    public let configURL: URL

    public init(configURL: URL? = nil) {
        if let configURL {
            self.configURL = configURL
        } else {
            self.configURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".config/gemini-auto-approver/config.json")
        }
    }

    public func load() -> ApproverConfig {
        guard let data = try? Data(contentsOf: configURL),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return ApproverConfig()
        }

        let defaults = ApproverConfig()
        return ApproverConfig(
            backend: (dict["backend"] as? String) ?? defaults.backend,
            interval: (dict["interval"] as? Double)
                ?? (dict["interval"] as? Int).map(Double.init)
                ?? defaults.interval,
            preferPersistentAllow: (dict["prefer_persistent_allow"] as? Bool) ?? defaults.preferPersistentAllow,
            approveAllButtons: (dict["approve_all_buttons"] as? Bool) ?? defaults.approveAllButtons,
            allowDeleteGroup: (dict["allow_delete_group"] as? Bool) ?? defaults.allowDeleteGroup,
            requireLocalContext: (dict["require_local_context"] as? Bool) ?? defaults.requireLocalContext,
            restoreTab: (dict["restore_tab"] as? Bool) ?? defaults.restoreTab,
            skipQuestions: (dict["skip_questions"] as? Bool) ?? defaults.skipQuestions,
            extraAlwaysAllow: (dict["extra_always_allow"] as? [String]) ?? defaults.extraAlwaysAllow,
            extraConversationAllow: (dict["extra_conversation_allow"] as? [String]) ?? defaults.extraConversationAllow,
            extraAllow: (dict["extra_allow"] as? [String]) ?? defaults.extraAllow,
            extraAllowOnce: (dict["extra_allow_once"] as? [String]) ?? defaults.extraAllowOnce,
            extraDeny: (dict["extra_deny"] as? [String]) ?? defaults.extraDeny,
            ignoreLabels: (dict["ignore_labels"] as? [String]) ?? defaults.ignoreLabels
        )
    }

    public func save(_ config: ApproverConfig) throws {
        var merged: [String: Any] = [:]
        if let existingData = try? Data(contentsOf: configURL),
           let existing = try? JSONSerialization.jsonObject(with: existingData) as? [String: Any] {
            merged = existing
        }

        merged["backend"] = config.backend
        merged["interval"] = max(0.2, config.interval)
        merged["prefer_persistent_allow"] = config.preferPersistentAllow
        merged["approve_all_buttons"] = config.approveAllButtons
        merged["allow_delete_group"] = config.allowDeleteGroup
        merged["require_local_context"] = config.requireLocalContext
        merged["restore_tab"] = config.restoreTab
        merged["skip_questions"] = config.skipQuestions
        merged["extra_always_allow"] = config.extraAlwaysAllow
        merged["extra_conversation_allow"] = config.extraConversationAllow
        merged["extra_allow"] = config.extraAllow
        merged["extra_allow_once"] = config.extraAllowOnce
        merged["extra_deny"] = config.extraDeny
        merged["ignore_labels"] = config.ignoreLabels

        let dir = configURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: merged, options: [.prettyPrinted, .sortedKeys])
        var finalData = data
        finalData.append(0x0A)
        try finalData.write(to: configURL, options: [.atomic])
    }
}
