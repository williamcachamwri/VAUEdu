import SwiftUI
import VAUCore
import VAUDesignSystem

public struct SessionExpiredView: View {
    @Environment(\.vauPalette) private var palette
    private let reason: String?
    private let language: AppLanguage
    private let onSignInAgain: () -> Void

    public init(
        reason: String? = nil,
        language: AppLanguage,
        onSignInAgain: @escaping () -> Void
    ) {
        self.reason = reason
        self.language = language
        self.onSignInAgain = onSignInAgain
    }

    public var body: some View {
        ZStack {
            palette.canvas
                .ignoresSafeArea()

            ObsidianCard(padding: VAUSpacing.xl, cornerRadius: VAURadius.card) {
                VStack(spacing: VAUSpacing.md) {
                    gateIcon(systemImage: "clock.badge.exclamationmark", tone: palette.warning, fill: palette.subtleWarningFill)

                    VStack(spacing: VAUSpacing.xs) {
                        Text(L10n.string("auth.session_expired.title", language: language))
                            .vauTextStyle(.title)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.center)

                        Text(L10n.string("auth.session_expired.message", language: language))
                            .vauTextStyle(.subheadline)
                            .foregroundStyle(palette.secondaryInk)
                            .multilineTextAlignment(.center)

                        if let reason, !reason.isEmpty {
                            Text(reason)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.tertiaryInk)
                                .multilineTextAlignment(.center)
                                .padding(.top, VAUSpacing.xxs)
                        }
                    }

                    Button(action: onSignInAgain) {
                        Text(L10n.string("auth.session_expired.action", language: language))
                            .vauTextStyle(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .foregroundStyle(palette.onAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                palette.accentBlue,
                                in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                            )
                    }
                    .buttonStyle(.obsidianPressable)
                    .padding(.top, VAUSpacing.xs)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .frame(maxWidth: 440)
        }
    }
}

public struct UnsupportedRoleView: View {
    @Environment(\.vauPalette) private var palette
    private let roleName: String
    private let language: AppLanguage
    private let onSignOut: () -> Void
    private let onEnterDemo: (() -> Void)?

    public init(
        roleName: String,
        language: AppLanguage,
        onSignOut: @escaping () -> Void,
        onEnterDemo: (() -> Void)? = nil
    ) {
        self.roleName = roleName
        self.language = language
        self.onSignOut = onSignOut
        self.onEnterDemo = onEnterDemo
    }

    public var body: some View {
        ZStack {
            palette.canvas
                .ignoresSafeArea()

            ObsidianCard(padding: VAUSpacing.xl, cornerRadius: VAURadius.card) {
                VStack(spacing: VAUSpacing.md) {
                    gateIcon(systemImage: "person.crop.circle.badge.xmark", tone: palette.accentCopper, fill: palette.subtleCopperFill)

                    StatusPill(roleName.uppercased(), tone: .copper, compact: true)

                    VStack(spacing: VAUSpacing.xs) {
                        Text(L10n.string("auth.errors.unsupported_role_title", language: language))
                            .vauTextStyle(.title)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.center)

                        Text(L10n.string("auth.errors.unsupported_role_message", language: language))
                            .vauTextStyle(.subheadline)
                            .foregroundStyle(palette.secondaryInk)
                            .multilineTextAlignment(.center)
                    }

                    VStack(spacing: VAUSpacing.sm) {
                        Button(action: onSignOut) {
                            Text(L10n.string("personal.logout", language: language))
                                .vauTextStyle(.headline)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .foregroundStyle(palette.onAccent)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(
                                    palette.accentBlue,
                                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                )
                        }
                        .buttonStyle(.obsidianPressable)

                        if let onEnterDemo {
                            Button(action: onEnterDemo) {
                                Text(L10n.string("auth.login.demo_mode", language: language))
                                    .vauTextStyle(.footnoteMedium)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                                    .foregroundStyle(palette.secondaryInk)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, VAUSpacing.xs)
                            }
                            .buttonStyle(.obsidianPressable)
                        }
                    }
                    .padding(.top, VAUSpacing.xs)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .frame(maxWidth: 440)
        }
    }
}

public struct DeviceSecurityNoticeView: View {
    @Environment(\.vauPalette) private var palette
    private let findings: [SecurityFinding]
    private let isBlocking: Bool
    private let language: AppLanguage
    private let onContinue: (() -> Void)?
    private let onRetryCheck: (() -> Void)?

    public init(
        findings: [SecurityFinding],
        isBlocking: Bool,
        language: AppLanguage,
        onContinue: (() -> Void)? = nil,
        onRetryCheck: (() -> Void)? = nil
    ) {
        self.findings = findings
        self.isBlocking = isBlocking
        self.language = language
        self.onContinue = onContinue
        self.onRetryCheck = onRetryCheck
    }

