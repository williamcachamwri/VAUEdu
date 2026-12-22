import Foundation
import Observation
import os
import VAUCore
import VAUCrypto
import VAUNetworking
import VAUStorage

@Observable
public final class AppSessionStore {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "AppSessionStore"
    )

    public let environment: AppEnvironment
    public let platformBridge: any PlatformBridge
    public let sessionVault: SessionVault
    public let preferencesStore: UserPreferencesStore
    public let cacheStore: LocalCacheStore

    public private(set) var sessionState: SessionState = .launching
    public private(set) var sessionGeneration: Int = 0
    public private(set) var preferences: UserPreferencesSnapshot = UserPreferencesSnapshot()
    public private(set) var activeRepository: any StudentDataRepository
    public private(set) var unreadNoticeCount: Int = 0
    public private(set) var securityReport: DeviceSecurityReport?
    public private(set) var isSecurityNoticePresented: Bool = false
    public private(set) var isProfileConfirmationPresented: Bool = false
    public private(set) var profileConfirmationURL: URL?
    public private(set) var isSigningOut = false
    public private(set) var isAuthenticating: Bool = false
    public private(set) var authErrorMessage: String?
    public private(set) var biometricAvailable: Bool = false
    public private(set) var biometricEnabled: Bool = false
    public private(set) var rememberMe: Bool = false
    public private(set) var rememberedUsername: String?

    private let httpClient: HTTPClient
    private let oidcEndpoints: OIDCEndpoints
    private let demoRepositoryFactory: @Sendable () -> any StudentDataRepository
    private let liveRepositoryFactory: @Sendable (
        AuthenticatedHTTPClient,
        HTTPClient,
        LocalCacheStore
    ) -> any StudentDataRepository
    private var refreshCoordinator: TokenRefreshCoordinator?

    public var theme: AppThemePreference {
        preferences.themePreference
    }

    public var language: AppLanguage {
        preferences.language
    }

    public var isDemoMode: Bool {
        sessionState.context?.mode.isDemo ?? false
    }

    public var currentIdentity: StudentIdentity? {
        sessionState.context?.identity
    }

    public var canUseBiometricSignIn: Bool {
        biometricAvailable && biometricEnabled && sessionVault.isBiometricTokenLocked()
    }

    public init(
        environment: AppEnvironment = .production,
        platformBridge: any PlatformBridge,
        sessionVault: SessionVault = SessionVault(),
        preferencesStore: UserPreferencesStore = UserPreferencesStore(),
        cacheStore: LocalCacheStore = LocalCacheStore(),
        httpClient: HTTPClient = HTTPClient(),
        demoRepositoryFactory: @escaping @Sendable () -> any StudentDataRepository = {
            DemoStudentRepository()
        },
        liveRepositoryFactory: (@Sendable (
            AuthenticatedHTTPClient,
            HTTPClient,
            LocalCacheStore
        ) -> any StudentDataRepository)? = nil
    ) {
        self.environment = environment
        self.platformBridge = platformBridge
        self.sessionVault = sessionVault
        self.preferencesStore = preferencesStore
        self.cacheStore = cacheStore
        self.httpClient = httpClient
        self.oidcEndpoints = OIDCEndpoints(environment: environment, client: httpClient)
        self.demoRepositoryFactory = demoRepositoryFactory
        self.liveRepositoryFactory = liveRepositoryFactory ?? { authClient, publicClient, cache in
            LiveStudentRepository(
                environment: environment,
                authenticatedClient: authClient,
                publicClient: publicClient,
                cacheStore: cache,
                libraryCookieProvider: { forceRefresh in
                    try await platformBridge.acquireLibraryWebCookieHeader(forceRefresh: forceRefresh)
                }
            )
        }
        self.activeRepository = demoRepositoryFactory()
    }

    public func bootstrap() async {
        sessionState = .launching
        authErrorMessage = nil

        preferences = await preferencesStore.loadSnapshot()
        biometricAvailable = await platformBridge.isBiometricAuthenticationAvailable()
        biometricEnabled = sessionVault.isBiometricEnabled()
        rememberMe = sessionVault.isRememberMeEnabled()
        rememberedUsername = sessionVault.loadRememberedUsername()

        let report = await platformBridge.inspectDeviceSecurity(
            strictMode: preferences.strictDeviceSecurityEnabled
        )
        securityReport = report
        if report.shouldBlock {
            Self.logger.error("Device security check blocked startup in strict mode")
            sessionState = .securityBlocked(reasons: report.findings)
            return
        }
        isSecurityNoticePresented = !report.isClean

        if preferences.isDemoModeEnabled {
            await activateDemoSession(persistPreference: false)
            return
        }

        if let storedTokens = try? sessionVault.loadTokens() {
            await restoreLiveSession(from: storedTokens)
            return
        }

        if !preferences.hasCompletedOnboarding {
            sessionState = .onboarding
        } else {
            sessionState = .unauthenticated(
                lastUsername: rememberedUsername,
                biometricAvailable: canUseBiometricSignIn
            )
        }
    }

    public func completeOnboarding() async {
        await preferencesStore.setOnboardingCompleted(true)
        preferences.hasCompletedOnboarding = true
        sessionState = .unauthenticated(
            lastUsername: rememberedUsername,
            biometricAvailable: canUseBiometricSignIn
        )
    }

    public func signInWithCredentials(
        username: String,
        password: String,
        rememberMe: Bool
    ) async {
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUser.isEmpty else {
            authErrorMessage = localized("auth.errors.empty_username")
            return
        }
        guard !password.isEmpty else {
            authErrorMessage = localized("auth.errors.empty_password")
            return
        }

        isAuthenticating = true
        authErrorMessage = nil
        defer { isAuthenticating = false }

        do {
            let transaction = try PKCEGenerator.makeTransaction(environment: environment)
            let callback = try await platformBridge.performSilentOIDCLogin(
                transaction: transaction,
                username: trimmedUser,
                password: password
            )
            guard callback.state == transaction.state else {
                throw AuthError.invalidState
            }

            let result = try await oidcEndpoints.exchangeAuthorizationCode(
                code: callback.authorizationCode,
                transaction: transaction
            )

            guard result.role == .student else {
                try? sessionVault.clearActiveSession(
                    preserveRememberedUsername: rememberMe,
                    preserveBiometricVault: false
                )
                biometricEnabled = false
                Self.logger.notice("Rejected non-student role during login: \(result.role.rawValue, privacy: .public)")
                sessionState = .unsupportedRole(roleName: result.role.rawValue)
                return
            }

            try sessionVault.saveTokens(result.tokens)
            try sessionVault.saveUserRole(.student)
            try sessionVault.setRememberMe(rememberMe)
            try sessionVault.saveRememberedUsername(rememberMe ? trimmedUser : nil)
            try? sessionVault.saveExternalWebCredentials(
                ExternalWebCredentials(username: trimmedUser, password: password)
            )

            self.rememberMe = rememberMe
            self.rememberedUsername = rememberMe ? trimmedUser : nil

            if biometricEnabled, result.tokens.hasRefreshToken {
                try? sessionVault.lockActiveRefreshTokenForBiometrics()
            }

            await preferencesStore.setDemoModeEnabled(false)
            await preferencesStore.setOnboardingCompleted(true)
            preferences.isDemoModeEnabled = false
            preferences.hasCompletedOnboarding = true

            await activateLiveSession(tokens: result.tokens, identity: result.identity)
        } catch {
            Self.logger.error("Credential sign-in failed: \(String(describing: error), privacy: .public)")
            authErrorMessage = localizedAuthError(error)
        }
    }

    public func signInWithBiometrics() async {
        guard biometricAvailable else {
            authErrorMessage = localized("auth.errors.biometric_unsupported")
            return
        }
        guard biometricEnabled, sessionVault.isBiometricTokenLocked() else {
            authErrorMessage = localized("auth.errors.biometric_disabled")
            return
        }

        isAuthenticating = true
        authErrorMessage = nil
        defer { isAuthenticating = false }

        do {
            let approved = try await platformBridge.authenticateBiometrically(
                reason: localized("auth.login.face_id")
            )
            guard approved else {
                authErrorMessage = localized("auth.errors.biometric_failed")
                return
            }

            guard let offlineToken = try sessionVault.unlockBiometricOfflineToken() else {
                throw AuthError.noRefreshToken
            }

            let refreshed = try await oidcEndpoints.refreshAccessToken(refreshToken: offlineToken)
            let claims = try JWTDecoder.decode(refreshed.accessToken)
            let savedRole = try? sessionVault.loadUserRole()
            let role = try JWTDecoder.resolveRole(
                payloadUserType: savedRole?.rawValue,
                claims: claims
            )

            guard role == .student else {
                try? sessionVault.clearActiveSession(
                    preserveRememberedUsername: rememberMe,
                    preserveBiometricVault: false
                )
                biometricEnabled = false
                sessionState = .unsupportedRole(roleName: role.rawValue)
                return
            }

            let identity = try JWTDecoder.resolveStudentIdentity(
                from: refreshed.accessToken,
                role: .student,
                fallbackSessionID: refreshed.sessionID
            )

            try sessionVault.saveTokens(refreshed)
            try sessionVault.saveUserRole(.student)
            if let rotatedRefresh = refreshed.refreshToken, !rotatedRefresh.isEmpty {
                try? sessionVault.biometricVault.saveOfflineToken(rotatedRefresh)
            }

            await preferencesStore.setDemoModeEnabled(false)
            await preferencesStore.setOnboardingCompleted(true)
            preferences.isDemoModeEnabled = false
            preferences.hasCompletedOnboarding = true

            await activateLiveSession(tokens: refreshed, identity: identity)
        } catch {
            Self.logger.error("Biometric sign-in failed: \(String(describing: error), privacy: .public)")
            authErrorMessage = localizedAuthError(error)
        }
    }

    public func enterDemoMode() async {
        authErrorMessage = nil
        await activateDemoSession(persistPreference: true)
    }

    public func switchMode(demo: Bool) async {
        authErrorMessage = nil
        if demo {
            await activateDemoSession(persistPreference: true)
            return
        }

        await preferencesStore.setDemoModeEnabled(false)
        preferences.isDemoModeEnabled = false
        isProfileConfirmationPresented = false
        profileConfirmationURL = nil

        if let storedTokens = try? sessionVault.loadTokens() {
            await restoreLiveSession(from: storedTokens)
        } else {
            refreshCoordinator = nil
            activeRepository = demoRepositoryFactory()
            unreadNoticeCount = 0
            sessionGeneration += 1
            sessionState = .unauthenticated(
                lastUsername: rememberedUsername,
                biometricAvailable: canUseBiometricSignIn
            )
        }
    }

    public func toggleBiometrics(_ enabled: Bool) async {
        authErrorMessage = nil
        if !enabled {
            try? sessionVault.setBiometricEnabled(false)
            biometricEnabled = false
            return
        }

        guard biometricAvailable else {
            authErrorMessage = localized("auth.errors.biometric_unsupported")
            biometricEnabled = false
            return
        }

        guard case let .live(tokens) = sessionState.context?.mode, tokens.hasRefreshToken else {
            authErrorMessage = localized("auth.errors.offline_access_required")
            biometricEnabled = false
            return
        }

        do {
            let approved = try await platformBridge.authenticateBiometrically(
                reason: localized("personal.face_id")
            )
            guard approved else {
                biometricEnabled = false
                return
            }
            try sessionVault.lockActiveRefreshTokenForBiometrics()
            biometricEnabled = true
        } catch {
            Self.logger.error("Enabling biometrics failed: \(String(describing: error), privacy: .public)")
            authErrorMessage = localizedAuthError(error)
            biometricEnabled = false
        }
    }

    public func setTheme(_ theme: AppThemePreference) async {
        await preferencesStore.setThemePreference(theme)
        preferences.themePreference = theme
    }

    public func setLanguage(_ language: AppLanguage) async {
        await preferencesStore.setLanguage(language)
        preferences.language = language
    }

    public func setStudyReminders(enabled: Bool, leadMinutes: Int? = nil) async {
        await preferencesStore.setStudyReminders(enabled: enabled, leadMinutes: leadMinutes)
        preferences.studyRemindersEnabled = enabled
        if let leadMinutes {
            preferences.reminderLeadMinutes = UserPreferencesSnapshot.normalizedLeadMinutes(leadMinutes)
        }
        if !enabled {
            await platformBridge.cancelAllStudyReminders()
        }
    }

    public func setStrictDeviceSecurity(_ enabled: Bool) async {
        await preferencesStore.setStrictDeviceSecurityEnabled(enabled)
        preferences.strictDeviceSecurityEnabled = enabled
    }

    public func saveFallbackBellSchedule(_ schedule: PeriodClockSchedule) async {
        await preferencesStore.saveFallbackBellSchedule(schedule)
        preferences.fallbackBellSchedule = schedule
    }

    public func resetFallbackBellSchedule() async {
        await preferencesStore.resetFallbackBellSchedule()
        preferences.fallbackBellSchedule = .defaultVAU
    }

    public func refreshUnreadNoticeCount(articleIDs: [String]? = nil) async {
        let ids: [String]
        if let articleIDs {
            ids = articleIDs
        } else if let page = try? await activeRepository.fetchNewsPage(
            pageNumber: 1,
            pageSize: 10,
            categoryID: nil,
            search: nil
        ) {
            ids = page.value.items.map(\.id)
        } else {
            return
        }

        unreadNoticeCount = await preferencesStore.unreadCount(in: ids)
    }

    public func markNoticeAsRead(_ articleID: String, knownArticleIDs: [String]? = nil) async {
        await preferencesStore.markNewsAsRead(articleID)
        preferences.readNewsIDs.insert(articleID)
        if let knownArticleIDs {
            unreadNoticeCount = await preferencesStore.unreadCount(in: knownArticleIDs)
        } else if unreadNoticeCount > 0 {
            unreadNoticeCount -= 1
        }
    }

    public func markAllNoticesAsRead(_ articleIDs: [String]) async {
        await preferencesStore.markAllNewsAsRead(articleIDs)
        for id in articleIDs {
            preferences.readNewsIDs.insert(id)
        }
        unreadNoticeCount = 0
    }

    public func dismissSecurityNotice() {
        isSecurityNoticePresented = false
    }

    public func snoozeProfileConfirmation() {
        guard let account = currentIdentity?.accountID else { return }
        dismissProfileConfirmation()
        Task { await preferencesStore.snoozeProfileReminder(for: account) }
    }

    public func dismissProfileConfirmation() {
        isProfileConfirmationPresented = false
    }

    public func markProfileConfirmed() {
        isProfileConfirmationPresented = false
        if case let .authenticated(context) = sessionState {
            sessionState = .authenticated(context.withProfileConfirmed(true))
        }
    }

    public func returnToLogin() {
        authErrorMessage = nil
        isProfileConfirmationPresented = false
        profileConfirmationURL = nil
        sessionState = .unauthenticated(
            lastUsername: rememberedUsername,
            biometricAvailable: canUseBiometricSignIn
        )
    }

    public func clearAuthError() {
        authErrorMessage = nil
    }

    public func clearAllCaches() async {
        do {
            try await cacheStore.clearAll()
        } catch {
            Self.logger.warning("Cache clear returned error: \(error.localizedDescription, privacy: .public)")
        }
        await preferencesStore.clearReadNewsHistory()
        preferences.readNewsIDs = []
        await refreshUnreadNoticeCount()
    }

    public func signOut() async {
        guard !isSigningOut else { return }
        isSigningOut = true
        defer { isSigningOut = false }
        authErrorMessage = nil
        isProfileConfirmationPresented = false
        profileConfirmationURL = nil

        if case let .live(tokens) = sessionState.context?.mode {
            if let refreshToken = tokens.refreshToken, !refreshToken.isEmpty {
                do {
                    try await oidcEndpoints.revokeRefreshToken(refreshToken)
                } catch {
                    Self.logger.warning("Refresh token revocation skipped: \(error.localizedDescription, privacy: .public)")
                }
            }
            do {
                try await oidcEndpoints.logoutSession(
                    refreshToken: tokens.refreshToken,
                    idTokenHint: tokens.idToken
                )
            } catch {
                Self.logger.warning("OIDC logout call skipped: \(error.localizedDescription, privacy: .public)")
            }
        }

        try? sessionVault.clearActiveSession(
            preserveRememberedUsername: rememberMe,
            preserveBiometricVault: false
        )
        try? await cacheStore.clearAll()
        await platformBridge.clearLibraryWebSession()
        await platformBridge.clearAllPortalWebSessions()
        await platformBridge.cancelAllStudyReminders()
        await preferencesStore.setDemoModeEnabled(false)

        preferences.isDemoModeEnabled = false
        biometricEnabled = false
        unreadNoticeCount = 0
        refreshCoordinator = nil
        activeRepository = demoRepositoryFactory()
        sessionGeneration += 1
        if !rememberMe {
            rememberedUsername = nil
        }

        sessionState = .unauthenticated(
            lastUsername: rememberedUsername,
            biometricAvailable: canUseBiometricSignIn
        )
    }

    public func localized(
        _ key: String,
        arguments: [String: String] = [:]
    ) -> String {
        L10n.string(key, language: language, arguments: arguments)
    }

    public func localizedAuthError(_ error: Error) -> String {
        if let authError = error as? AuthError {
            return mapAuthError(authError)
        }
        if error is JWTError {
            return localized("auth.errors.unknown_role")
        }
        if let httpError = error as? HTTPError {
            switch httpError {
            case .transportError:
                return localized("errors.network")
            case let .httpStatus(code, _, _):
                if code == 401 || code == 403 {
                    return localized("auth.errors.session_expired")
                }
                return localized("errors.server")
            default:
                return localized("auth.errors.login_failed")
            }
        }
        return localized("auth.errors.login_failed")
    }

    private func activateDemoSession(persistPreference: Bool) async {
        if persistPreference {
            await preferencesStore.setDemoModeEnabled(true)
            await preferencesStore.setOnboardingCompleted(true)
            preferences.isDemoModeEnabled = true
            preferences.hasCompletedOnboarding = true
        }
        refreshCoordinator = nil
        activeRepository = demoRepositoryFactory()
        isProfileConfirmationPresented = false
        profileConfirmationURL = nil
        sessionGeneration += 1
        sessionState = .authenticated(DemoFixtures.sessionContext)
        await refreshUnreadNoticeCount()
    }

    private func restoreLiveSession(from storedTokens: TokenBundle) async {
        let coordinator = makeRefreshCoordinator()
        refreshCoordinator = coordinator

        var activeTokens = storedTokens
        if storedTokens.isExpired() {
            guard storedTokens.hasRefreshToken else {
                try? sessionVault.deleteTokens()
                sessionState = .sessionExpired(reason: localized("auth.errors.session_expired"))
                return
            }

            do {
                activeTokens = try await coordinator.refreshIfNeeded(
                    failedAccessToken: storedTokens.accessToken
                )
            } catch let authError as AuthError {
                Self.logger.error("Session restore refresh failed: \(authError.localizedDescription, privacy: .public)")
                if case .networkError = authError {
                    // Offline startup: keep stored tokens and enter session so cached data stays readable.
                    activeTokens = storedTokens
                } else {
                    try? sessionVault.deleteTokens()
                    sessionState = .sessionExpired(reason: localizedAuthError(authError))
                    return
                }
            } catch {
                Self.logger.error("Session restore refresh failed: \(error.localizedDescription, privacy: .public)")
                activeTokens = storedTokens
            }
        }

        do {
            let claims = try JWTDecoder.decode(activeTokens.accessToken)
            let savedRole = try? sessionVault.loadUserRole()
            let role = try JWTDecoder.resolveRole(
                payloadUserType: savedRole?.rawValue,
                claims: claims
            )
            guard role == .student else {
                sessionState = .unsupportedRole(roleName: role.rawValue)
                return
            }

            let identity = try JWTDecoder.resolveStudentIdentity(
                from: activeTokens.accessToken,
                role: .student,
                fallbackSessionID: activeTokens.sessionID
            )
            await activateLiveSession(tokens: activeTokens, identity: identity)
        } catch {
            Self.logger.error("Stored JWT validation failed: \(String(describing: error), privacy: .public)")
            try? sessionVault.deleteTokens()
            sessionState = .unauthenticated(
                lastUsername: rememberedUsername,
                biometricAvailable: canUseBiometricSignIn
            )
        }
    }

    private func activateLiveSession(
        tokens: TokenBundle,
        identity: StudentIdentity
    ) async {
        // Always ensure vault holds the active tokens before constructing live repositories.
        if (try? sessionVault.loadTokens()) == nil {
            try? sessionVault.saveTokens(tokens)
        }
        activeRepository = makeLiveRepository()

        var profileConfirmed = true
        do {
            let status = try await activeRepository.fetchProfileConfirmationStatus()
            profileConfirmed = status.isConfirmed
            if !status.isConfirmed {
                profileConfirmationURL = status.confirmationURL ?? environment.personalProfileWebURL
                isProfileConfirmationPresented = await preferencesStore.profileReminderDue(for: identity.accountID)
            } else {
                profileConfirmationURL = nil
                isProfileConfirmationPresented = false
            }
        } catch {
            // Fail open on confirmation probe errors so students are never trapped out of live tabs.
            Self.logger.warning("Profile confirmation probe skipped: \(error.localizedDescription, privacy: .public)")
        }

        let context = SessionContext(
            mode: .live(tokens),
            identity: identity,
            profileConfirmed: profileConfirmed
        )
        sessionGeneration += 1
        sessionState = .authenticated(context)
        await refreshUnreadNoticeCount()
    }

    private func makeRefreshCoordinator() -> TokenRefreshCoordinator {
        if let existing = refreshCoordinator {
            return existing
        }
        let coordinator = TokenRefreshCoordinator(
            sessionVault: sessionVault,
            oidcEndpoints: oidcEndpoints,
            onSessionExpired: { [weak self] reason in
                Task { @MainActor in
                    self?.handleSessionExpired(reason: reason)
                }
            }
        )
        refreshCoordinator = coordinator
        return coordinator
    }

    private func makeLiveRepository() -> any StudentDataRepository {
        let coordinator = makeRefreshCoordinator()
        let authenticatedClient = AuthenticatedHTTPClient(
            client: httpClient,
            refreshCoordinator: coordinator
        )
        return liveRepositoryFactory(authenticatedClient, httpClient, cacheStore)
    }

    private func handleSessionExpired(reason: String) {
        guard case let .authenticated(context) = sessionState, !context.mode.isDemo else {
            return
        }
        try? sessionVault.deleteTokens()
        refreshCoordinator = nil
        activeRepository = demoRepositoryFactory()
        isProfileConfirmationPresented = false
        sessionGeneration += 1
        let message = reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? localized("auth.errors.session_expired")
            : reason
        sessionState = .sessionExpired(reason: message)
    }

    private func mapAuthError(_ error: AuthError) -> String {
        switch error {
        case .emptyUsername:
            localized("auth.errors.empty_username")
        case .emptyPassword:
            localized("auth.errors.empty_password")
        case .invalidCredentials:
            localized("auth.errors.invalid")
        case .accountLocked:
            localized("auth.errors.account_locked")
        case .accountDisabled:
            localized("auth.errors.account_disabled")
        case .accountActionRequired:
            localized("auth.errors.account_action_required")
        case .ssoConfigurationError:
            localized("auth.errors.sso_configuration")
        case .invalidState, .missingAuthorizationCode, .invalidNonce, .missingAccountID:
            localized("auth.errors.login_failed")
        case .offlineAccessRequired:
            localized("auth.errors.offline_access_required")
        case .unknownUserRole, .unsupportedRole:
            localized("auth.errors.unknown_role")
        case .noRefreshToken:
            localized("auth.errors.no_refresh_token")
        case .refreshFailed:
            localized("auth.errors.refresh_failed")
        case .sessionExpired:
            localized("auth.errors.session_expired")
        case .biometricUnavailable:
            localized("auth.errors.biometric_unsupported")
        case .biometricDisabled:
            localized("auth.errors.biometric_disabled")
        case .biometricFailed, .biometricPersistenceFailed:
            localized("auth.errors.biometric_failed")
        case .cancelled:
            localized("auth.errors.login_failed")
        case .networkError:
            localized("errors.network")
        }
    }
}
