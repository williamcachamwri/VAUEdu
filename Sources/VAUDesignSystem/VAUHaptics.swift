import SwiftUI
import VAUCore

extension HapticFeedbackStyle {
    nonisolated public var sensoryFeedback: SensoryFeedback {
        switch self {
        case .selection:
            .selection
        case .lightImpact:
            .impact(flexibility: .soft, intensity: 0.55)
        case .mediumImpact:
            .impact(flexibility: .solid, intensity: 0.80)
        case .success:
            .success
        case .warning:
            .warning
        case .error:
            .error
        }
    }
}

extension View {
    public func vauSensoryFeedback<T: Equatable>(
        trigger: T,
        style: HapticFeedbackStyle
    ) -> some View {
        sensoryFeedback(style.sensoryFeedback, trigger: trigger)
    }

    public func vauSensoryFeedback<T: Equatable>(
        trigger: T,
        style: HapticFeedbackStyle,
        condition: @escaping (T, T) -> Bool
    ) -> some View {
        sensoryFeedback(style.sensoryFeedback, trigger: trigger, condition: condition)
    }
}
