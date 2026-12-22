import Observation
import SwiftUI
import VAUCore
import VAUDesignSystem

nonisolated public enum PortalDownloadState: Equatable, Sendable {
    case idle
    case downloading(fileName: String, progress: Double?)
    case completed(fileName: String)
    case failed(message: String)
}

nonisolated public enum PortalSecurityState: Equatable, Sendable {
    case allowed
    case blocked(reason: String)
}

@Observable
public final class ExternalPortalState {
    public var currentURL: URL?
    public var pageTitle: String?
    public var isLoading: Bool = false
    public var estimatedProgress: Double = 0.0
    public var reloadCounter: Int = 0
    public var reauthenticateCounter: Int = 0
    public var showsSSOPasswordPrompt: Bool = false
    public var ssoPromptError: String?
    public var downloadState: PortalDownloadState = .idle
    public var securityState: PortalSecurityState = .allowed
    public var lastSubmittedSSOPassword: String?

    public init(initialURL: URL? = nil) {
        self.currentURL = initialURL
    }

    public func requestReload() {
        reloadCounter += 1
    }

    public func requestReauthenticate() {
        reauthenticateCounter += 1
    }

    public func presentSSOPasswordPrompt(error: String? = nil) {
        ssoPromptError = error
        showsSSOPasswordPrompt = true
    }

    public func submitSSOPassword(_ password: String) {
        lastSubmittedSSOPassword = password
        ssoPromptError = nil
        showsSSOPasswordPrompt = false
    }

    public func markSecurityBlocked(_ reason: String) {
        securityState = .blocked(reason: reason)
        isLoading = false
    }

    public func clearDownloadBanner() {
        downloadState = .idle
    }
}

public struct ExternalPortalFallbackView: View {
    @Environment(\.vauPalette) private var palette
    private let url: URL
    private let language: AppLanguage
    private let onOpenInSafari: () -> Void

    public init(url: URL, language: AppLanguage = .vi, onOpenInSafari: @escaping () -> Void = {}) {
        self.url = url
        self.language = language
        self.onOpenInSafari = onOpenInSafari
    }

    public var body: some View {
        VStack(spacing: VAUSpacing.md) {
            Spacer()
            ObsidianCard(padding: VAUSpacing.lg) {
                VStack(spacing: VAUSpacing.sm) {
                    Image(systemName: "safari")
                        .font(.system(size: 32, weight: .regular))
                        .foregroundStyle(palette.accentBlue)
                        .accessibilityHidden(true)

                    Text(url.host ?? url.absoluteString)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)

                    Text(url.absoluteString)
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(3)
                        .multilineTextAlignment(.center)

                    Button(action: onOpenInSafari) {
                        Text(language == .en ? "Open in Safari" : "Mở trong Safari")
                            .vauTextStyle(.subheadline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .foregroundStyle(palette.accentBlue)
                            .padding(.horizontal, VAUSpacing.md)
                            .padding(.vertical, VAUSpacing.xs)
                            .background(palette.subtleBlueFill, in: Capsule())
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.obsidianPressable)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, VAUSpacing.lg)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.canvas)
    }
}

public struct ExternalPortalHostView<WebContent: View>: View {
    @Environment(\.vauPalette) private var palette

    private let destination: WebPortalDestination
    private let environment: AppEnvironment
    private let language: AppLanguage
    @Bindable private var state: ExternalPortalState
    private let onOpenInSafari: (URL) -> Void
    private let onSubmitSSOPassword: ((String) -> Void)?
    private let webContent: (URL, ExternalPortalState) -> WebContent

    @State private var ssoPasswordInput = ""

    public init(
        destination: WebPortalDestination,
        environment: AppEnvironment = .production,
        language: AppLanguage = .vi,
        state: ExternalPortalState = ExternalPortalState(),
        onOpenInSafari: @escaping (URL) -> Void = { _ in },
        onSubmitSSOPassword: ((String) -> Void)? = nil,
        @ViewBuilder webContent: @escaping (URL, ExternalPortalState) -> WebContent
    ) {
        self.destination = destination
        self.environment = environment
        self.language = language
        self.state = state
        self.onOpenInSafari = onOpenInSafari
        self.onSubmitSSOPassword = onSubmitSSOPassword
        self.webContent = webContent
    }

