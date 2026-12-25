import Foundation
import CryptoKit

nonisolated struct HarborDeskNote: Codable, Hashable, Identifiable, Sendable {
    enum Call: String, Codable, Sendable {
        case departure, arrival

        var label: String { rawValue.capitalized }
    }

    let id: String
    let name: String
    let country: String
    let route: String
    let call: Call
    let opening: String
    let turnaround: String
    let hospitality: String
    let recovery: String

    func matchesDeskQuery(_ query: String) -> Bool {
        let terms = [name, country, route, call.rawValue]
        return query.isEmpty || terms.contains {
            $0.range(of: query, options: [.diacriticInsensitive, .caseInsensitive]) != nil
        }
    }
}

nonisolated struct HarborEdition: Codable, Sendable {
    let schemaVersion: Int
    let edition: String
    let ports: [HarborDeskNote]

    static let byteLimit = 256 * 1024

    static func decodeDeskNotes(_ data: Data) throws -> HarborEdition {
        guard data.count <= byteLimit,
              let document = try? JSONDecoder().decode(Self.self, from: data),
              document.schemaVersion == 1,
              document.edition.isDeskText(limit: 48),
              (1...100).contains(document.ports.count),
              Set(document.ports.map(\.id)).count == document.ports.count
        else { throw HarborServiceIssue.incompatible }

        let allowedIDs = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        for port in document.ports {
            guard port.id.isDeskText(limit: 80),
                  port.id.unicodeScalars.allSatisfy(allowedIDs.contains),
                  [port.name, port.country, port.route].allSatisfy({ $0.isDeskText(limit: 80) }),
                  [port.opening, port.turnaround, port.hospitality, port.recovery]
                    .allSatisfy({ $0.isDeskText(limit: 700) })
            else { throw HarborServiceIssue.incompatible }
        }
        return document
    }
}

private extension String {
    nonisolated func isDeskText(limit: Int) -> Bool {
        (1...limit).contains(count)
            && !trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && rangeOfCharacter(from: .controlCharacters) == nil
    }
}

nonisolated enum HarborServiceIssue: LocalizedError {
    case invalidSite, noFeed, incompatible, connection, rejected, serverUnavailable

    var errorDescription: String? {
        switch self {
        case .rejected: return "The service could not validate these watch parameters."
        case .serverUnavailable: return "The calculation service is unavailable. The onboard estimate is still available."
        case .invalidSite: return "Enter the HTTPS site address. Remove any path, query, or sign-in details."
        case .noFeed: return "The port directory was unavailable at this site. Check the address and deployment."
        case .incompatible: return "This feed does not match the Wake Ledger directory format."
        case .connection: return "The site could not be reached. Check the connection and try again."
        }
    }
}

nonisolated struct HarborServiceOrigin: Sendable {
    let base: URL
    var feed: URL { base.appending(path: "api/v1/ports.json") }

    init(address: String) throws {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = text.contains("://") ? text : "https://" + text
        guard var parts = URLComponents(string: candidate),
              Self.supports(parts),
              let host = parts.host, !host.isEmpty, host.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/",
              parts.port.map({ (1...65535).contains($0) }) ?? true
        else { throw HarborServiceIssue.invalidSite }
        parts.scheme = parts.scheme?.lowercased()
        parts.path = ""
        guard let base = parts.url else { throw HarborServiceIssue.invalidSite }
        self.base = base
    }

    private static func supports(_ parts: URLComponents) -> Bool {
        #if DEBUG && targetEnvironment(simulator)
        if parts.scheme?.lowercased() == "http", let host = parts.host?.lowercased(),
           ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host) { return true }
        #endif
        return parts.scheme?.lowercased() == "https"
    }

}

