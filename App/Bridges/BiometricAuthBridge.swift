import Foundation
import LocalAuthentication
import os
import VAUCore

nonisolated struct BiometricAuthBridge: Sendable {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "BiometricAuthBridge"
    )

    func isAvailable() -> Bool {
        let context = LAContext()
        var authError: NSError?
        let available = context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            error: &authError
        )
        if !available, let authError {
            Self.logger.debug("Biometry unavailable: \(authError.localizedDescription, privacy: .public)")
        }
        return available
    }

    func authenticate(reason: String) async throws -> Bool {
        let context = LAContext()
        context.localizedCancelTitle = "Huỷ"
        context.localizedFallbackTitle = ""

        var capabilityError: NSError?
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            error: &capabilityError
        ) else {
            throw Self.mapError(capabilityError)
        }

        do {
            return try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: reason
            )
        } catch {
            Self.logger.notice("Biometric evaluation ended with error: \(error.localizedDescription, privacy: .public)")
            throw Self.mapError(error as NSError)
        }
    }

    private static func mapError(_ error: NSError?) -> AuthError {
        guard let error else {
            return .biometricUnavailable
        }
        let code = LAError.Code(rawValue: error.code)
        switch code {
        case .userCancel, .appCancel, .systemCancel:
            return .cancelled
        case .biometryNotAvailable, .biometryNotEnrolled, .passcodeNotSet:
            return .biometricUnavailable
        case .biometryLockout:
            return .biometricFailed("Biometric authentication is locked out")
        case .authenticationFailed, .userFallback, .invalidContext, .notInteractive, .watchNotAvailable, .biometryNotPaired, .biometryDisconnected, .invalidDimensions, .companionNotAvailable:
            return .biometricFailed(error.localizedDescription)
        case .none:
            return .biometricFailed(error.localizedDescription)
        @unknown default:
            return .biometricFailed(error.localizedDescription)
        }
    }
}
