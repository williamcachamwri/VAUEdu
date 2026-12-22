import SwiftUI

public struct VAUEmptyStateView: View {
    @Environment(\.vauPalette) private var palette
    private let systemImage: String
    private let title: String
    private let message: String?
    private let actionTitle: String?
    private let action: (() -> Void)?

    public init(
        systemImage: String,
        title: String,
        message: String? = nil,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: VAUSpacing.sm) {
            ZStack {
                Circle()
                    .fill(palette.elevatedSurface)
                Circle()
                    .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                Image(systemName: systemImage)
                    .font(VAUType.title)
                    .foregroundStyle(palette.secondaryInk)
            }
            .frame(width: 52, height: 52)
            .accessibilityHidden(true)

            VStack(spacing: VAUSpacing.xxs) {
                Text(title)
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if let message, !message.isEmpty {
                    Text(message)
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: 320)

            if let actionTitle, let action, !actionTitle.isEmpty {
                let buttonShape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                Button(action: action) {
                    Text(actionTitle)
                        .vauTextStyle(.footnoteMedium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .allowsTightening(true)
                        .foregroundStyle(palette.accentBlue)
                        .padding(.horizontal, VAUSpacing.md)
                        .padding(.vertical, VAUSpacing.xs)
                        .background(palette.subtleBlueFill, in: buttonShape)
                        .overlay {
                            buttonShape.strokeBorder(
                                palette.accentBlue.opacity(palette.isDark ? 0.28 : 0.22),
                                lineWidth: VAURadius.hairline
                            )
                        }
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.obsidianPressable)
                .padding(.top, VAUSpacing.xxs)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, VAUSpacing.xl)
        .padding(.vertical, VAUSpacing.xxl)
    }
}

public struct VAUErrorRetryView: View {
    @Environment(\.vauPalette) private var palette
    private let title: String
    private let message: String
    private let retryTitle: String
    private let systemImage: String
    private let onRetry: () -> Void

    public init(
        title: String,
        message: String,
        retryTitle: String,
        systemImage: String = "exclamationmark.triangle",
        onRetry: @escaping () -> Void
    ) {
        self.title = title
        self.message = message
        self.retryTitle = retryTitle
        self.systemImage = systemImage
        self.onRetry = onRetry
    }

    public var body: some View {
        ObsidianCard(padding: VAUSpacing.lg, cornerRadius: VAURadius.card) {
            VStack(spacing: VAUSpacing.sm) {
                ZStack {
                    Circle()
                        .fill(palette.subtleDangerFill)
                    Circle()
                        .strokeBorder(
                            palette.danger.opacity(palette.isDark ? 0.28 : 0.22),
                            lineWidth: VAURadius.hairline
                        )
                    Image(systemName: systemImage)
                        .font(VAUType.headline)
                        .foregroundStyle(palette.danger)
                }
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)

                VStack(spacing: VAUSpacing.xxs) {
                    Text(title)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(message)
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                let buttonShape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                Button(action: onRetry) {
                    HStack(spacing: VAUSpacing.xxs) {
                        Image(systemName: "arrow.clockwise")
                            .font(VAUType.footnoteMedium)
                        Text(retryTitle)
                            .vauTextStyle(.footnoteMedium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .allowsTightening(true)
                    }
                    .foregroundStyle(palette.accentBlue)
                    .padding(.horizontal, VAUSpacing.md)
                    .padding(.vertical, VAUSpacing.xs)
                    .background(palette.subtleBlueFill, in: buttonShape)
                    .overlay {
                        buttonShape.strokeBorder(
                            palette.accentBlue.opacity(palette.isDark ? 0.28 : 0.22),
                            lineWidth: VAURadius.hairline
                        )
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.obsidianPressable)
                .padding(.top, VAUSpacing.xxs)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

public struct VAUSkeletonBlock: View {
    nonisolated public static let restingOpacity: Double = 0.72
    nonisolated public static let pulseRange: ClosedRange<Double> = 0.42...0.92

    nonisolated public static func opacity(isDimmed: Bool, reduceMotion: Bool) -> Double {
        guard !reduceMotion else { return restingOpacity }
        return isDimmed ? pulseRange.lowerBound : pulseRange.upperBound
    }

    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDimmed = false

    private let width: CGFloat?
    private let height: CGFloat
    private let cornerRadius: CGFloat

    public init(
        width: CGFloat? = nil,
        height: CGFloat = 16,
        cornerRadius: CGFloat = VAURadius.compact
    ) {
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(palette.elevatedSurface)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .opacity(Self.opacity(isDimmed: isDimmed, reduceMotion: reduceMotion))
            .onAppear {
                updatePulse()
            }
            .onChange(of: reduceMotion) { _, _ in
                updatePulse()
            }
            .accessibilityHidden(true)
    }

    private func updatePulse() {
        if reduceMotion {
            isDimmed = false
            return
        }
        withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
            isDimmed = true
        }
    }
}