private final class HarborDirectRequest: NSObject, URLSessionTaskDelegate {
    nonisolated func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

actor HarborFeedReader {
    private let session: URLSession

    init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: configuration)
    }

    deinit { session.invalidateAndCancel() }

    enum EditionReply: Sendable {
        case unchanged
        case updated(HarborEdition, Data, String?)
    }

    /// The caller may reuse a 304 only with the verified bytes from the same origin.
    func retrieveDeskNotes(from origin: HarborServiceOrigin, etag: String?) async throws -> EditionReply {
        var request = URLRequest(url: origin.feed)
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let (http, bytes) = try await perform(request, limit: HarborEdition.byteLimit)
        if http.statusCode == 304, etag != nil { return .unchanged }
        guard http.statusCode == 200 else { throw HarborServiceIssue.noFeed }
        if let digest = http.value(forHTTPHeaderField: "Content-Digest") {
            guard digest == "sha-256=:" + HarborIntegrity.digest(bytes) + ":" else { throw HarborServiceIssue.incompatible }
        }
        let edition = try HarborEdition.decodeDeskNotes(bytes)
        let tag = http.value(forHTTPHeaderField: "ETag").flatMap { $0.count <= 256 ? $0 : nil }
        return .updated(edition, bytes, tag)
    }

    func checkAvailability(at origin: HarborServiceOrigin) async throws {
        nonisolated struct Health: Decodable, Sendable { let schemaVersion: Int; let service: String; let status: String }
        let value: Health = try await requestDTO(origin, path: "health", input: nil)
        guard value.schemaVersion == 1, value.service == "wake-ledger", value.status == "ready" else {
            throw HarborServiceIssue.incompatible
        }
    }

    func verifyCoverage(_ plan: HarborWatchInput, at origin: HarborServiceOrigin) async throws -> Double {
        nonisolated struct Verdict: Decodable, Sendable { let schemaVersion: Int; let valid: Bool }
        nonisolated struct Quote: Decodable, Sendable { let schemaVersion: Int; let coverage: Double }
        let encoded = try JSONEncoder().encode(plan)
        let verdict: Verdict = try await requestDTO(origin, path: "validate", input: encoded)
        guard verdict.schemaVersion == 1, verdict.valid else { throw HarborServiceIssue.rejected }
        let quote: Quote = try await requestDTO(origin, path: "coverage", input: encoded)
        guard quote.schemaVersion == 1, quote.coverage.isFinite, (0...1).contains(quote.coverage) else {
            throw HarborServiceIssue.incompatible
        }
        return quote.coverage
    }

    private func requestDTO<T: Decodable & Sendable>(_ origin: HarborServiceOrigin, path: String, input: Data?) async throws -> T {
        var request = URLRequest(url: origin.base.appending(path: "api/v1/" + path))
        if let input {
            request.httpMethod = "POST"
            request.httpBody = input
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (http, data) = try await perform(request, limit: 8192)
        guard http.statusCode != 422 else { throw HarborServiceIssue.rejected }
        guard http.statusCode == 200 else { throw HarborServiceIssue.serverUnavailable }
        guard let decoded = try? JSONDecoder().decode(T.self, from: data) else { throw HarborServiceIssue.incompatible }
        return decoded
    }

    private func perform(_ original: URLRequest, limit: Int) async throws -> (HTTPURLResponse, Data) {
        var request = original
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let attempts = request.httpMethod == "GET" ? 2 : 1
        for attempt in 1...attempts {
            try Task.checkCancellation()
            do {
                let (bytes, response) = try await session.bytes(for: request, delegate: HarborDirectRequest())
                defer { bytes.task.cancel() }
                guard let http = response as? HTTPURLResponse else { throw HarborServiceIssue.incompatible }
                if attempt < attempts, [502, 503, 504].contains(http.statusCode) {
                    try await Task.sleep(for: .milliseconds(200))
                    continue
                }
                guard response.expectedContentLength <= limit else { throw HarborServiceIssue.incompatible }
                var data = Data()
                for try await byte in bytes {
                    guard data.count < limit else { throw HarborServiceIssue.incompatible }
                    data.append(byte)
                }
                try Task.checkCancellation()
                return (http, data)
            } catch let error as URLError where attempt < attempts &&
                        [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains(error.code) {
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        throw HarborServiceIssue.connection
    }
}

nonisolated enum HarborIntegrity {
    static func digest(_ data: Data) -> String {
        Data(SHA256.hash(data: data)).base64EncodedString()
    }
}
