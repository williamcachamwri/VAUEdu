import SwiftUI
import VAUCore
import VAUCrypto
import VAUDesignSystem

nonisolated public enum AdmissionOnboardingLaunchResult: Equatable, Sendable {
    case ready(encryptedCode: String, url: URL)
    case missingEncryptionKey
    case invalidStudentCode
    case ineligible
    case encryptionFailed(String)
}

nonisolated public enum AdmissionOnboardingLauncher: Sendable {
    public static func prepareLaunch(
        studentCode: String,
        platformBridge: (any PlatformBridge)?,
        repository: (any StudentDataRepository)? = nil,
        environment: AppEnvironment = .production
    ) async -> AdmissionOnboardingLaunchResult {
        let trimmed = studentCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "--" else {
            return .invalidStudentCode
        }
        guard let key = await platformBridge?.loadAdmissionEncryptionKey(),
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return .missingEncryptionKey
        }

        let encryptedToken: String
        do {
            encryptedToken = try AdmissionEncryptor.encrypt(studentCode: trimmed, base64Key: key)
        } catch {
            return .encryptionFailed("\(error)")
        }

        if let repository {
            do {
                let eligible = try await repository.verifyAdmissionEligibility(
                    encryptedStudentCode: encryptedToken
                )
                guard eligible else { return .ineligible }
            } catch {
                return .encryptionFailed(error.localizedDescription)
            }
        }

        guard let url = environment.admissionOnboardingURL(encryptedCode: encryptedToken) else {
            return .invalidStudentCode
        }
        return .ready(encryptedCode: encryptedToken, url: url)
    }
}

public struct AdmissionsDirectoryView: View {
    @Environment(\.vauPalette) private var palette

    private let studentCode: String?
    private let language: AppLanguage
    private let platformBridge: (any PlatformBridge)?
    private let repository: (any StudentDataRepository)?
    private let environment: AppEnvironment
    private let onOpenPortal: (WebPortalDestination) -> Void

    @State private var selectedGroup: AdmissionProgramGroup?
    @State private var isLaunchingOnboarding = false
    @State private var showsKeyPromptSheet = false
    @State private var keyInput = ""
    @State private var keyValidationError: String?
    @State private var feedbackBanner: String?
    @State private var feedbackTone: StatusPillTone = .neutral
    @State private var filterHapticTick = 0

    public init(
        studentCode: String? = nil,
        language: AppLanguage = .vi,
        platformBridge: (any PlatformBridge)? = nil,
        repository: (any StudentDataRepository)? = nil,
        environment: AppEnvironment = .production,
        onOpenPortal: @escaping (WebPortalDestination) -> Void = { _ in }
    ) {
        self.studentCode = studentCode
        self.language = language
        self.platformBridge = platformBridge
        self.repository = repository
        self.environment = environment
        self.onOpenPortal = onOpenPortal
    }

    public var body: some View {
        let programs = AdmissionCatalog.programs(in: selectedGroup)

        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.lg) {
                heroCard
                onboardingCard

                if let feedbackBanner {
                    StatusPill(feedbackBanner, tone: feedbackTone)
                        .transition(.opacity)
                }

                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    SectionHeader(
                        language == .en ? "Academic Programs" : "Chương trình đào tạo",
                        subtitle: "\(programs.count)"
                    )
                    programFilterRow

                    LazyVStack(spacing: VAUSpacing.sm) {
                        ForEach(programs) { program in
                            programCard(program)
                        }
                    }
                }

