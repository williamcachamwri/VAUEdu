import Foundation
import Testing
import VAUCore
import VAUStorage

@Suite("SessionVault")
struct SessionVaultTests {
    @Test func persistsSessionBundleMetadataAndExternalWebCredentials() throws {
        let backend = MemoryKeychainBackend()
        let vault = SessionVault(backend: backend)

        let bundle = TokenBundle(
            accessToken: "access-123",
            refreshToken: "offline-refresh-456",
            idToken: "id-789",
            expiresAt: Date(timeIntervalSince1970: 1_800_000_000),
            sessionID: "sid-1",
            scope: "openid profile email offline_access"
        )
        try vault.saveTokens(bundle)
        try vault.saveUserRole(.student)
        try vault.setRememberMe(true)
        try vault.saveRememberedUsername("2254810128")
        try vault.saveExternalWebCredentials(ExternalWebCredentials(username: "2254810128", password: "secret"))

        #expect(try vault.loadTokens() == bundle)
        #expect(try vault.loadUserRole() == .student)
        #expect(vault.isRememberMeEnabled())
        #expect(vault.loadRememberedUsername() == "2254810128")
        #expect(try vault.loadExternalWebCredentials() == ExternalWebCredentials(username: "2254810128", password: "secret"))
    }

    @Test func locksAndUnlocksOfflineTokenInIsolatedBiometricVault() throws {
        let backend = MemoryKeychainBackend()
        let vault = SessionVault(backend: backend)

        #expect(throws: AuthError.noRefreshToken) {
            try vault.lockActiveRefreshTokenForBiometrics()
        }

        let bundle = TokenBundle(
            accessToken: "access-1",
            refreshToken: "offline-token-xyz",
            expiresAt: Date(timeIntervalSince1970: 1_800_000_000),
            scope: "openid offline_access"
        )
        try vault.saveTokens(bundle)
        try vault.lockActiveRefreshTokenForBiometrics()

        #expect(vault.isBiometricEnabled())
        #expect(vault.isBiometricTokenLocked())
        #expect(try vault.unlockBiometricOfflineToken() == "offline-token-xyz")
        #expect(
            backend.storedProtection(
                service: BiometricTokenVault.defaultService,
                account: BiometricTokenVault.offlineTokenKey
            ) == .biometryCurrentSetAfterFirstUnlock
        )

        // Clearing active session while preserving biometric vault keeps offline token usable.
        try vault.clearActiveSession(preserveRememberedUsername: true, preserveBiometricVault: true)
        #expect(try vault.loadTokens() == nil)
        #expect(try vault.unlockBiometricOfflineToken() == "offline-token-xyz")

        // Disabling biometrics wipes the isolated biometric vault immediately.
        try vault.setBiometricEnabled(false)
        #expect(!vault.isBiometricTokenLocked())
        #expect(try vault.biometricVault.loadOfflineToken() == nil)
    }
}
