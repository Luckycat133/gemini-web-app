import Darwin
import Foundation
import Testing

struct SecretHygieneTests {
    @Test
    func sourcesContainNoPrivateHomePathsOrRawSecrets() throws {
        let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let enumerator = try #require(FileManager.default.enumerator(at: repoRoot.appendingPathComponent("Sources"), includingPropertiesForKeys: nil))
        let checks: [(String, NSRegularExpression)] = try [
            ("private home path", "/" + "Users/[A-Za-z0-9._-]+/"),
            ("Google API key", "AIza" + "[0-9A-Za-z_\\-]{35}"),
            ("OpenAI-style key", "sk-" + "(?:proj-|live-|test-)?[A-Za-z0-9]{20,}"),
            ("PEM private key", "-----BEGIN " + "(?:RSA |EC |OPENSSH )?PRIVATE KEY-----"),
            ("raw __Secure-1PSID cookie value", "__Secure-1PSID(?:TS|CC)?=" + "[A-Za-z0-9._\\-]{16,}"),
        ].map { ($0.0, try NSRegularExpression(pattern: $0.1)) }

        var violations: [String] = []
        var scannedCount = 0
        while let item = enumerator.nextObject() as? URL {
            guard item.pathExtension == "swift" else { continue }
            var st = stat()
            guard lstat(item.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { continue }
            let fd = open(item.path, O_RDONLY | O_NOFOLLOW)
            guard fd >= 0 else { continue }
            defer { close(fd) }
            let readSize = min(Int(st.st_size), 512 * 1024)
            guard readSize > 0 else { continue }
            var buf = [UInt8](repeating: 0, count: readSize)
            let n = read(fd, &buf, readSize)
            guard n > 0 else { continue }
            scannedCount += 1

            let content = String(decoding: buf.prefix(n), as: UTF8.self)
            let relPath = item.path.replacingOccurrences(of: repoRoot.path + "/", with: "")
            let fullRange = NSRange(content.startIndex..., in: content)
            for (label, regex) in checks {
                for m in regex.matches(in: content, range: fullRange) {
                    guard let r = Range(m.range, in: content) else { continue }
                    let snippet = String(content[r])
                    if label == "private home path" && ["/Users/you/", "/Users/username/", "/Users/user/"].contains(where: snippet.contains) { continue }
                    violations.append("\(relPath): \(label) (\(snippet))")
                }
            }
        }
        #expect(scannedCount >= 50)
        #expect(violations.isEmpty, "Secret/privacy hygiene violations: \(violations)")
    }
}
