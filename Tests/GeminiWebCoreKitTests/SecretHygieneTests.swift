import Darwin
import Foundation
import Testing

/// Scans `Sources/` with `lstat` (`O_NOFOLLOW` symlink guard) and bounded reads for leaked private paths or secrets.
struct SecretHygieneTests {
    private static let maxScanBytes = 512 * 1024

    @Test
    func sourcesContainNoPrivateHomePathsOrRawSecrets() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourcesDir = repoRoot.appendingPathComponent("Sources")

        let fm = FileManager.default
        let enumerator = try #require(fm.enumerator(at: sourcesDir, includingPropertiesForKeys: nil))

        // Build pattern strings dynamically so this test file itself does not look like a secret literal.
        let privateHomeRegex = try NSRegularExpression(pattern: "/" + "Users/[A-Za-z0-9._-]+/")
        let googleAPIKeyRegex = try NSRegularExpression(pattern: "AIza" + "[0-9A-Za-z_\\-]{35}")
        let openAIKeyRegex = try NSRegularExpression(pattern: "sk-" + "(?:proj-|live-|test-)?[A-Za-z0-9]{20,}")
        let privateKeyHeaderRegex = try NSRegularExpression(pattern: "-----BEGIN " + "(?:RSA |EC |OPENSSH )?PRIVATE KEY-----")
        let psidValueRegex = try NSRegularExpression(pattern: "__Secure-1PSID(?:TS|CC)?=" + "[A-Za-z0-9._\\-]{16,}")

        var violations: [String] = []
        var scannedCount = 0

        while let item = enumerator.nextObject() as? URL {
            guard item.pathExtension == "swift" else { continue }
            var st = stat()
            guard lstat(item.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { continue }

            let fd = open(item.path, O_RDONLY | O_NOFOLLOW)
            guard fd >= 0 else { continue }
            defer { close(fd) }

            let readSize = min(Int(st.st_size), Self.maxScanBytes)
            guard readSize > 0 else { continue }
            var buffer = [UInt8](repeating: 0, count: readSize)
            let bytesRead = read(fd, &buffer, readSize)
            guard bytesRead > 0 else { continue }
            scannedCount += 1

            let content = String(decoding: buffer.prefix(bytesRead), as: UTF8.self)
            let relPath = item.path.replacingOccurrences(of: repoRoot.path + "/", with: "")
            let fullRange = NSRange(content.startIndex..., in: content)

            let checks: [(String, NSRegularExpression)] = [
                ("private home path", privateHomeRegex),
                ("Google API key", googleAPIKeyRegex),
                ("OpenAI-style key", openAIKeyRegex),
                ("PEM private key", privateKeyHeaderRegex),
                ("raw __Secure-1PSID cookie value", psidValueRegex),
            ]
            for (label, regex) in checks {
                for match in regex.matches(in: content, range: fullRange) {
                    guard let range = Range(match.range, in: content) else { continue }
                    let snippet = String(content[range])
                    // Allow explicit generic example placeholders like "/Users/you/" or "/Users/alice/".
                    if label == "private home path"
                        && (snippet.contains("/Users/you/") || snippet.contains("/Users/username/") || snippet.contains("/Users/user/")) {
                        continue
                    }
                    violations.append("\(relPath): \(label) (\(snippet))")
                }
            }
        }

        #expect(scannedCount >= 50)
        #expect(violations.isEmpty, "Secret/privacy hygiene violations: \(violations)")
    }
}