    public var body: some View {
        let resolvedURL = destination.resolvedURL(using: environment)

        ZStack(alignment: .top) {
            palette.canvas.ignoresSafeArea()

            if case let .blocked(reason) = state.securityState {
                securityBlockedView(reason: reason, url: resolvedURL)
            } else if let resolvedURL {
                webContent(resolvedURL, state)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VAUEmptyStateView(
                    systemImage: "link.badge.plus",
                    title: L10n.string("common.invalid_link", language: language)
                )
            }

            if state.isLoading {
                GeometryReader { proxy in
                    let fraction = max(0.08, min(1.0, state.estimatedProgress))
                    Rectangle()
                        .fill(palette.accentBlue)
                        .frame(width: proxy.size.width * fraction, height: 2.5)
                        .animation(.easeOut(duration: 0.18), value: state.estimatedProgress)
                }
                .frame(height: 2.5)
                .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            downloadToastOverlay(safariURL: state.currentURL ?? resolvedURL)
        }
        .navigationTitle(state.pageTitle ?? destinationTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    state.requestReload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel(L10n.string("webview.reload", language: language))

                if destination.requiresKeycloakAutoLogin {
                    Button {
                        state.requestReauthenticate()
                    } label: {
                        Image(systemName: "person.badge.key")
                    }
                    .accessibilityLabel(L10n.string("webview.sign_in_again", language: language))
                }

                if let openURL = state.currentURL ?? resolvedURL {
                    Button {
                        onOpenInSafari(openURL)
                    } label: {
                        Image(systemName: "safari")
                    }
                    .accessibilityLabel(language == .en ? "Open in Safari" : "Mở trong Safari")
                }
            }
        }
        .sheet(isPresented: $state.showsSSOPasswordPrompt) {
            ssoPasswordSheet
        }
    }

    private func securityBlockedView(reason: String, url: URL?) -> some View {
        VStack(spacing: VAUSpacing.md) {
            Spacer()
            ObsidianCard(
                padding: VAUSpacing.lg,
                cornerRadius: VAURadius.card,
                borderColor: palette.danger.opacity(0.32)
            ) {
                VStack(spacing: VAUSpacing.sm) {
                    Image(systemName: "shield.slash")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(palette.danger)
                        .accessibilityHidden(true)

                    Text(L10n.string("security.blocked_title", language: language))
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .multilineTextAlignment(.center)

                    Text(reason)
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                        .multilineTextAlignment(.center)

                    if let url {
                        Button {
                            onOpenInSafari(url)
                        } label: {
                            Text(language == .en ? "Open in Safari" : "Mở trong Safari")
                                .vauTextStyle(.footnoteMedium)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .foregroundStyle(palette.accentBlue)
                                .padding(.horizontal, VAUSpacing.md)
                                .padding(.vertical, VAUSpacing.xs)
                                .background(palette.subtleBlueFill, in: Capsule())
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.obsidianPressable)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, VAUSpacing.lg)
            Spacer()
        }
    }

    @ViewBuilder
    private func downloadToastOverlay(safariURL: URL?) -> some View {
        switch state.downloadState {
        case .idle:
            EmptyView()

        case let .downloading(fileName, progress):
            ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control, elevated: true) {
                HStack(spacing: VAUSpacing.sm) {
                    ProgressView()
                        .controlSize(.small)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.string("webview.download_started", language: language))
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.primaryInk)
                        Text(fileName)
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer()
                    if let progress {
                        Text("\(Int((min(max(progress, 0), 1) * 100).rounded()))%")
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.accentBlue)
                    }
                }
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.md)

        case let .completed(fileName):
            ObsidianCard(
                padding: VAUSpacing.sm,
                cornerRadius: VAURadius.control,
                elevated: true,
                borderColor: palette.success.opacity(0.32)
            ) {
                HStack(spacing: VAUSpacing.xs) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(palette.success)
                    Text(fileName)
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        state.clearDownloadBanner()
                    } label: {
                        Image(systemName: "xmark")
                            .font(VAUType.footnote)
                            .foregroundStyle(palette.secondaryInk)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.md)

