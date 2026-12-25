import Foundation
import XCTest
@testable import cruiseshipmanager

private nonisolated final class HarborTransportFixture: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var calls: [String: Int] = [:]
    static func count(_ host: String) -> Int { lock.withLock { calls[host] ?? 0 } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, let host = url.host else { return }
        let count = Self.lock.withLock {
            Self.calls[host, default: 0] += 1
            return Self.calls[host]!
        }
        if host.hasPrefix("timeout") || (host.hasPrefix("retry") && count == 1) {
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        }
        let sample = """
        {"schemaVersion":1,"edition":"1","ports":[{"id":"bergen","name":"Bergen","country":"Norway","route":"Nordic","call":"departure","opening":"Welcome aboard.","turnaround":"Open the lounge.","hospitality":"Serve lunch.","recovery":"Brief returning guests."}]}
        """
        let data = Data(sample.utf8)
        let digest = host.hasPrefix("corrupt") ? "wrong" : HarborIntegrity.digest(data)
        let cached = request.value(forHTTPHeaderField: "If-None-Match") == "\"v1\""
        let response = HTTPURLResponse(url: url, statusCode: cached ? 304 : 200, httpVersion: nil,
                                       headerFields: ["ETag": "\"v1\"", "Content-Digest": "sha-256=:" + digest + ":"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !cached { client?.urlProtocol(self, didLoad: data) }
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class HarborServiceTests: XCTestCase {
    private func reader() -> HarborFeedReader {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [HarborTransportFixture.self]
        return HarborFeedReader(configuration: config)
    }

    @MainActor
    func testSharedServerCasesMatchDomainWithoutRounding() throws {
        struct Examples: Decodable {
            struct Entry: Decodable { let plan: HarborWatchInput; let expected: Double }
            let tolerance: Double
            let cases: [Entry]
        }
        let bundle = Bundle(for: Self.self)
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Backend/fixtures/coverage.json")
        let fixture = bundle.url(forResource: "HarborCoverageCases", withExtension: "json")
            ?? bundle.url(forResource: "coverage", withExtension: "json") ?? source
        let examples = try JSONDecoder().decode(Examples.self, from: Data(contentsOf: fixture))
        XCTAssertEqual(examples.cases.count, 5)
        for test in examples.cases {
            XCTAssertEqual(try XCTUnwrap(test.plan.baseline), test.expected, accuracy: examples.tolerance)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(test.plan)) as? [String: Any])
            XCTAssertEqual(Set(json.keys), ["schemaVersion", "station", "crew", "allowance", "reserve", "plannedTotal"])
        }
    }

    @MainActor
    func testRevalidationAndCorruptReplacementPreserveVerifiedEdition() async throws {
        let suite = "wake.tests.network." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = reader()
        let shelf = HarborShelfModel(storage: defaults, reader: service)
        try await shelf.installHostEdition("https://verified.localhost")
        let timestamp = shelf.downloaded
        try await shelf.installHostEdition("https://verified.localhost")
        XCTAssertEqual(shelf.downloaded, timestamp)
        XCTAssertTrue(shelf.networkNote?.contains("up to date") == true)
        do {
            try await shelf.installHostEdition("https://corrupt.localhost")
            XCTFail("The mismatched digest was accepted.")
        } catch { XCTAssertEqual(shelf.savedSite, "https://verified.localhost") }
        let restored = HarborShelfModel(storage: defaults, reader: service)
        XCTAssertEqual(restored.guide?.ports.first?.name, "Bergen")
        restored.restoreOnboardEdition()
        XCTAssertTrue(HarborShelfModel(storage: defaults, reader: service).savedSite.isEmpty)
    }

    @MainActor
    func testOnlySafeRequestsRetryWithinBound() async throws {
        let service = reader()
        let token = UUID().uuidString.lowercased()
        let retry = "retry-" + token + ".localhost"
        let success = try await service.retrieveDeskNotes(from: HarborServiceOrigin(address: retry), etag: nil)
        if case .unchanged = success { XCTFail("Missing initial edition.") }
        XCTAssertEqual(HarborTransportFixture.count(retry), 2)
        let timeout = "timeout-" + token + ".localhost"
        do {
            try await service.checkAvailability(at: HarborServiceOrigin(address: timeout))
            XCTFail("Expected timeout")
        } catch { XCTAssertEqual(HarborTransportFixture.count(timeout), 2) }
        let plan = HarborWatchInput(voyage: .embark(name: "Private data", route: .aegean, days: 7), station: .cabins)
        do {
            _ = try await service.verifyCoverage(plan, at: HarborServiceOrigin(address: timeout))
            XCTFail("Expected timeout")
        } catch { XCTAssertEqual(HarborTransportFixture.count(timeout), 3) }
    }

    @MainActor
    func testDisconnectedRepositoryRejectsAnOlderSuccessfulResponse() async throws {
        let suite = "wake.tests.network." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let shelf = HarborShelfModel(storage: defaults, reader: reader())
        let host = "retry-" + UUID().uuidString.lowercased() + ".localhost"
        let request = Task { try await shelf.installHostEdition(host) }
        for _ in 0..<120 {
            if HarborTransportFixture.count(host) > 0 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(HarborTransportFixture.count(host), 1)
        shelf.restoreOnboardEdition()
        do {
            try await request.value
            XCTFail("An older request reconnected a disconnected repository.")
        } catch is CancellationError {}
        XCTAssertTrue(shelf.savedSite.isEmpty)
        XCTAssertNil(shelf.downloaded)
    }

    @MainActor
    func testDamagedRecordRestoresPreviousVerifiedCopy() async throws {
        let suite = "wake.tests.network." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let shelf = HarborShelfModel(storage: defaults, reader: reader())
        try await shelf.installHostEdition("first.localhost")
        try await shelf.installHostEdition("second.localhost")
        defaults.set(Data([0, 1]), forKey: "wake.port-directory.edition.v1")
        let repaired = HarborShelfModel(storage: defaults, reader: reader())
        XCTAssertEqual(repaired.savedSite, "https://first.localhost")
        XCTAssertEqual(repaired.guide?.ports.first?.name, "Bergen")
        XCTAssertNotNil(repaired.networkNote)
    }

    @MainActor
    func testConnectivityTransitionsOnlyRevalidateAnOptedInHost() async throws {
        let suite = "wake.tests.network." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let shelf = HarborShelfModel(storage: defaults, reader: reader())
        let host = "reach-" + UUID().uuidString.lowercased() + ".localhost"
        try await shelf.installHostEdition(host)
        let edges = AsyncStream<Bool> { continuation in
            for state in [true, true, false, true, true] { continuation.yield(state) }
            continuation.finish()
        }
        await shelf.syncWhenReachable(edges)
        XCTAssertEqual(HarborTransportFixture.count(host), 3)
        shelf.restoreOnboardEdition()
        await shelf.syncWhenReachable(AsyncStream { $0.yield(true); $0.finish() })
        XCTAssertEqual(HarborTransportFixture.count(host), 3)
    }

    func testOriginRejectsCredentialsPathsAndInsecureRemoteOrigins() {
        for address in ["http://somewhere.invalid", "https://a:b@host.test", "https://host.test/api?q=probe"] {
            XCTAssertThrowsError(try HarborServiceOrigin(address: address))
        }
        #if DEBUG && targetEnvironment(simulator)
        XCTAssertNoThrow(try HarborServiceOrigin(address: "http://127.0.0.1:8894"))
        #endif
    }
}
