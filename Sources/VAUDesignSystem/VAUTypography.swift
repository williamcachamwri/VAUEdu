import SwiftUI

nonisolated public enum VAUType {
    public static let minimumReadableSize: CGFloat = 13

    public static let displayLarge: Font = .system(.largeTitle, design: .default, weight: .bold)
    public static let display: Font = .system(.title, design: .default, weight: .bold)
    public static let title: Font = .system(.title2, design: .default, weight: .semibold)
    public static let headline: Font = .system(.headline, design: .default, weight: .semibold)
    public static let subheadline: Font = .system(.subheadline, design: .default, weight: .medium)
    public static let body: Font = .system(.body, design: .default, weight: .regular)
    public static let bodyMedium: Font = .system(.body, design: .default, weight: .medium)
    public static let callout: Font = .system(.callout, design: .default, weight: .regular)
    public static let footnote: Font = .system(.footnote, design: .default, weight: .regular)
    public static let footnoteMedium: Font = .system(.footnote, design: .default, weight: .medium)

    public static let metricHero: Font = .system(.largeTitle, design: .default, weight: .bold)
        .monospacedDigit()
    public static let metricLarge: Font = .system(.title2, design: .monospaced, weight: .semibold)
        .monospacedDigit()
    public static let metric: Font = .system(.headline, design: .default, weight: .semibold)
        .monospacedDigit()
    public static let metricCompact: Font = .system(.subheadline, design: .default, weight: .medium)
        .monospacedDigit()
    public static let code: Font = .system(.footnote, design: .monospaced, weight: .medium)
        .monospacedDigit()
    public static let codeLarge: Font = .system(.callout, design: .monospaced, weight: .semibold)
        .monospacedDigit()
    public static let timestamp: Font = .system(.footnote, design: .default, weight: .regular)
        .monospacedDigit()

    public enum Style: String, CaseIterable, Hashable, Sendable {
        case displayLarge
        case display
        case title
        case headline
        case subheadline
        case body
        case bodyMedium
        case callout
        case footnote
        case footnoteMedium
        case metricHero
        case metricLarge
        case metric
        case metricCompact
        case code
        case codeLarge
        case timestamp

        public var font: Font {
            switch self {
            case .displayLarge: VAUType.displayLarge
            case .display: VAUType.display
            case .title: VAUType.title
            case .headline: VAUType.headline
            case .subheadline: VAUType.subheadline
            case .body: VAUType.body
            case .bodyMedium: VAUType.bodyMedium
            case .callout: VAUType.callout
            case .footnote: VAUType.footnote
            case .footnoteMedium: VAUType.footnoteMedium
            case .metricHero: VAUType.metricHero
            case .metricLarge: VAUType.metricLarge
            case .metric: VAUType.metric
            case .metricCompact: VAUType.metricCompact
            case .code: VAUType.code
            case .codeLarge: VAUType.codeLarge
            case .timestamp: VAUType.timestamp
            }
        }

        // Apple optical-sizing tracking: tighten display titles, keep body neutral,
        // and slightly open small tabular codes for clarity.
        public var tracking: CGFloat {
            switch self {
            case .displayLarge, .display, .metricHero:
                -0.5
            case .title, .metricLarge:
                -0.3
            case .headline, .metric:
                -0.15
            case .subheadline, .body, .bodyMedium, .callout, .metricCompact, .timestamp:
                0.0
            case .footnote, .footnoteMedium:
                0.1
            case .code, .codeLarge:
                0.25
            }
        }

        public var isMonospacedNumeric: Bool {
            switch self {
            case .metricHero, .metricLarge, .metric, .metricCompact, .code, .codeLarge, .timestamp:
                true
            case .displayLarge, .display, .title, .headline, .subheadline,
                 .body, .bodyMedium, .callout, .footnote, .footnoteMedium:
                false
            }
        }

        public var nominalPointSize: CGFloat {
            switch self {
            case .displayLarge, .metricHero: 34
            case .display: 28
            case .title, .metricLarge: 22
            case .headline, .body, .bodyMedium, .metric: 17
            case .callout, .codeLarge: 16
            case .subheadline, .metricCompact: 15
            case .footnote, .footnoteMedium, .code, .timestamp: 13
            }
        }
    }
}

public struct VAUTextStyleModifier: ViewModifier {
    private let style: VAUType.Style

    public init(style: VAUType.Style) {
        self.style = style
    }

    public func body(content: Content) -> some View {
        content
            .font(style.font)
            .tracking(style.tracking)
    }
}

extension View {
    public func vauTextStyle(_ style: VAUType.Style) -> some View {
        modifier(VAUTextStyleModifier(style: style))
    }
}
