import CryptoKit
import Foundation

public enum UpdatePackageVerifier {
    public static func compareSemver(_ lhs: String, _ rhs: String) -> Int {
        func parts(_ raw: String) -> [Int] {
            var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.hasPrefix("v") || s.hasPrefix("V") {
                s.removeFirst()
            }
            if let dash = s.firstIndex(of: "-") {
                s = String(s[..<dash])
            }
            return s.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parts(lhs)
        let b = parts(rhs)
        let n = max(a.count, b.count)
        for i in 0..<n {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv {
                return av < bv ? -1 : 1
            }
        }
        return 0
    }

    public static func parseGitHubReleaseJSON(_ data: Data) -> ParsedGitHubRelease? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String, !tag.isEmpty else {
            return nil
        }
        let version = (tag.hasPrefix("v") || tag.hasPrefix("V")) ? String(tag.dropFirst()) : tag
        let title = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = (obj["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let htmlURL = obj["html_url"] as? String
        let assets = (obj["assets"] as? [[String: Any]]) ?? []

        var zipName: String?
        var zipURL: String?
        var zipSize: Int64?
        var checksumURL: String?

        // Prefer arm64/universal zip matching macOS Apple Silicon, else any .zip asset.
        let zipAssets = assets.filter {
            let name = ($0["name"] as? String ?? "").lowercased()
            return name.hasSuffix(".zip")
        }
        let preferredZip = zipAssets.first(where: {
            let n = ($0["name"] as? String ?? "").lowercased()
            return n.contains("universal") || n.contains("arm64") || n.contains("macos")
        }) ?? zipAssets.first

        if let preferredZip {
            zipName = preferredZip["name"] as? String
            zipURL = preferredZip["browser_download_url"] as? String
            if let sz = preferredZip["size"] as? NSNumber {
                zipSize = sz.int64Value
            }
        }
        if let shaAsset = assets.first(where: {
            let n = ($0["name"] as? String ?? "").lowercased()
            return n.contains("sha256") || n.hasSuffix(".sha256")
        }) {
            checksumURL = shaAsset["browser_download_url"] as? String
        }

        return ParsedGitHubRelease(
            tagName: tag,
            version: version,
            title: (title?.isEmpty == false ? title! : tag),
            notes: notes,
            htmlURL: htmlURL,
            zipAssetName: zipName,
            zipAssetURL: zipURL,
            zipAssetSize: zipSize,
            checksumURL: checksumURL
        )
    }

    public static func parseSHA256Sums(_ text: String, filename: String) -> String? {
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count == 2 else { continue }
            let digest = String(parts[0]).lowercased()
            var name = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            if name == filename || (name as NSString).lastPathComponent == filename {
                if digest.count == 64 {
                    return digest
                }
            }
        }
        return nil
    }

    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        var hex = String()
        hex.reserveCapacity(64)
        for byte in digest {
            hex.append(Self.hexDigits[Int(byte >> 4)])
            hex.append(Self.hexDigits[Int(byte & 0x0f)])
        }
        return hex
    }

    private static let hexDigits: [Character] = Array("0123456789abcdef")

    public static func verifySHA256(data: Data, expectedHex: String) -> Bool {
        let normalized = expectedHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.count == 64,
              normalized.allSatisfy({ ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f") }) else {
            return false
        }
        let actual = sha256Hex(of: data)
        var diff: UInt8 = 0
        for (a, b) in zip(actual.utf8, normalized.utf8) {
            diff |= a ^ b
        }
        return diff == 0
    }

    public static func isSafeArchiveEntryPath(_ entryPath: String) -> Bool {
        let trimmed = entryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.hasPrefix("/") || trimmed.contains("\\") {
            return false
        }
        if trimmed.contains(":") {
            return false
        }
        let components = trimmed.split(separator: "/")
        if components.contains(where: { $0 == ".." }) {
            return false
        }
        return true
    }

    public static func verifyExtractedDirectoryContainment(
        rootDirectory: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        let fm = fileManager
        let rootResolved = URL(fileURLWithPath: rootDirectory.path).resolvingSymlinksInPath().standardizedFileURL
        let rootPrefix = rootResolved.path.hasSuffix("/") ? rootResolved.path : rootResolved.path + "/"

        guard let enumerator = fm.enumerator(
            at: rootResolved,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: [.skipsPackageDescendants]
        ) else {
            return false
        }

        for case let itemURL as URL in enumerator {
            let resolved = URL(fileURLWithPath: itemURL.path).resolvingSymlinksInPath().standardizedFileURL
            if resolved.path != rootResolved.path && !resolved.path.hasPrefix(rootPrefix) {
                return false
            }
            if let values = try? itemURL.resourceValues(forKeys: [.isSymbolicLinkKey]), values.isSymbolicLink == true {
                guard let dest = try? fm.destinationOfSymbolicLink(atPath: itemURL.path) else {
                    return false
                }
                let lexicalTarget = URL(fileURLWithPath: dest, relativeTo: itemURL.deletingLastPathComponent())
                    .standardizedFileURL
                if lexicalTarget.path != rootResolved.path && !lexicalTarget.path.hasPrefix(rootPrefix) {
                    return false
                }
                let resolvedTarget = URL(fileURLWithPath: dest, relativeTo: itemURL.deletingLastPathComponent())
                    .resolvingSymlinksInPath()
                    .standardizedFileURL
                if resolvedTarget.path != rootResolved.path && !resolvedTarget.path.hasPrefix(rootPrefix) {
                    return false
                }
            }
        }
        return true
    }

    public static func parseCodeSigning(dvOutput: String, drOutput: String) -> CodeSigningStatus {
        let lines = dvOutput.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let authorities = lines.compactMap { line -> String? in
            guard line.hasPrefix("Authority=") else { return nil }
            return String(line.dropFirst("Authority=".count))
        }
        let isAdhoc = lines.contains { $0 == "Signature=adhoc" } || authorities.isEmpty
        let drLine = drOutput
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.contains("designated =>") }
        let usesCDHashOnly = (drLine?.contains("cdhash") ?? false) && !(drLine?.contains("certificate") ?? false)
        let stable = !isAdhoc && !usesCDHashOnly
        let authorityLabel = authorities.first ?? (isAdhoc ? "Ad-hoc (resets TCC permissions on rebuild)" : "Unsigned")
        return CodeSigningStatus(
            isStableSigned: stable,
            authority: authorityLabel,
            designatedRequirement: drLine
        )
    }

    public static func verifyBundleIdentifier(at appBundle: URL, expectedBundleID: String) -> Bool {
        let plistURL = appBundle.appendingPathComponent("Contents/Info.plist")
        guard let plistData = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let bid = plist["CFBundleIdentifier"] as? String else {
            return false
        }
        return bid == expectedBundleID
    }

    public static func findAppBundle(in directory: URL, fileManager: FileManager = .default) -> URL? {
        let fm = fileManager
        let direct = directory.appendingPathComponent("Gemini Web Studio.app")
        if fm.fileExists(atPath: direct.path) { return direct }
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return nil }
        for item in items {
            if item.pathExtension == "app" { return item }
            let nested = item.appendingPathComponent("Gemini Web Studio.app")
            if fm.fileExists(atPath: nested.path) { return nested }
        }
        return nil
    }
}
