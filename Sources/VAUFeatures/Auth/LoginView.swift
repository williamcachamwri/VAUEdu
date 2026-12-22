import SwiftUI
import VAUCore
import VAUDesignSystem

public struct LoginView: View {
    public enum HelpTopic: String, CaseIterable, Identifiable, Sendable {
        case guide
        case faq
        case hotline
        case about

        public var id: String { rawValue }

        public var titleKey: String {
            switch self {
            case .guide: "auth.login.guide"
            case .faq: "auth.login.faq"
            case .hotline: "auth.login.hotline"
            case .about: "auth.login.about"
            }
        }

        public var systemImage: String {
            switch self {
            case .guide: "book.pages"
            case .faq: "questionmark.circle"
            case .hotline: "phone"
            case .about: "building.columns"
            }
        }
    }

    private enum FocusedField: Hashable {
        case username
        case password
    }

    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedField: FocusedField?
    @State private var appeared = false
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var rememberMe: Bool = true
    @State private var isPasswordVisible: Bool = false
    @State private var activeHelpTopic: HelpTopic?
    @State private var pull: CGFloat = 0
    @State private var submitting = false

    private let sessionStore: AppSessionStore
    private let animateEntrance: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    public init(sessionStore: AppSessionStore, animateEntrance: Bool = true) {
        self._appeared = State(initialValue: !animateEntrance)
        self.sessionStore = sessionStore
        self.animateEntrance = animateEntrance
    }

