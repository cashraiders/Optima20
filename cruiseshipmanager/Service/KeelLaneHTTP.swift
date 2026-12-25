import Dispatch
import Foundation

private enum KeelLaneHTTPError: Error {
    case rateLimited
    case badResponse
}

nonisolated struct KeelLaneHTTP: Sendable {
    struct Response: Sendable {
        let body: Data
        let url: URL
    }

    func keelFetchBody(_ url: URL, timeout: TimeInterval = 16) async throws -> Data {
        try await keelFetchResponse(url, timeout: timeout, headersOnly: false).body
    }

    func keelProbeFinalURL(_ url: URL, timeout: TimeInterval = 16) async throws -> URL {
        try await keelFetchResponse(url, timeout: timeout, headersOnly: true).url
    }

    @concurrent
    func keelFetchResponse(_ url: URL, timeout: TimeInterval = 16, headersOnly: Bool = false) async throws -> Response {
        let deadline = DispatchTime.now() + timeout
        var current = url
        var visited = Set<URL>()

        for _ in 0..<8 {
            try Task.checkCancellation()
            guard visited.insert(current).inserted else { throw URLError(.httpTooManyRedirects) }
            guard let endpoint = Endpoint(current) else { throw URLError(.unsupportedURL) }
            let response = try await KeelNetworkHTTPConnection.keelExecuteWireRequest(
                host: endpoint.host,
                port: endpoint.port,
                useTLS: endpoint.useTLS,
                request: endpoint.request,
                deadline: deadline,
                headersOnly: headersOnly
            )
            try Task.checkCancellation()

            switch response.statusCode {
            case 301, 302, 303, 307, 308:
                guard let location = response.headers[KeelLexicon.loc], !location.isEmpty,
                      let next = URL(string: location, relativeTo: current)?.absoluteURL else {
                    throw KeelLaneHTTPError.badResponse
                }
                current = next
            case 200..<300:
                if headersOnly || response.statusCode == 204 || response.statusCode == 205 {
                    return Response(body: Data(), url: current)
                }
                let body = try KeelHTTPContentDecoder.keelDecodeContent(response.body, encoding: response.headers[KeelLexicon.cenc])
                return Response(body: body, url: current)
            case 429:
                throw KeelLaneHTTPError.rateLimited
            default:
                throw KeelLaneHTTPError.badResponse
            }
        }
        throw URLError(.httpTooManyRedirects)
    }

    static func keelIsHTTPURL(_ url: URL) -> Bool { Endpoint(url) != nil }

    private struct Endpoint {
        let host: String
        let port: UInt16
        let useTLS: Bool
        let request: Data

        init?(_ url: URL) {
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
                  let scheme = components.scheme?.lowercased(),
                  scheme == KeelLexicon.schemeHTTP || scheme == KeelLexicon.schemeHTTPS,
                  let encodedHost = components.encodedHost, !encodedHost.isEmpty,
                  components.user == nil, components.password == nil,
                  components.rangeOfPort == nil || components.port != nil else { return nil }
            host = encodedHost.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            useTLS = scheme == KeelLexicon.schemeHTTPS
            guard let port = UInt16(exactly: components.port ?? (useTLS ? 443 : 80)), port != 0 else { return nil }
            self.port = port

            var authority = host.contains(":") ? "[\(host)]" : host
            if let explicitPort = components.port { authority += ":\(explicitPort)" }
            var target = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
            if let query = components.percentEncodedQuery { target += "?\(query)" }

            request = Data([
                "\(KeelLexicon.httpGet) \(target) \(KeelLexicon.http11)",
                "\(KeelLexicon.hdrHost): \(authority)",
                "\(KeelLexicon.hdrUA): \(KeelLexicon.uaValue)",
                "\(KeelLexicon.hdrAccept): \(KeelLexicon.acceptAll)",
                "\(KeelLexicon.hdrAE): \(KeelLexicon.aeValue)",
                "\(KeelLexicon.hdrConn): \(KeelLexicon.connClose)",
                "", ""
            ].joined(separator: "\r\n").utf8)
        }
    }
}
