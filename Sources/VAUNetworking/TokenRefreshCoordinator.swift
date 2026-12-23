import Foundation
import os
import VAUCore
import VAUStorage

public actor TokenRefreshCoordinator {
    public typealias RefreshHandler = @Sendable (String) async throws -> TokenBundle
    public typealias SessionExpirationHandler = @Sendable (String) async -> Void

    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "TokenRefreshCoordinator"
    )

    private let sessionVault: SessionVault
    private let refreshHandler: RefreshHandler
    private let onSessionExpired: SessionExpirationHandler?
    private var inFlightTask: Task<TokenBundle, Error>?

    public init(
        sessionVault: SessionVault,
        oidcEndpoints: OIDCEndpoints,
        onSessionExpired: SessionExpirationHandler? = nil
    ) {
        self.sessionVault = sessionVault
        self.refreshHandler = { refreshToken in
            try await oidcEndpoints.refreshAccessToken(refreshToken: refreshToken)
        }
        self.onSessionExpired = onSessionExpired
    }

    public init(
        sessionVault: SessionVault,
        refreshHandler: @escaping RefreshHandler,
        onSessionExpired: SessionExpirationHandler? = nil
    ) {
        self.sessionVault = sessionVault
        self.refreshHandler = refreshHandler
        self.onSessionExpired = onSessionExpired
    }

    public func currentAccessToken() throws -> String? {
        try sessionVault.loadTokens()?.accessToken
    }

    /// Returns a fresh access token, proactively running a single-flight refresh if the stored token is expired.
    public func validAccessToken() async throws -> String {
        guard let stored = try sessionVault.loadTokens(),
              !stored.accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            await notifySessionExpired("No active access token")
            throw AuthError.sessionExpired("No active access token")
        }

        if stored.isExpired() {
            let refreshed = try await refreshIfNeeded(failedAccessToken: stored.accessToken)
            return refreshed.accessToken
        }
        return stored.accessToken
    }

    /// Deduplicates concurrent 401 refresh calls so N parallel expired requests share one refresh flight.
    public func refreshIfNeeded(failedAccessToken: String? = nil) async throws -> TokenBundle {
        if let existingTask = inFlightTask {
            return try await existingTask.value
        }

        if let stored = try sessionVault.loadTokens(),
           let failedAccessToken,
           stored.accessToken != failedAccessToken,
           !stored.isExpired()
        {
            return stored
        }

        guard
            let stored = try sessionVault.loadTokens(),
            let refreshToken = stored.refreshToken?.trimmingCharacters(in: .whitespacesAndNewlines),
            !refreshToken.isEmpty
        else {
            await notifySessionExpired("Missing refresh token")
            throw AuthError.noRefreshToken
        }

        let handler = refreshHandler
        let task = Task<TokenBundle, Error> {
            try await handler(refreshToken)
        }
        inFlightTask = task

        do {
            let refreshed = try await task.value
            inFlightTask = nil
            try persistRefreshedTokens(refreshed)
            Self.logger.notice("Completed single-flight OIDC token refresh")
            return refreshed
        } catch {
            inFlightTask = nil
            if let authError = error as? AuthError {
                if Self.isDefinitiveSessionExpiration(authError) {
                    await notifySessionExpired(authError.localizedDescription)
                }
                throw authError
            }
            let detail = error.localizedDescription
            throw AuthError.networkError(detail)
        }
    }

    private func persistRefreshedTokens(_ bundle: TokenBundle) throws {
        try sessionVault.saveTokens(bundle)
        if sessionVault.isBiometricTokenLocked(),
           let rotatedRefresh = bundle.refreshToken?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rotatedRefresh.isEmpty
        {
            // Keep the optional biometric vault sync best-effort so Face ID Keychain errors never nuke the session.
            do {
                try sessionVault.biometricVault.saveOfflineToken(rotatedRefresh)
            } catch {
                Self.logger.warning(
                    "Biometric refresh token sync skipped: \(error.localizedDescription, privacy: .public)"
                )
            }
        }
    }

    private static func isDefinitiveSessionExpiration(_ error: AuthError) -> Bool {
        switch error {
        case .noRefreshToken, .refreshFailed, .sessionExpired,
             .offlineAccessRequired, .invalidCredentials, .accountLocked, .accountDisabled:
            true
        default:
            false
        }
    }

    private func notifySessionExpired(_ reason: String) async {
        Self.logger.error("Session expired during token refresh: \(reason, privacy: .public)")
        if let onSessionExpired {
            await onSessionExpired(reason)
        }
    }
}

public struct AuthenticatedHTTPClient: Sendable {
    public let client: HTTPClient
    public let refreshCoordinator: TokenRefreshCoordinator

    public init(
        client: HTTPClient,
        refreshCoordinator: TokenRefreshCoordinator
    ) {
        self.client = client
        self.refreshCoordinator = refreshCoordinator
    }

    public func executeRaw(_ request: HTTPRequest) async throws -> HTTPResponse {
        try await executeRaw(request, refreshOnUnauthorized: true)
    }

    private func executeRaw(_ request: HTTPRequest, refreshOnUnauthorized: Bool) async throws -> HTTPResponse {
        let initialToken = try await refreshCoordinator.validAccessToken()

        let firstAttempt = request.withHeader("Authorization", value: "Bearer \(initialToken)")
        let firstResponse = try await client.executeRaw(firstAttempt)

        guard refreshOnUnauthorized, firstResponse.statusCode == 401 else {
            return firstResponse
        }

        let refreshed = try await refreshCoordinator.refreshIfNeeded(failedAccessToken: initialToken)
        let retryRequest = request.withHeader("Authorization", value: "Bearer \(refreshed.accessToken)")
        // If the server still returns 401 after Keycloak minted a fresh token, propagate the real HTTP 401
        // response instead of misclassifying a single endpoint's rejection as global session expiration.
        return try await client.executeRaw(retryRequest)
    }

    public func execute(_ request: HTTPRequest) async throws -> HTTPResponse {
        try await execute(request, refreshOnUnauthorized: true)
    }

    /// Expired tokens still refresh proactively. Endpoint-specific denials need no extra rotation.
    func execute(_ request: HTTPRequest, refreshOnUnauthorized: Bool) async throws -> HTTPResponse {
        let response = try await executeRaw(request, refreshOnUnauthorized: refreshOnUnauthorized)
        guard response.isSuccess else {
            let message = HTTPClient.extractServerMessage(from: response.body)
            throw HTTPError.httpStatus(code: response.statusCode, message: message, body: response.body)
        }
        return response
    }
}