                methodsSection
                coreValuesSection
                contactHotlineCard
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(L10n.string("admission.title", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .vauSensoryFeedback(trigger: filterHapticTick, style: .selection)
        .sheet(isPresented: $showsKeyPromptSheet) {
            admissionKeyConfigurationSheet
        }
    }

    private var heroCard: some View {
        ObsidianCard(padding: VAUSpacing.lg) {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                HStack(spacing: VAUSpacing.sm) {
                    VAUCrestMark()
                        .fill(palette.accentCopper)
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(AdmissionCatalog.contact.schoolName)
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                        Text("\(language == .en ? "School Code" : "Mã trường"): \(AdmissionCatalog.contact.schoolCode)")
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.accentCopper)
                    }
                }

                HStack(spacing: VAUSpacing.sm) {
                    Button {
                        onOpenPortal(.vrTour)
                    } label: {
                        HStack(spacing: VAUSpacing.xs) {
                            Image(systemName: "view.3d")
                                .font(VAUType.footnoteMedium)
                            Text(L10n.string("admission.vr_tour_action", language: language))
                                .vauTextStyle(.subheadline)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .allowsTightening(true)
                        }
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, 11)
                        .background(
                            palette.accentBlue,
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                    }
                    .buttonStyle(.obsidianPressable)

                    Button {
                        Task { await callHotlineOrCopy() }
                    } label: {
                        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        HStack(spacing: VAUSpacing.xs) {
                            Image(systemName: "phone")
                                .font(VAUType.footnoteMedium)
                            Text(L10n.string("admission.call_hotline", language: language))
                                .vauTextStyle(.subheadline)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .allowsTightening(true)
                        }
                        .foregroundStyle(palette.accentCopper)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, 11)
                        .background(palette.subtleCopperFill, in: shape)
                        .overlay {
                            shape.strokeBorder(palette.accentCopper.opacity(0.30), lineWidth: VAURadius.hairline)
                        }
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }
    }

    private var onboardingCard: some View {
        ObsidianCard(
            padding: VAUSpacing.md,
            cornerRadius: VAURadius.card,
            elevated: true,
            borderColor: palette.accentBlue.opacity(0.28)
        ) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(spacing: VAUSpacing.xs) {
                    Image(systemName: "lock.shield")
                        .font(VAUType.subheadline)
                        .foregroundStyle(palette.accentBlue)
                    Text(language == .en ? "Admission Onboarding Portal" : "Cổng nhập học trực tuyến")
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                }

                Text(
                    language == .en
                        ? "Launches authenticated onboarding using AES-256-GCM student code encryption."
                        : "Mở hồ sơ nhập học trực tuyến bằng mã sinh viên mã hóa AES-256-GCM."
                )
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)

