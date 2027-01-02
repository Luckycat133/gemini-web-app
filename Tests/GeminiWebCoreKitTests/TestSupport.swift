import Foundation
@testable import GeminiWebCoreKit

final class InMemoryUserDefaults: UserDefaults, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Any] = [:]

    override init?(suiteName suitename: String?) { super.init(suiteName: nil) }
    convenience init() { self.init(suiteName: nil)! }

    override func object(forKey defaultName: String) -> Any? { lock.withLock { storage[defaultName] } }
    override func string(forKey defaultName: String) -> String? { object(forKey: defaultName) as? String }
    override func bool(forKey defaultName: String) -> Bool {
        (object(forKey: defaultName) as? Bool) ?? (object(forKey: defaultName) as? NSNumber)?.boolValue ?? false
    }
    override func set(_ value: Any?, forKey defaultName: String) {
        lock.withLock {
            if let value { storage[defaultName] = value } else { storage.removeValue(forKey: defaultName) }
            return ()
        }
    }
    override func set(_ value: Bool, forKey defaultName: String) { set(value as Any, forKey: defaultName) }
    override func removeObject(forKey defaultName: String) { lock.withLock { _ = storage.removeValue(forKey: defaultName) } }
    override func removePersistentDomain(forName domainName: String) { lock.withLock { storage.removeAll() } }
}

final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ initial: Value) { self.value = initial }
    func withLock<R>(_ body: (inout Value) -> R) -> R { lock.withLock { body(&value) } }
    var current: Value { lock.withLock { value } }
}

final class TestHTTPProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    private static let handlers = LockedBox<[String: Handler]>([:])

    static func register(host: String, handler: @escaping Handler) { handlers.withLock { $0[host] = handler } }
    static func unregister(host: String) { handlers.withLock { _ = $0.removeValue(forKey: host) } }

    static func makeSession(host: String, handler: @escaping Handler) -> URLSession {
        register(host: host, handler: handler)
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [TestHTTPProtocol.self]
        return URLSession(configuration: cfg)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let host = request.url?.host ?? ""
        guard let handler = Self.handlers.withLock({ $0[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        do {
            let (resp, data) = try handler(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}

enum TestHelpers {
    static func makeTempDir(_ prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @discardableResult
    static func makeExecutable(at url: URL, body: String = "#!/bin/sh\nexit 0\n") throws -> URL {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(body.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    static func httpResponse(_ req: URLRequest, code: Int = 200, body: String = "{}") -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: req.url!, statusCode: code, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
    }

    static func readRequestBody(_ request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buf, maxLength: buf.count)
            if n <= 0 { break }
            data.append(buf, count: n)
        }
        return data
    }

    static func writePlist(_ dict: [String: Any], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0).write(to: url)
    }

    static func readPlist(at url: URL) throws -> [String: Any] {
        (try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]) ?? [:]
    }

    static func waitForSemaphore(_ sem: DispatchSemaphore, timeoutSeconds: TimeInterval = 5) async -> Bool {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: sem.wait(timeout: .now() + timeoutSeconds) == .success)
            }
        }
    }

    static func healthJSON(
        status: String = "ok", version: String = "0.1.43", authStatus: String = "ready",
        tier: String? = nil, active: Int = 0, queued: Int = 0, maxConc: Int = 2,
        stickyHits: Int = 0, degradedReasons: [String]? = nil, extraFields: String = ""
    ) -> String {
        let tierPart = tier.map { ",\"account_tier\":\"\($0)\"" } ?? ""
        let reasonsPart = degradedReasons.map { ",\"degraded_reasons\":[\($0.map { "\"\($0)\"" }.joined(separator: ","))]" } ?? ""
        let extra = extraFields.isEmpty ? "" : ",\(extraFields)"
        return """
        {"status":"\(status)","service":"gemini-web-api","version":"\(version)","client_initialized":true,"auth_status":"\(authStatus)","auth_reason":null,"web_task_approvals_enabled":true,"task_approval_watcher_running":true,"task_prefer_conversation_allow":true,"mac_app_approver_version":"0.1.17","mac_app_approvals_enabled":false,"mac_app_ax_backend":"native","chat_only":false,"automatic_transport_fallback":false,"temporary_chat":true,"process_session_models":["auto","helium","neon","carbon"],"process_session_max_prompt_bytes":48000,"process_session_cooldowns":{},"auth_required":false,"prompt_cache_ttl_seconds":3600,"sticky_sessions":1,"sticky_chats":1,"sticky_hits":\(stickyHits),"sticky_misses":2,"concurrency":{"max":\(maxConc),"active":\(active),"queued":\(queued),"max_queue":null,"rejected":0}\(tierPart)\(reasonsPart)\(extra)}
        """
    }

    static let emptyQueueJSON = #"{"concurrency":{"max":2,"active":0,"queued":0,"max_queue":null,"rejected":0},"running":[],"queued":[]}"#
    static let defaultConfigJSON = #"{"max_concurrency":2,"max_queue":null,"queue_timeout_seconds":0,"temporary_chat":false,"prompt_cache_ttl_seconds":3600,"process_session_models":[],"process_session_max_prompt_bytes":48000,"chat_only":false,"web_task_approvals_enabled":true,"mac_app_approvals_enabled":false}"#
    static let emptyStatsJSON = #"{"started_at":1700000000,"uptime_seconds":10,"version":"0.1.43","concurrency":{"max":2,"active":0,"queued":0,"max_queue":null,"rejected":0},"sticky":{"sessions":0,"chats":0,"hits":0,"misses":0,"ttl_seconds":3600},"totals":{"requests_total":0,"requests_ok":0,"requests_failed":0,"sticky_hits":0,"sticky_misses":0,"tool_calls_total":0,"input_tokens_est":0,"output_tokens_est":0,"cached_tokens_est":0,"total_elapsed_ms":0,"avg_latency_ms":0},"by_model":{},"process_session_cooldowns":{}}"#
    static let emptyRequestsJSON = #"{"count":0,"requests":[]}"#
}