        case let .failed(message):
            ObsidianCard(
                padding: VAUSpacing.sm,
                cornerRadius: VAURadius.control,
                elevated: true,
                borderColor: palette.danger.opacity(0.32)
            ) {
                HStack(spacing: VAUSpacing.xs) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(palette.danger)
                    Text(message.isEmpty ? L10n.string("webview.download_failed", language: language) : message)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(2)
                    Spacer()
                    if let safariURL {
                        Button {
                            onOpenInSafari(safariURL)
                        } label: {
                            Text("Safari")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.accentBlue)
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        state.clearDownloadBanner()
                    } label: {
                        Image(systemName: "xmark")
                            .font(VAUType.footnote)
                            .foregroundStyle(palette.secondaryInk)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.md)
        }
    }

    private var ssoPasswordSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                        Text(L10n.string("webview.sso_password_title", language: language))
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)

                        Text(L10n.string("webview.sso_password_message", language: language))
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)

                        SecureField(
                            L10n.string("auth.login.password_placeholder", language: language),
                            text: $ssoPasswordInput
                        )
                        .vauTextStyle(.body)
                        .padding(.horizontal, VAUSpacing.sm)
                        .padding(.vertical, VAUSpacing.sm)
                        .background(
                            palette.elevatedSurface,
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                        .onSubmit {
                            commitSSOPassword()
                        }

                        if let error = state.ssoPromptError, !error.isEmpty {
                            Text(error)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.danger)
                        }
                    }
                }

                Button {
                    commitSSOPassword()
                } label: {
                    Text(L10n.string("common.confirm", language: language))
                        .vauTextStyle(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, VAUSpacing.sm)
                        .background(
                            palette.accentBlue,
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                }
                .buttonStyle(.obsidianPressable)
                .disabled(ssoPasswordInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer(minLength: 0)
            }
            .padding(VAUSpacing.md)
            .background(palette.canvas)
            .navigationTitle(L10n.string("webview.sign_in_again", language: language))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: language)) {
                        ssoPasswordInput = ""
                        state.showsSSOPasswordPrompt = false
                    }
                }
            }
        }
        .presentationDetents([.height(320)])
        .presentationDragIndicator(.visible)
    }

    private func commitSSOPassword() {
        let trimmed = ssoPasswordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ssoPasswordInput = ""
        state.submitSSOPassword(trimmed)
        onSubmitSSOPassword?(trimmed)
    }

    private var destinationTitle: String {
        switch destination {
        case .lms:
            "VAU LMS"
        case .trainingDays:
            L10n.string("home.utility_training_days", language: language)
        case .examPortal:
            language == .en ? "Exam Portal" : "Cổng thi VAU"
        case .support:
            L10n.string("personal.support", language: language)
        case .voice:
            L10n.string("personal.voice", language: language)
        case .profileConfirmation:
            L10n.string("profile_confirmation.required_title", language: language)
        case .admissionOnboarding:
            language == .en ? "Admission Onboarding" : "Nhập học trực tuyến"
        case .degreeLookup:
            L10n.string("personal.degree_lookup", language: language)
        case .studentServices:
            L10n.string("personal.student_services", language: language)
        case .handbook:
            L10n.string("personal.handbook", language: language)
        case .vrTour:
            L10n.string("admission.vr_tour_title", language: language)
        case .keycloakPasswordReset:
            L10n.string("auth.login.forgot_password", language: language)
        case let .external(title, _):
            title
        }
    }
}

extension ExternalPortalHostView where WebContent == ExternalPortalFallbackView {
    public init(
        destination: WebPortalDestination,
        environment: AppEnvironment = .production,
        language: AppLanguage = .vi,
        state: ExternalPortalState = ExternalPortalState(),
        onOpenInSafari: @escaping (URL) -> Void = { _ in },
        onSubmitSSOPassword: ((String) -> Void)? = nil
    ) {
        self.init(
            destination: destination,
            environment: environment,
            language: language,
            state: state,
            onOpenInSafari: onOpenInSafari,
            onSubmitSSOPassword: onSubmitSSOPassword
        ) { url, _ in
            ExternalPortalFallbackView(
                url: url,
                language: language,
                onOpenInSafari: { onOpenInSafari(url) }
            )
        }
    }
}