    public var body: some View {
        ZStack {
            palette.canvas
                .ignoresSafeArea()

            ScrollView {
                ObsidianCard(padding: VAUSpacing.xl, cornerRadius: VAURadius.card) {
                    VStack(spacing: VAUSpacing.md) {
                        gateIcon(
                            systemImage: isBlocking ? "shield.slash" : "exclamationmark.shield",
                            tone: isBlocking ? palette.danger : palette.warning,
                            fill: isBlocking ? palette.subtleDangerFill : palette.subtleWarningFill
                        )

                        VStack(spacing: VAUSpacing.xs) {
                            Text(
                                L10n.string(
                                    isBlocking ? "security.blocked_title" : "security.notice_title",
                                    language: language
                                )
                            )
                            .vauTextStyle(.title)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.center)

                            Text(
                                L10n.string(
                                    isBlocking ? "security.blocked_message" : "security.notice_message",
                                    language: language
                                )
                            )
                            .vauTextStyle(.subheadline)
                            .foregroundStyle(palette.secondaryInk)
                            .multilineTextAlignment(.center)
                        }

                        if !findings.isEmpty {
                            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                ForEach(findings) { finding in
                                    HStack(alignment: .top, spacing: VAUSpacing.xs) {
                                        Image(systemName: "circle.fill")
                                            .font(.system(size: 6))
                                            .foregroundStyle(
                                                finding.severity == .blocking ? palette.danger : palette.warning
                                            )
                                            .padding(.top, 6)

                                        Text(finding.detail)
                                            .vauTextStyle(.footnote)
                                            .foregroundStyle(palette.secondaryInk)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(VAUSpacing.sm)
                            .background(
                                palette.elevatedSurface,
                                in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                            )
                        }

                        if !isBlocking, let onContinue {
                            Button(action: onContinue) {
                                Text(L10n.string("security.continue_anyway", language: language))
                                    .vauTextStyle(.headline)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                    .foregroundStyle(palette.onAccent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(
                                        palette.accentBlue,
                                        in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                    )
                            }
                            .buttonStyle(.obsidianPressable)
                        } else if let onRetryCheck {
                            Button(action: onRetryCheck) {
                                Text(L10n.string("common.retry", language: language))
                                    .vauTextStyle(.headline)
                                    .foregroundStyle(palette.accentBlue)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(
                                        palette.subtleBlueFill,
                                        in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                    )
                            }
                            .buttonStyle(.obsidianPressable)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.xl)
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

public struct ProfileConfirmationSheet: View {
    @Environment(\.vauPalette) private var palette
    private let language: AppLanguage
    private let onUpdateNow: () -> Void
    private let onLater: () -> Void

    public init(
        language: AppLanguage,
        onUpdateNow: @escaping () -> Void,
        onLater: @escaping () -> Void
    ) {
        self.language = language
        self.onUpdateNow = onUpdateNow
        self.onLater = onLater
    }

    public var body: some View {
        VStack(spacing: VAUSpacing.lg) {
            gateIcon(
                systemImage: "person.badge.shield.checkmark",
                tone: palette.accentBlue,
                fill: palette.subtleBlueFill
            )

            VStack(spacing: VAUSpacing.xs) {
                Text(L10n.string("profile_confirmation.required_title", language: language))
                    .vauTextStyle(.title)
                    .foregroundStyle(palette.primaryInk)
                    .multilineTextAlignment(.center)

                Text(L10n.string("profile_confirmation.required_message", language: language))
                    .vauTextStyle(.subheadline)
                    .foregroundStyle(palette.secondaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: VAUSpacing.sm) {
                Button(action: onUpdateNow) {
                    Text(L10n.string("profile_confirmation.update_now", language: language))
                        .vauTextStyle(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(
                            palette.accentBlue,
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                }
                .buttonStyle(.obsidianPressable)

                Button(action: onLater) {
                    Text(L10n.string("profile_confirmation.later", language: language))
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.secondaryInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, VAUSpacing.xs)
                }
                .buttonStyle(.obsidianPressable)
            }
        }
        .padding(VAUSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.canvas)
    }
}

private func gateIcon(systemImage: String, tone: Color, fill: Color) -> some View {
    ZStack {
        Circle()
            .fill(fill)
        Circle()
            .strokeBorder(tone.opacity(0.26), lineWidth: VAURadius.hairline)
        Image(systemName: systemImage)
            .font(VAUType.title)
            .foregroundStyle(tone)
    }
    .frame(width: 56, height: 56)
    .accessibilityHidden(true)
}
