import CryptoKit
import Foundation

public enum UpdatePackageVerifier {
    private static let hexDigits: [Character] = Array("0123456789abcdef")

    public static func compareSemver(_ lhs: String, _ rhs: String) -> Int {
        func parts(_ raw: String) -> [Int] {
            var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
            if let dash = s.firstIndex(of: "-") { s = String(s[..<dash]) }
            return s.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parts(lhs), b = parts(rhs)
        for i in 0..<max(a.count, b.count) {
            let av = i < a.count ? a[i] : 0, bv = i < b.count ? b[i] : 0
            if av != bv { return av < bv ? -1 : 1 }
        }
        return 0
    }

    public static func parseGitHubReleaseJSON(_ data: Data) -> ParsedGitHubRelease? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String, !tag.isEmpty else { return nil }
        let version = (tag.hasPrefix("v") || tag.hasPrefix("V")) ? String(tag.dropFirst()) : tag
        let title = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = (obj["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let assets = (obj["assets"] as? [[String: Any]]) ?? []
        let zips = assets.filter { ($0["name"] as? String ?? "").lowercased().hasSuffix(".zip") }
        let preferredZip = zips.first {
            let n = ($0["name"] as? String ?? "").lowercased()
            return n.contains("universal") || n.contains("arm64") || n.contains("macos")
        } ?? zips.first
        let shaAsset = assets.first {
            let n = ($0["name"] as? String ?? "").lowercased()
            return n.contains("sha256") || n.hasSuffix(".sha256")
        }
        return ParsedGitHubRelease(
            tagName: tag, version: version, title: (title?.isEmpty == false ? title! : tag), notes: notes,
            htmlURL: obj["html_url"] as? String, zipAssetName: preferredZip?["name"] as? String,
            zipAssetURL: preferredZip?["browser_download_url"] as? String,
            zipAssetSize: (preferredZip?["size"] as? NSNumber)?.int64Value,
            checksumURL: shaAsset?["browser_download_url"] as? String
        )
    }

    public static func parseSHA256Sums(_ text: String, filename: String) -> String? {
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let parts = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count == 2 else { continue }
            let digest = String(parts[0]).lowercased()
            var name = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            if (name == filename || (name as NSString).lastPathComponent == filename), digest.count == 64 { return digest }
        }
        return nil
    }

    public static func sha256Hex(of data: Data) -> String {
        var hex = String()
        hex.reserveCapacity(64)
        for byte in SHA256.hash(data: data) {
            hex.append(hexDigits[Int(byte >> 4)])
            hex.append(hexDigits[Int(byte & 0x0f)])
        }
        return hex
    }

    public static func verifySHA256(data: Data, expectedHex: String) -> Bool {
        let norm = expectedHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard norm.count == 64, norm.allSatisfy({ ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f") }) else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(sha256Hex(of: data).utf8, norm.utf8) { diff |= a ^ b }
        return diff == 0
    }

    public static func isSafeArchiveEntryPath(_ entryPath: String) -> Bool {
        let t = entryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.isEmpty && !t.hasPrefix("/") && !t.contains("\\") && !t.contains(":") && !t.split(separator: "/").contains("..")
    }

    public static func verifyExtractedDirectoryContainment(rootDirectory: URL, fileManager: FileManager = .default) -> Bool {
        let rootResolved = URL(fileURLWithPath: rootDirectory.path).resolvingSymlinksInPath().standardizedFileURL
        let rootPrefix = rootResolved.path.hasSuffix("/") ? rootResolved.path : rootResolved.path + "/"
        func isInside(_ url: URL) -> Bool { url.path == rootResolved.path || url.path.hasPrefix(rootPrefix) }
        guard let enumerator = fileManager.enumerator(at: rootResolved, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsPackageDescendants]) else { return false }
        for case let itemURL as URL in enumerator {
            guard isInside(URL(fileURLWithPath: itemURL.path).resolvingSymlinksInPath().standardizedFileURL) else { return false }
            if (try? itemURL.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true {
                guard let dest = try? fileManager.destinationOfSymbolicLink(atPath: itemURL.path) else { return false }
                let parent = itemURL.deletingLastPathComponent()
                guard isInside(URL(fileURLWithPath: dest, relativeTo: parent).standardizedFileURL),
                      isInside(URL(fileURLWithPath: dest, relativeTo: parent).resolvingSymlinksInPath().standardizedFileURL) else { return false }
            }
        }
        return true
    }

    public static func parseCodeSigning(dvOutput: String, drOutput: String) -> CodeSigningStatus {
        let lines = dvOutput.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let authorities = lines.compactMap { $0.hasPrefix("Authority=") ? String($0.dropFirst("Authority=".count)) : nil }
        let isAdhoc = lines.contains("Signature=adhoc") || authorities.isEmpty
        let drLine = drOutput.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.contains("designated =>") }
        let usesCDHashOnly = (drLine?.contains("cdhash") ?? false) && !(drLine?.contains("certificate") ?? false)
        return CodeSigningStatus(
            isStableSigned: !isAdhoc && !usesCDHashOnly,
            authority: authorities.first ?? (isAdhoc ? "Ad-hoc (resets TCC permissions on rebuild)" : "Unsigned"),
            designatedRequirement: drLine
        )
    }

    public static func verifyBundleIdentifier(at appBundle: URL, expectedBundleID: String) -> Bool {
        guard let data = try? Data(contentsOf: appBundle.appendingPathComponent("Contents/Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return false }
        return (plist["CFBundleIdentifier"] as? String) == expectedBundleID
    }

    public static func findAppBundle(in directory: URL, fileManager: FileManager = .default) -> URL? {
        let direct = directory.appendingPathComponent("Gemini Web Studio.app")
        if fileManager.fileExists(atPath: direct.path) { return direct }
        for item in (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            if item.pathExtension == "app" { return item }
            let nested = item.appendingPathComponent("Gemini Web Studio.app")
            if fileManager.fileExists(atPath: nested.path) { return nested }
        }
        return nil
    }
}