    public var body: some View {
        GeometryReader { proxy in
            let chartHeight = min(285, max(156, proxy.size.height - 508))
            let collapsed = focusedField != nil && !submitting
            let visible = appeared || reduceMotion
            let boarding = (submitting || sessionStore.isAuthenticating || sessionStore.sessionState.isAuthenticated) && !reduceMotion
            ScrollView {
                VStack(spacing: 0) {
                    HStack {
                        VAUSchoolLogo(height: 29)
                        Spacer()
                        OnboardingLanguagePill(language: sessionStore.language) { language in
                            Task { await sessionStore.setLanguage(language) }
                        }
                    }
                    .padding(.horizontal, 24)
                    .frame(maxWidth: 484)
                    .frame(height: 66)

                    LoginTicket(pull: $pull, detached: boarding, loading: sessionStore.localized("common.loading"),
                                submit: submitCredentials) {
                        LoginFlightMap(departing: boarding, animateEntrance: animateEntrance,
                                       pull: reduceMotion ? 0 : abs(pull))
                            .frame(height: chartHeight)
                            .frame(height: collapsed ? 0 : chartHeight, alignment: .bottom)
                            .clipped()
                            .accessibilityHidden(collapsed)
                            .animation(reduceMotion ? nil : .smooth(duration: 0.36), value: collapsed)
                    } fields: {
                        VStack(spacing: 10) {
                            LoginRoute(destination: sessionStore.localized("brand.short_name"))
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(sessionStore.localized("auth.login.title"))
                                .accessibilityHint(sessionStore.localized("auth.login.subtitle"))
                                .accessibilityAddTraits(.isHeader)
                            credentialCard
                            optionsRow
                            if let errorMessage = sessionStore.authErrorMessage {
                                errorNotice(errorMessage)
                            }
                        }
                        .disabled(submitting || sessionStore.isAuthenticating)
                    } actions: {
                        primaryActions
                    }
                    .compositingGroup()
                    .shadow(color: .black.opacity(palette.isDark ? 0.25 : 0.09), radius: 18, y: 6)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: 484)
                    .offset(y: visible ? 0 : 42)
                    .opacity(visible ? 1 : 0)
                    .animation(reduceMotion ? nil : .spring(duration: 0.85, bounce: 0.12).delay(0.14), value: visible)

                    helpFooter
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                        .frame(maxWidth: 484)
                        .opacity(visible ? 1 : 0)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.4).delay(0.52), value: visible)
                }
                .frame(maxWidth: .infinity)
            }
            .scrollClipDisabled()
        }
        .background(palette.canvas.ignoresSafeArea())
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            appeared = true
            if username.isEmpty, let remembered = sessionStore.rememberedUsername {
                username = remembered
            }
            rememberMe = sessionStore.rememberMe || sessionStore.rememberedUsername == nil
        }
        .sheet(item: $activeHelpTopic) { topic in
            LoginHelpSheet(
                initialTopic: topic,
                language: sessionStore.language,
                platformBridge: sessionStore.platformBridge
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private var credentialCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                fieldIcon("person", for: .username)
                usernameField
            }
            .frame(minHeight: 56)
            Divider().padding(.leading, 38)
            HStack(spacing: 14) {
                fieldIcon("lock", for: .password)
                passwordField
                Button {
                    isPasswordVisible.toggle()
                } label: {
                    Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                        .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                        .foregroundStyle(palette.secondaryInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(sessionStore.localized(isPasswordVisible ? "auth.login.hide" : "auth.login.show"))
            }
            .frame(minHeight: 56)
        }
        .padding(.leading, 18).padding(.trailing, 10)
        .background(palette.canvas.opacity(0.66), in: .rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(focusedField == nil ? palette.hairline : palette.accentBlue, lineWidth: 1)
        }
        .animation(reduceMotion ? nil : .snappy, value: focusedField)
    }

    private func fieldIcon(_ symbol: String, for field: FocusedField) -> some View {
        Image(systemName: focusedField == field ? symbol + ".fill" : symbol)
            .font(.body.weight(.medium))
            .foregroundStyle(focusedField == field ? palette.accentBlue : palette.secondaryInk)
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            .frame(width: 24)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var usernameField: some View {
        let field = TextField(
            sessionStore.localized("auth.login.username_label"),
            text: $username
        )
        .focused($focusedField, equals: .username)
        .textFieldStyle(.plain)
        .vauTextStyle(.body)
        .foregroundStyle(palette.primaryInk)
        .autocorrectionDisabled()
        .onSubmit {
            focusedField = .password
        }
        .onChange(of: username) { _, _ in
            if sessionStore.authErrorMessage != nil {
                sessionStore.clearAuthError()
            }
        }

        #if os(iOS)
        field
            .textInputAutocapitalization(.never)
            .textContentType(.username)
            .submitLabel(.next)
        #else
        field
        #endif
    }

    @ViewBuilder
    private var passwordField: some View {
        Group {
            if isPasswordVisible {
                TextField(
                    sessionStore.localized("auth.login.password_label"),
                    text: $password
                )
            } else {
                SecureField(
                    sessionStore.localized("auth.login.password_label"),
                    text: $password
                )
            }
        }
        .focused($focusedField, equals: .password)
        .textFieldStyle(.plain)
        .vauTextStyle(.body)
        .foregroundStyle(palette.primaryInk)
        .autocorrectionDisabled()
        .onChange(of: password) { _, _ in
            if sessionStore.authErrorMessage != nil {
                sessionStore.clearAuthError()
            }
        }
        .onSubmit {
            submitCredentials()
        }
        #if os(iOS)
        .textInputAutocapitalization(.never)
        .textContentType(.password)
        .submitLabel(.go)
        #endif
    }

    private var optionsRow: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            Toggle(isOn: $rememberMe) {
                Text(sessionStore.localized("auth.login.remember_me"))
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .allowsTightening(true)
            }
            .tint(palette.accentBlue)
            .toggleStyle(RememberAccountStyle())

            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }

            Button {
                Task {
                    _ = await sessionStore.platformBridge.openExternalURL(
                        sessionStore.environment.keycloakResetPasswordURL
                    )
                }
            } label: {
                Text(sessionStore.localized("auth.login.forgot_password"))
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.accentBlue)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .allowsTightening(true)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(.obsidianPressable)
        }
    }

    private func errorNotice(_ message: String) -> some View {
        ObsidianCard(
            padding: VAUSpacing.sm,
            cornerRadius: VAURadius.control,
            elevated: true,
            borderColor: palette.danger.opacity(palette.isDark ? 0.35 : 0.25)
        ) {
            HStack(alignment: .top, spacing: VAUSpacing.xs) {
                Image(systemName: "exclamationmark.circle")
                    .font(VAUType.subheadline)
                    .foregroundStyle(palette.danger)
                Text(message)
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var primaryActions: some View {
        VStack(spacing: VAUSpacing.sm) {
            HStack(spacing: 18) {
                if !dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 4) {
                        LoginBars().foregroundStyle(palette.primaryInk)
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.left.and.right")
                            Text(sessionStore.language == .vi ? "Kéo để xé" : "Slide to tear")
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: 76)
                    }
                    .accessibilityHidden(true)
                }
                Button(action: submitCredentials) {
                    HStack(spacing: 9) {
                        if sessionStore.isAuthenticating && reduceMotion {
                            ProgressView().controlSize(.small).tint(palette.surface)
                            Text(sessionStore.localized("common.loading"))
                        } else {
                            Image(systemName: "airplane.departure")
                            Text(sessionStore.localized("auth.login.submit"))
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .foregroundStyle(palette.surface)
                    .background(palette.primaryInk, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(sessionStore.localized(sessionStore.isAuthenticating ? "common.loading" : "auth.login.submit"))
                .accessibilityHint(sessionStore.language == .vi
                    ? "Chạm hoặc kéo ngang cuống vé để đăng nhập."
                    : "Tap or drag the ticket stub sideways to sign in.")
                .disabled(submitting || sessionStore.isAuthenticating)
            }

            if sessionStore.canUseBiometricSignIn {
                Button {
                    signIn(biometric: true)
                } label: {
                    HStack(spacing: VAUSpacing.xs) {
                        Image(systemName: "faceid")
                            .font(VAUType.headline)
                        Text(sessionStore.localized("auth.login.face_id"))
                            .vauTextStyle(.bodyMedium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                            .allowsTightening(true)
                    }
                    .foregroundStyle(palette.primaryInk)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 34)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(submitting || sessionStore.isAuthenticating)
            }
        }
    }

    private var helpFooter: some View {
        HStack(spacing: VAUSpacing.xxs) {
            ForEach(HelpTopic.allCases) { topic in
                Button {
                    activeHelpTopic = topic
                } label: {
                    Text(sessionStore.localized(topic.titleKey))
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                        .allowsTightening(true)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, VAUSpacing.xs)
                }
                .buttonStyle(.obsidianPressable)
            }
        }
        .padding(.top, VAUSpacing.sm)
    }

    private func submitCredentials() {
        signIn(biometric: false)
    }

    private func signIn(biometric: Bool) {
        guard !submitting, !sessionStore.isAuthenticating else { return }
        let valid = biometric || (!username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty)
        if valid {
            // Latch before dispatch so a drag ending on a button cannot submit twice.
            submitting = true
            focusedField = nil
        }
        Task { [username, password, rememberMe] in
            defer { if valid { submitting = false } }
            if biometric {
                await sessionStore.signInWithBiometrics()
            } else {
                await sessionStore.signInWithCredentials(username: username, password: password, rememberMe: rememberMe)
            }
        }
    }
}

private struct RememberAccountStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.vauPalette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 7) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(configuration.isOn ? palette.accentBlue : palette.secondaryInk)
                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                configuration.label
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

public struct LoginHelpSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTopic: LoginView.HelpTopic
    @State private var copiedHotline = false

    private let language: AppLanguage
    private let platformBridge: any PlatformBridge

    public init(
        initialTopic: LoginView.HelpTopic,
        language: AppLanguage,
        platformBridge: any PlatformBridge
    ) {
        self._selectedTopic = State(initialValue: initialTopic)
        self.language = language
        self.platformBridge = platformBridge
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    FlightSelector(LoginView.HelpTopic.allCases, value: $selectedTopic) { topic in
                        L10n.string(topic.titleKey, language: language)
                    }

                    topicBody
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.md)
            }
            .background(palette.canvas)
            .navigationTitle(L10n.string(selectedTopic.titleKey, language: language))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) {
                        dismiss()
                    }
                }
            }
        }
        .vauSensoryFeedback(trigger: copiedHotline, style: .success)
    }

    @ViewBuilder
    private var topicBody: some View {
        switch selectedTopic {
        case .guide:
            guideContent
        case .faq:
            faqContent
        case .hotline:
            hotlineContent
        case .about:
            aboutContent
        }
    }

    private var guideContent: some View {
        ObsidianCard {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                guideStep(
                    index: "1",
                    text: language == .vi
                        ? "Nhập Mã số sinh viên (MSSV) và mật khẩu cổng đào tạo VAU."
                        : "Enter your VAU Student ID (MSSV) and portal password."
                )
                ObsidianDivider()
                guideStep(
                    index: "2",
                    text: language == .vi
                        ? "Sau lần đăng nhập đầu tiên, bật Face ID trong tab Cá nhân để mở khóa nhanh."
                        : "After signing in once, enable Face ID in the Personal tab for quick biometric unlock."
                )
            }
        }
    }

    private func guideStep(index: String, text: String) -> some View {
        HStack(alignment: .top, spacing: VAUSpacing.sm) {
            Text(index)
                .vauTextStyle(.code)
                .foregroundStyle(palette.accentBlue)
            Text(text)
                .vauTextStyle(.subheadline)
                .foregroundStyle(palette.primaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var faqContent: some View {
        VStack(spacing: VAUSpacing.sm) {
            faqItem(
                question: language == .vi
                    ? "Quên mật khẩu tài khoản sinh viên?"
                    : "Forgot your student password?",
                answer: language == .vi
                    ? "Chọn Quên mật khẩu trên màn hình đăng nhập để đặt lại qua trang SSO chính thức của VAU."
                    : "Tap Forgot Password on the login screen to reset credentials on VAU's official Keycloak SSO portal."
            )
            faqItem(
                question: language == .vi
                    ? "Tài khoản giảng viên có dùng được không?"
                    : "Can staff or lecturer accounts sign in?",
                answer: L10n.string("auth.errors.unsupported_role_message", language: language)
            )
            faqItem(
                question: language == .vi
                    ? "Dữ liệu có xem được khi ngoại tuyến?"
                    : "Does the app work offline?",
                answer: L10n.string("common.stale_data_subtitle", language: language)
            )
        }
    }

    private func faqItem(question: String, answer: String) -> some View {
        ObsidianCard {
            VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                Text(question)
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)
                Text(answer)
                    .vauTextStyle(.subheadline)
                    .foregroundStyle(palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var hotlineContent: some View {
        let contact = AdmissionCatalog.contact
        return ObsidianCard {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                    Text(contact.schoolName)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                    Text(contact.hotlineDisplay)
                        .vauTextStyle(.metricLarge)
                        .foregroundStyle(palette.accentBlue)
                    Text(contact.email)
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                    Text(contact.address)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }

                HStack(spacing: VAUSpacing.sm) {
                    Button {
                        Task {
                            if let url = contact.telURL {
                                let opened = await platformBridge.openExternalURL(url)
                                if !opened {
                                    await platformBridge.copyToClipboard(contact.hotlineDialNumber)
                                    copiedHotline = true
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: VAUSpacing.xxs) {
                            Image(systemName: "phone.fill")
                                .font(VAUType.footnoteMedium)
                            Text(L10n.string("admission.call_hotline", language: language))
                                .vauTextStyle(.footnoteMedium)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            palette.accentBlue,
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                    }
                    .buttonStyle(.obsidianPressable)

                    Button {
                        Task {
                            await platformBridge.copyToClipboard(contact.hotlineDialNumber)
                            copiedHotline = true
                        }
                    } label: {
                        HStack(spacing: VAUSpacing.xxs) {
                            Image(systemName: copiedHotline ? "checkmark" : "doc.on.doc")
                                .font(VAUType.footnoteMedium)
                            Text(
                                copiedHotline
                                    ? L10n.string("common.copied", language: language)
                                    : (language == .vi ? "Sao chép" : "Copy")
                            )
                            .vauTextStyle(.footnoteMedium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        }
                        .foregroundStyle(palette.primaryInk)
                        .padding(.horizontal, VAUSpacing.md)
                        .padding(.vertical, 10)
                        .background(
                            palette.elevatedSurface,
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }
    }

    private var aboutContent: some View {
        let contact = AdmissionCatalog.contact
        let versionLine = L10n.string(
            "common.app_version",
            language: language,
            arguments: [
                "version": platformBridge.appVersionString,
                "build": platformBridge.appBuildNumber,
            ]
        )

        return ObsidianCard {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                VAUSchoolLogo(height: 30)
                ObsidianDivider()
                Text(L10n.string("brand.school_name", language: language))
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)
                Text(contact.address)
                    .vauTextStyle(.subheadline)
                    .foregroundStyle(palette.secondaryInk)
                Text(versionLine)
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(palette.tertiaryInk)
            }
        }
    }
}
