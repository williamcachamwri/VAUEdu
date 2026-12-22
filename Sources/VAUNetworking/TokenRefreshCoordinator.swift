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
            let reason = (error as? AuthError).map { "\($0)" } ?? error.localizedDescription
            await notifySessionExpired(reason)
            if let authError = error as? AuthError {
                throw authError
            }
            throw AuthError.refreshFailed(error.localizedDescription)
        }
    }

    private func persistRefreshedTokens(_ bundle: TokenBundle) throws {
        try sessionVault.saveTokens(bundle)
        if sessionVault.isBiometricTokenLocked(),
           let rotatedRefresh = bundle.refreshToken?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rotatedRefresh.isEmpty
        {
            try sessionVault.biometricVault.saveOfflineToken(rotatedRefresh)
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
        guard let initialToken = try await refreshCoordinator.currentAccessToken(),
              !initialToken.isEmpty
        else {
            throw AuthError.sessionExpired("No active access token")
        }

        let firstAttempt = request.withHeader("Authorization", value: "Bearer \(initialToken)")
        let firstResponse = try await client.executeRaw(firstAttempt)

        guard firstResponse.statusCode == 401 else {
            return firstResponse
        }

        let refreshed = try await refreshCoordinator.refreshIfNeeded(failedAccessToken: initialToken)
        let retryRequest = request.withHeader("Authorization", value: "Bearer \(refreshed.accessToken)")
        let retryResponse = try await client.executeRaw(retryRequest)

        if retryResponse.statusCode == 401 {
            throw AuthError.sessionExpired("Unauthorized after token refresh")
        }
        return retryResponse
    }

    public func execute(_ request: HTTPRequest) async throws -> HTTPResponse {
        let response = try await executeRaw(request)
        guard response.isSuccess else {
            let message = HTTPClient.extractServerMessage(from: response.body)
            throw HTTPError.httpStatus(code: response.statusCode, message: message, body: response.body)
        }
        return response
    }
}
