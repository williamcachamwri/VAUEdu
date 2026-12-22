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
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var rememberMe: Bool = true
    @State private var isPasswordVisible: Bool = false
    @State private var activeHelpTopic: HelpTopic?
    @State private var signInFeedbackCount: Int = 0

    private let sessionStore: AppSessionStore

    public init(sessionStore: AppSessionStore) {
        self.sessionStore = sessionStore
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: VAUSpacing.lg) {
                HStack {
                    Spacer()
                    languageSwitcher
                }

                brandHeader

                VStack(spacing: VAUSpacing.md) {
                    credentialCard
                    optionsRow

                    if let errorMessage = sessionStore.authErrorMessage {
                        errorNotice(errorMessage)
                    }

                    primaryActions
                }

                demoEntryButton

                helpFooter
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.top, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.xl)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .background(palette.canvas.ignoresSafeArea())
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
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
        .vauSensoryFeedback(trigger: signInFeedbackCount, style: .lightImpact)
    }

    private var languageSwitcher: some View {
        HStack(spacing: 2) {
            ForEach(AppLanguage.allCases, id: \.self) { option in
                let isSelected = option == sessionStore.language
                Button {
                    Task {
                        await sessionStore.setLanguage(option)
                    }
                } label: {
                    Text(option.rawValue.uppercased())
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(isSelected ? palette.primaryInk : palette.secondaryInk)
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, 5)
                        .background(
                            isSelected ? palette.elevatedSurface : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.surface, in: Capsule())
        .overlay {
            Capsule().strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var brandHeader: some View {
        VStack(spacing: VAUSpacing.sm) {
            VAUSchoolLogo(height: 54)
                .padding(.bottom, VAUSpacing.xxs)

            Text(sessionStore.localized("auth.login.title"))
                .font(.system(.title2, design: .default, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(palette.primaryInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text(sessionStore.localized("auth.login.subtitle"))
                .vauTextStyle(.subheadline)
                .foregroundStyle(palette.secondaryInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, VAUSpacing.sm)
        .padding(.bottom, VAUSpacing.xs)
    }

    private var credentialCard: some View {
        let focusAnimation = VAUAnimation.reduced(VAUAnimation.press, reduceMotion: reduceMotion)
        let cardBorder: Color = focusedField != nil
            ? palette.accentBlue.opacity(palette.isDark ? 0.50 : 0.42)
            : palette.hairline

        return ObsidianCard(padding: 0, cornerRadius: VAURadius.card, borderColor: cardBorder) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                    Text(sessionStore.localized("auth.login.username_label"))
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(focusedField == .username ? palette.accentBlue : palette.secondaryInk)
                        .lineLimit(1)

                    usernameField
                }
                .padding(VAUSpacing.md)

                ObsidianDivider(inset: VAUSpacing.md)

                VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                    Text(sessionStore.localized("auth.login.password_label"))
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(focusedField == .password ? palette.accentBlue : palette.secondaryInk)
                        .lineLimit(1)

                    HStack(spacing: VAUSpacing.xs) {
                        passwordField
                        Button {
                            isPasswordVisible.toggle()
                        } label: {
                            Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                                .font(VAUType.subheadline)
                                .foregroundStyle(palette.secondaryInk)
                                .frame(width: 32, height: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(VAUSpacing.md)
            }
        }
        .animation(focusAnimation, value: focusedField)
    }

    @ViewBuilder
    private var usernameField: some View {
        let field = TextField(
            sessionStore.localized("auth.login.username_placeholder"),
            text: $username
        )
        .focused($focusedField, equals: .username)
        .textFieldStyle(.plain)
        .vauTextStyle(.codeLarge)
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
                    sessionStore.localized("auth.login.password_placeholder"),
                    text: $password
                )
            } else {
                SecureField(
                    sessionStore.localized("auth.login.password_placeholder"),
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
        HStack(spacing: VAUSpacing.xs) {
            Toggle(isOn: $rememberMe) {
                Text(sessionStore.localized("auth.login.remember_me"))
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .allowsTightening(true)
            }
            .tint(palette.accentBlue)
            .fixedSize()

            Spacer(minLength: VAUSpacing.xs)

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
            let buttonShape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)

            Button(action: submitCredentials) {
                HStack(spacing: VAUSpacing.xs) {
                    if sessionStore.isAuthenticating {
                        ProgressView()
                            .tint(Color.white)
                            .controlSize(.small)
                    }
                    Text(sessionStore.localized("auth.login.submit"))
                        .vauTextStyle(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(palette.accentBlue, in: buttonShape)
            }
            .buttonStyle(.obsidianPressable)
            .disabled(sessionStore.isAuthenticating)

            if sessionStore.canUseBiometricSignIn {
                Button {
                    signInFeedbackCount += 1
                    Task {
                        await sessionStore.signInWithBiometrics()
                    }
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
                    .padding(.vertical, 13)
                    .background(palette.surface, in: buttonShape)
                    .overlay {
                        buttonShape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                    }
                }
                .buttonStyle(.obsidianPressable)
                .disabled(sessionStore.isAuthenticating)
            }
        }
    }

    private var demoEntryButton: some View {
        Button {
            signInFeedbackCount += 1
            Task {
                await sessionStore.enterDemoMode()
            }
        } label: {
            Text(sessionStore.localized("auth.login.demo_mode"))
                .vauTextStyle(.subheadline)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.84)
                .frame(maxWidth: .infinity)
                .padding(.vertical, VAUSpacing.xs)
        }
        .buttonStyle(.obsidianPressable)
        .disabled(sessionStore.isAuthenticating)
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
        signInFeedbackCount += 1
        Task {
            await sessionStore.signInWithCredentials(
                username: username,
                password: password,
                rememberMe: rememberMe
            )
        }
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
                    Picker(
                        "",
                        selection: $selectedTopic
                    ) {
                        ForEach(LoginView.HelpTopic.allCases) { topic in
                            Text(L10n.string(topic.titleKey, language: language))
                                .tag(topic)
                        }
                    }
                    .pickerStyle(.segmented)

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
                ObsidianDivider()
                guideStep(
                    index: "3",
                    text: language == .vi
                        ? "Chọn Chế độ Demo nếu bạn muốn xem trước toàn bộ lịch học, bảng điểm và bản đồ 3D mà không cần kết nối."
                        : "Use Demo Mode to explore timetables, grades, and the 3D campus map offline without credentials."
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
                        .foregroundStyle(Color.white)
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