                Button {
                    Task { await launchAdmissionOnboarding() }
                } label: {
                    HStack(spacing: VAUSpacing.xs) {
                        if isLaunchingOnboarding {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.up.right.square")
                                .font(VAUType.footnoteMedium)
                        }
                        Text(language == .en ? "Open Onboarding" : "Mở cổng nhập học")
                            .vauTextStyle(.subheadline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .allowsTightening(true)
                    }
                    .foregroundStyle(palette.accentBlue)
                    .padding(.horizontal, VAUSpacing.md)
                    .padding(.vertical, VAUSpacing.xs)
                    .background(palette.subtleBlueFill, in: Capsule())
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.obsidianPressable)
                .disabled(isLaunchingOnboarding)
            }
        }
    }

    private var programFilterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: VAUSpacing.xs) {
                filterChip(
                    title: L10n.string("common.all", language: language),
                    selected: selectedGroup == nil
                ) {
                    selectedGroup = nil
                }
                ForEach(AdmissionProgramGroup.allCases, id: \.self) { group in
                    filterChip(
                        title: groupTitle(group),
                        selected: selectedGroup == group
                    ) {
                        selectedGroup = group
                    }
                }
            }
        }
    }

    private func filterChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        let shape = Capsule()
        return Button {
            filterHapticTick += 1
            action()
        } label: {
            Text(title)
                .vauTextStyle(.footnoteMedium)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .allowsTightening(true)
                .foregroundStyle(selected ? palette.accentBlue : palette.secondaryInk)
                .padding(.horizontal, VAUSpacing.sm)
                .padding(.vertical, 7)
                .background(selected ? palette.subtleBlueFill : palette.surface, in: shape)
                .overlay {
                    shape.strokeBorder(
                        selected ? palette.accentBlue.opacity(0.32) : palette.hairline,
                        lineWidth: VAURadius.hairline
                    )
                }
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.obsidianPressable)
    }

    private func programCard(_ program: AdmissionProgram) -> some View {
        let title = L10n.string(program.titleKey, language: language)
        let subtitle = L10n.string(program.subtitleKey, language: language)

        return Button {
            onOpenPortal(.external(title: title, url: program.detailURL))
        } label: {
            ObsidianCard(padding: VAUSpacing.md) {
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    HStack(spacing: VAUSpacing.xs) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: VAUSpacing.xs) {
                                StatusPill(program.code, tone: .blue, compact: true)
                                StatusPill(program.degreeLevel, tone: .neutral, compact: true)
                                if program.isFeatured {
                                    StatusPill(
                                        language == .en ? "Featured" : "Nổi bật",
                                        tone: .copper,
                                        compact: true
                                    )
                                }
                            }
                        }
                        Image(systemName: "arrow.up.right")
                            .font(VAUType.footnote)
                            .foregroundStyle(palette.tertiaryInk)
                    }

                    Text(title)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(subtitle)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .buttonStyle(.obsidianPressable)
    }

    private var methodsSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(L10n.string("admission.methods_title", language: language))

            ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                VStack(spacing: 0) {
                    ForEach(Array(AdmissionCatalog.methods.enumerated()), id: \.element.id) { index, method in
                        if index > 0 {
                            ObsidianDivider(inset: VAUSpacing.md)
                        }
                        HStack(alignment: .top, spacing: VAUSpacing.sm) {
                            Text(String(format: "%02d", method.order))
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.accentCopper)
                                .frame(width: 24, alignment: .leading)

                            Text(L10n.string(method.titleKey, language: language))
                                .vauTextStyle(.subheadline)
                                .foregroundStyle(palette.primaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, VAUSpacing.md)
                        .padding(.vertical, VAUSpacing.sm)
                    }
                }
            }
        }
    }

    private var coreValuesSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(L10n.string("admission.core_values_title", language: language))

            VStack(spacing: VAUSpacing.xs) {
                ForEach(AdmissionCatalog.coreValues) { value in
                    ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control) {
                        HStack(alignment: .top, spacing: VAUSpacing.sm) {
                            Image(systemName: value.symbolName)
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(palette.accentCopper)
                                .frame(width: 24, height: 24, alignment: .center)
                                .padding(.top, 1)
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.string(value.titleKey, language: language))
                                    .vauTextStyle(.subheadline)
                                    .foregroundStyle(palette.primaryInk)
                                Text(L10n.string(value.subtitleKey, language: language))
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private var contactHotlineCard: some View {
        let contact = AdmissionCatalog.contact
        return VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(L10n.string("admission.contact_title", language: language))

            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    HStack(spacing: VAUSpacing.xs) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(contact.hotlineDisplay)
                                .vauTextStyle(.metricLarge)
                                .foregroundStyle(palette.primaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                            Text(contact.email)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Button {
                            Task { await callHotlineOrCopy() }
                        } label: {
                            StatusPill(
                                L10n.string("admission.call_hotline", language: language),
                                tone: .blue,
                                systemImage: "phone.fill"
                            )
                        }
                        .buttonStyle(.obsidianPressable)
                    }

                    ObsidianDivider()

                    Label(contact.address, systemImage: "mappin.and.ellipse")
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }
            }
        }
    }

    private var admissionKeyConfigurationSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                        Text(
                            language == .en
                                ? "Configure Admission Encryption Key"
                                : "Cấu hình khóa mã hóa nhập học"
                        )
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)

                        Text(
                            language == .en
                                ? "Enter the 32-byte Base64 AES-256-GCM key to store securely in Keychain."
                                : "Nhập khóa AES-256-GCM dạng Base64 (32 byte) để lưu an toàn trong Keychain."
                        )
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)

                        SecureField("Base64 key", text: $keyInput)
                            .vauTextStyle(.code)
                            .padding(.horizontal, VAUSpacing.sm)
                            .padding(.vertical, VAUSpacing.sm)
                            .background(
                                palette.elevatedSurface,
                                in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                            )
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                            .autocorrectionDisabled()

                        if let keyValidationError {
                            Text(keyValidationError)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.danger)
                        }
                    }
                }

                Button {
                    Task { await saveEncryptionKeyAndRetry() }
                } label: {
                    Text(L10n.string("common.save", language: language))
                        .vauTextStyle(.headline)
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, VAUSpacing.sm)
                        .background(
                            palette.accentBlue,
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                }
                .buttonStyle(.obsidianPressable)

                Spacer(minLength: 0)
            }
            .padding(VAUSpacing.md)
            .background(palette.canvas)
            .navigationTitle("AES-256-GCM")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: language)) {
                        showsKeyPromptSheet = false
                    }
                }
            }
        }
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
    }

    private func callHotlineOrCopy() async {
        let contact = AdmissionCatalog.contact
        if let telURL = contact.telURL,
           let opened = await platformBridge?.openExternalURL(telURL),
           opened {
            return
        }
        await platformBridge?.copyToClipboard(contact.hotlineDisplay)
        await platformBridge?.triggerHaptic(.lightImpact)
        feedbackTone = .success
        feedbackBanner = "\(L10n.string("common.copied", language: language)): \(contact.hotlineDisplay)"
    }

    private func launchAdmissionOnboarding() async {
        guard !isLaunchingOnboarding else { return }
        isLaunchingOnboarding = true
        defer { isLaunchingOnboarding = false }

        let result = await AdmissionOnboardingLauncher.prepareLaunch(
            studentCode: studentCode ?? "",
            platformBridge: platformBridge,
            repository: repository,
            environment: environment
        )

        switch result {
        case let .ready(encryptedCode, _):
            feedbackBanner = nil
            onOpenPortal(.admissionOnboarding(encryptedCode: encryptedCode))

        case .missingEncryptionKey:
            keyInput = ""
            keyValidationError = nil
            showsKeyPromptSheet = true

        case .invalidStudentCode:
            feedbackTone = .warning
            feedbackBanner = language == .en
                ? "Sign in with a valid student ID to open Admission Onboarding."
                : "Cần mã số sinh viên hợp lệ để mở cổng nhập học."

        case .ineligible:
            feedbackTone = .warning
            feedbackBanner = language == .en
                ? "Admission onboarding is not currently active for this student ID."
                : "Tài khoản hiện không thuộc đợt nhập học trực tuyến."

        case let .encryptionFailed(detail):
            feedbackTone = .danger
            feedbackBanner = detail
        }
    }

    private func saveEncryptionKeyAndRetry() async {
        let trimmed = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try AdmissionEncryptor.decodeKey(trimmed)
            try await platformBridge?.saveAdmissionEncryptionKey(trimmed)
            keyValidationError = nil
            showsKeyPromptSheet = false
            await launchAdmissionOnboarding()
        } catch {
            keyValidationError = language == .en
                ? "Key must decode to exactly 32 bytes (AES-256)."
                : "Khóa phải giải mã đúng 32 byte (AES-256)."
        }
    }

    private func groupTitle(_ group: AdmissionProgramGroup) -> String {
        switch group {
        case .undergraduate: L10n.string("admission.group_undergraduate", language: language)
        case .postgraduate: L10n.string("admission.group_postgraduate", language: language)
        case .other: L10n.string("admission.group_other", language: language)
        case .pilot: L10n.string("admission.group_pilot", language: language)
        }
    }
}
