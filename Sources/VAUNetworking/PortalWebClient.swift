import Foundation
import VAUCore

/// Shared transport for VAU's web BFF. The existing platform bridge owns PKCE,
/// account changes, session storage and refresh coordination.
public struct PortalWebClient: Sendable {
    let environment: AppEnvironment
    let client: HTTPClient
    let provider: @Sendable (Bool) async throws -> String?

    public init(environment: AppEnvironment, client: HTTPClient = HTTPClient(), platformBridge: any PlatformBridge) {
        self.init(environment: environment, client: client) { force in
            try await platformBridge.acquirePortalCookieHeader(for: .portalWeb, forceRefresh: force)
        }
    }

    init(environment: AppEnvironment, client: HTTPClient,
         provider: @escaping @Sendable (Bool) async throws -> String?) {
        self.environment = environment
        self.client = client
        self.provider = provider
    }

    struct BearerChallenge: Error {}

    func execute(_ request: HTTPRequest, retryUnauthorized: Bool,
                 recognizeBearerChallenge: Bool = false) async throws -> HTTPResponse {
        let portal = environment.portalBaseURL
        guard request.url.scheme == "https", request.url.host == portal.host,
              request.url.port == portal.port, request.url.user == nil, request.url.password == nil,
              request.url.path.hasPrefix("/bff/"),
              request.headers.keys.allSatisfy({ !["cookie", "authorization"].contains($0.lowercased()) })
        else { throw HTTPError.invalidURL("VAU portal") }

        var scoped = request
        scoped.followRedirects = false
        scoped.handleCookies = false
        if scoped.headers["Accept"] == nil { scoped.headers["Accept"] = "application/json" }

        func send(refresh: Bool) async throws -> HTTPResponse {
            try Task.checkCancellation()
            guard let session = try await provider(refresh), !session.isEmpty else {
                throw AuthError.sessionExpired("Phiên cổng sinh viên VAU đã hết hạn.")
            }
            try Task.checkCancellation()
            let response = try await client.executeRaw(scoped.withHeader("Cookie", value: session))
            // An unambiguous challenge on the first read can select a supported
            // app transport. Do not treat a plain denial as a scheme change.
            if recognizeBearerChallenge, !refresh, request.method == .get, response.statusCode == 401,
               let challenge = response.headerValue("WWW-Authenticate")?.lowercased(),
               challenge.split(whereSeparator: { $0.isWhitespace }).first == "bearer",
               !challenge.contains("error"), !challenge.contains("scope") {
                throw BearerChallenge()
            }
            return try client.validate(response, for: scoped)
        }
        do {
            return try await send(refresh: false)
        } catch HTTPError.httpStatus(401, _, _) where retryUnauthorized {
            return try await send(refresh: true)
        }
    }
}
