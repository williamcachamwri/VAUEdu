import Foundation
import Testing
import VAUCore

@Suite("AuthModels")
struct AuthModelsTests {
    @Test func userRoleParsesCanonicalWireValuesOnly() {
        #expect(UserRole.fromWireValue("student") == .student)
        #expect(UserRole.fromWireValue("  STUDENT \n") == .student)
        #expect(UserRole.fromWireValue("staff") == .staff)
        #expect(UserRole.fromWireValue("Staff") == .staff)
        #expect(UserRole.fromWireValue("admin") == nil)
        #expect(UserRole.fromWireValue("") == nil)
    }

    @Test func tokenBundleExpiryAppliesLeewayAndDetectsOfflineScope() {
        let baseDate = Date(timeIntervalSince1970: 1_766_384_400)
        let bundle = TokenBundle(
            accessToken: "access-token",
            refreshToken: "refresh-token",
            idToken: "id-token",
            expiresAt: baseDate.addingTimeInterval(60),
            sessionID: "sid-1",
            scope: "openid profile email offline_access"
        )

        #expect(!bundle.isExpired(at: baseDate, leeway: 30))
        #expect(bundle.isExpired(at: baseDate.addingTimeInterval(31), leeway: 30))
        #expect(bundle.isExpired(at: baseDate.addingTimeInterval(60), leeway: 0))
        #expect(bundle.hasRefreshToken)
        #expect(bundle.hasOfflineAccess)

        let onlineOnly = TokenBundle(
            accessToken: "access-token",
            refreshToken: "   ",
            expiresAt: baseDate.addingTimeInterval(60),
            scope: "openid profile"
        )
        #expect(!onlineOnly.hasRefreshToken)
        #expect(!onlineOnly.hasOfflineAccess)
    }

    @Test func studentIdentityEncodesLibraryReadingStorageKey() {
        let identity = StudentIdentity(
            accountID: "vau:student/2254810128@vau.edu.vn",
            studentCode: "2254810128",
            fullName: "Nguyễn Minh Khang"
        )

        #expect(
            identity.libraryReadingStorageKey
                == "library.reading.vau%3Astudent%2F2254810128%40vau.edu.vn"
        )
    }

    @Test func sessionStateTransitionsPreserveContextInvariants() {
        let identity = StudentIdentity(
            accountID: "acc-1",
            studentCode: "2254810128",
            fullName: "Nguyễn Minh Khang"
        )
        let initialTokens = TokenBundle(
            accessToken: "initial-access",
            refreshToken: "initial-refresh",
            expiresAt: Date(timeIntervalSince1970: 1_766_384_400)
        )
        let initialContext = SessionContext(mode: .live(initialTokens), identity: identity, profileConfirmed: false)
        let confirmedContext = initialContext.withProfileConfirmed(true)

        #expect(confirmedContext.mode.tokens == initialTokens)
        #expect(confirmedContext.profileConfirmed)

        let liveTokens = TokenBundle(
            accessToken: "live-access",
            refreshToken: "live-refresh",
            expiresAt: Date(timeIntervalSince1970: 1_766_388_000)
        )
        let upgraded = confirmedContext.replacingTokens(liveTokens)
        #expect(upgraded.mode.tokens == liveTokens)

        let authenticated = SessionState.authenticated(upgraded)
        #expect(authenticated.isAuthenticated)
        #expect(authenticated.context == upgraded)

        let blocked = SessionState.securityBlocked(
            reasons: [
                SecurityFinding(
                    id: "jb-1",
                    kind: .jailbreakPath,
                    severity: .advisory,
                    detail: "/Applications/Cydia.app"
                )
            ]
        )
        #expect(!blocked.isAuthenticated)
        #expect(blocked.context == nil)
    }

    @Test func authErrorsProvideHumanReadableDescriptionsNeverRawNSErrorCodes() {
        let samples: [AuthError] = [
            .emptyUsername,
            .emptyPassword,
            .invalidCredentials,
            .accountLocked,
            .accountDisabled,
            .accountActionRequired(nil),
            .ssoConfigurationError("bad client"),
            .invalidState,
            .missingAuthorizationCode,
            .invalidNonce,
            .offlineAccessRequired,
            .unknownUserRole("guest"),
            .unsupportedRole(.staff),
            .missingAccountID,
            .noRefreshToken,
            .refreshFailed("invalid_grant"),
            .sessionExpired("No active access token"),
            .biometricUnavailable,
            .biometricDisabled,
            .biometricFailed("Face ID cancelled"),
            .biometricPersistenceFailed("Keychain locked"),
            .cancelled,
            .networkError("Offline"),
        ]

        for error in samples {
            let description = error.localizedDescription
            #expect(!description.isEmpty)
            #expect(!description.contains("VAUCore.AuthError"))
            #expect(!description.contains("error 5"))
        }
    }
}
