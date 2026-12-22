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
    @State private var signInFeedbackCount: Int = 0

    private let sessionStore: AppSessionStore

    private let animateEntrance: Bool
    public init(sessionStore: AppSessionStore, animateEntrance: Bool = true) {
        self.animateEntrance = animateEntrance
        self._appeared = State(initialValue: !animateEntrance)
        self.sessionStore = sessionStore
    }

    public var body: some View {
        GeometryReader { proxy in
            let height = min(172, max(76, proxy.size.height * 0.18))
            ScrollView {
                VStack(spacing: 0) {
                    HStack {
                        VAUSchoolLogo(height: 29)
                        Spacer()
                        OnboardingLanguagePill(language: sessionStore.language) { language in
                            Task { await sessionStore.setLanguage(language) }
                        }
                    }
                    .padding(.horizontal, 22).padding(.top, 12)
                    .frame(maxWidth: 560)

                    DepartureArtwork(departing: sessionStore.isAuthenticating, animateEntrance: animateEntrance)
                        .frame(maxWidth: 480)
                        .frame(height: focusedField == nil ? height : 12)
                        .opacity(focusedField == nil ? 1 : 0)
                        .animation(reduceMotion ? nil : .smooth(duration: 0.38), value: focusedField == nil)

                    VStack(spacing: 10) {
                        brandHeader.padding(.bottom, 10)
                        VStack(spacing: 10) {
                            credentialCard
                            optionsRow
                        }
                        .rotation3DEffect(.degrees(sessionStore.isAuthenticating && !reduceMotion ? -12 : 0),
                                          axis: (1, 0, 0), anchor: .bottom, perspective: 0.5)
                        .opacity(sessionStore.isAuthenticating ? 0.56 : 1)
                        .disabled(sessionStore.isAuthenticating)
                        .animation(reduceMotion ? nil : .smooth(duration: 0.38), value: sessionStore.isAuthenticating)
                        if let errorMessage = sessionStore.authErrorMessage {
                            errorNotice(errorMessage)
                        }
                        primaryActions
                        demoEntryButton
                        helpFooter
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 14)
                    .frame(maxWidth: 484)
                    .offset(y: appeared || reduceMotion ? 0 : 32)
                    .opacity(appeared || reduceMotion ? 1 : 0)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.54), value: appeared)
                }
                .frame(maxWidth: .infinity)
            }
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
        .vauSensoryFeedback(trigger: signInFeedbackCount, style: .lightImpact)
    }

    private var brandHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(sessionStore.localized("auth.login.title"))
                .vauTextStyle(.display)
                .foregroundStyle(palette.primaryInk)
            Text(sessionStore.localized("auth.login.subtitle"))
                .vauTextStyle(.subheadline)
                .foregroundStyle(palette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var credentialCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                fieldIcon("person", for: .username)
                usernameField
            }
            .frame(minHeight: 60)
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
            .frame(minHeight: 60)
        }
        .padding(.leading, 18).padding(.trailing, 10)
        .background(palette.surface, in: .rect(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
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
            .toggleStyle(RememberAccountStyle())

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
            Button(action: submitCredentials) {
                HStack(spacing: 10) {
                    if sessionStore.isAuthenticating {
                        if reduceMotion {
                            ProgressView().controlSize(.small)
                        } else {
                            DepartureIndicator()
                        }
                    } else {
                        Image(systemName: "airplane.departure").font(.headline)
                        Text(sessionStore.localized("auth.login.submit"))
                            .font(.headline)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(palette.onAccent)
                .background(palette.accentBlue, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.obsidianPressable)
            .accessibilityLabel(sessionStore.localized("auth.login.submit"))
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
                    .frame(minHeight: 34)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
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
        guard !sessionStore.isAuthenticating else { return }
        focusedField = nil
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

private struct DepartureIndicator: View {
    @State private var airborne = false

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().frame(height: 1.5)
                    .scaleEffect(x: airborne ? 1 : 0, anchor: .leading)
                    .opacity(airborne ? 0 : 0.8)
                Image(systemName: "airplane")
                    .font(.title3)
                    .rotationEffect(.degrees(airborne ? -14 : 0))
                    .offset(x: airborne ? proxy.size.width - 22 : 0, y: airborne ? -7 : 5)
            }
            .frame(maxHeight: .infinity)
            .onAppear {
                withAnimation(.easeInOut(duration: 1.25).repeatForever(autoreverses: false)) {
                    airborne = true
                }
            }
        }
        .frame(height: 36)
        .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .leading, endPoint: .trailing))
        .accessibilityHidden(true)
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
