import Observation
import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking
#if canImport(PhotosUI) && os(iOS)
import PhotosUI
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum StudentServicesTab: String, CaseIterable, Hashable {
    case catalog
    case myApplications
    case lockers

    func title(language: AppLanguage) -> String {
        switch self {
        case .catalog: language == .en ? "Services" : "Danh mục"
        case .myApplications: language == .en ? "My Requests" : "Hồ sơ"
        case .lockers: language == .en ? "Lockers" : "Tủ giấy tờ"
        }
    }
}

@Observable
final class StudentServicesStore {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private let endpoints: NativePortalEndpoints

    private(set) var state: LoadState = .idle
    private(set) var groups: [StudentServiceGroup] = []
    private(set) var applications: [StudentServiceApplication] = []
    private(set) var lockers: [StudentDocumentLocker] = []
    private(set) var profilePrefill: StudentServiceProfilePrefill?
    private(set) var isLoadingApplications = false
    private(set) var applicationsError: String?
    private(set) var isLoadingLockers = false

    var selectedTab: StudentServicesTab = .catalog
    var selectedGroupSlug: String?
    var searchQuery: String = ""

    init(endpoints: NativePortalEndpoints) {
        self.endpoints = endpoints
    }

    var filteredServices: [StudentServiceItem] {
        let base: [StudentServiceItem] = if let slug = selectedGroupSlug {
            groups.first(where: { $0.slug == slug })?.services ?? []
        } else {
            groups.flatMap(\.services)
        }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(trimmed).lowercased()
        return base.filter { srv in
            let hay = RoomCodeNormalizer.foldVietnameseDiacritics("\(srv.name) \(srv.description ?? "") \(srv.code)").lowercased()
            return hay.contains(needle)
        }
    }

    var filteredLockers: [StudentDocumentLocker] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return lockers }
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(trimmed).lowercased()
        return lockers.filter { locker in
            let faculties = locker.facultyNames.joined(separator: " ")
            let hay = RoomCodeNormalizer.foldVietnameseDiacritics("\(locker.name) \(locker.code) \(faculties) \(locker.note ?? "")").lowercased()
            return hay.contains(needle)
        }
    }

    func loadCatalog(language: AppLanguage, force: Bool = false) async {
        if !force, state == .loaded { return }
        if state == .idle { state = .loading }

        async let catalogTask: Result<[StudentServiceGroup], Error> = {
            do {
                return .success(try await endpoints.fetchStudentServiceCatalog(language: language))
            } catch {
                return .failure(error)
            }
        }()
        async let lockersTask = endpoints.fetchStudentDocumentLockers()

        let (catalogResult, fetchedLockers) = await (catalogTask, lockersTask)
        if !fetchedLockers.isEmpty || force {
            lockers = fetchedLockers
        }
        switch catalogResult {
        case let .success(fetchedGroups):
            groups = fetchedGroups
            if selectedGroupSlug == nil, let student = groups.first(where: { $0.slug == "student" }) {
                selectedGroupSlug = student.slug
            }
            state = .loaded
        case let .failure(err):
            state = .failed(err.localizedDescription)
        }
    }

    func loadLockers(force: Bool = false) async {
        if !force, !lockers.isEmpty { return }
        isLoadingLockers = true
        defer { isLoadingLockers = false }
        lockers = await endpoints.fetchStudentDocumentLockers()
    }

    func loadApplications() async {
        isLoadingApplications = true
        applicationsError = nil
        defer { isLoadingApplications = false }
        do {
            applications = try await endpoints.fetchMyServiceApplications()
        } catch {
            applicationsError = error.localizedDescription
        }
    }

    func loadProfilePrefill(force: Bool = false) async -> StudentServiceProfilePrefill? {
        if !force, let cached = profilePrefill { return cached }
        let fetched = await endpoints.fetchStudentServiceProfilePrefill()
        if let fetched {
            profilePrefill = fetched
        }
        return fetched ?? profilePrefill
    }

    func loadFormSchema(for service: StudentServiceItem, language: AppLanguage) async -> StudentServiceFormSchema {
        let bySlug = await endpoints.fetchStudentServiceFormSchema(codeOrSlug: service.slug, language: language)
        if !bySlug.fields.isEmpty || bySlug.guideText != nil || !bySlug.deliveryOptions.isEmpty || service.code == service.slug {
            return bySlug
        }
        return await endpoints.fetchStudentServiceFormSchema(codeOrSlug: service.code, language: language)
    }

    func uploadFile(
        data: Data,
        filename: String,
        mimeType: String,
        purpose: String,
        draftID: String
    ) async throws -> String {
        try await endpoints.uploadStudentServiceFile(
            data: data,
            filename: filename,
            mimeType: mimeType,
            purpose: purpose,
            draftID: draftID
        )
    }

    func submitRequest(
        serviceCode: String,
        profile: StudentServiceProfilePrefill,
        purpose: String?,
        notes: String?,
        payloadJSON: String?,
        requestFileIDs: [String],
        identityProofFileIDs: [String]
    ) async throws -> StudentServiceApplication {
        let created = try await endpoints.submitStudentServiceRequest(
            serviceCode: serviceCode,
            profile: profile,
            purpose: purpose,
            notes: notes,
            payloadJSON: payloadJSON,
            requestFileIDs: requestFileIDs,
            identityProofFileIDs: identityProofFileIDs
        )
        await loadApplications()
        return created
    }

    func loadApplicationDetail(code: String) async throws -> StudentServiceApplication {
        try await endpoints.fetchServiceApplicationDetail(code: code)
    }

    func cancelApplication(code: String, reason: String?) async throws {
        try await endpoints.cancelStudentServiceRequest(code: code, reason: reason)
        await loadApplications()
    }

    func sendMessage(code: String, message: String) async throws -> StudentServiceApplicationMessage {
        try await endpoints.sendStudentServiceMessage(code: code, message: message)
    }

    func fetchPaymentQR(code: String) async throws -> StudentServicePaymentQR {
        try await endpoints.fetchStudentServicePaymentQR(code: code)
    }
}

public struct StudentServicesView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: StudentServicesStore
    private let platformBridge: any PlatformBridge
    private let language: AppLanguage

    @State private var hasAppeared = false
    @State private var selectedService: StudentServiceItem?
    @State private var selectedApplication: StudentServiceApplication?
    @State private var toastMessage: String?
    @State private var hapticTick = 0

    public init(
        environment: AppEnvironment,
        platformBridge: any PlatformBridge,
        language: AppLanguage = .vi
    ) {
        let endpoints = NativePortalEndpoints(
            environment: environment,
            cookieProvider: { scope, force in
                try await platformBridge.acquirePortalCookieHeader(for: scope, forceRefresh: force)
            }
        )
        self._store = State(initialValue: StudentServicesStore(endpoints: endpoints))
        self.platformBridge = platformBridge
        self.language = language
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                    FlightHeading(
                        language == .en ? "Student Services" : "Dịch vụ sinh viên",
                        symbol: "building.columns"
                    )

                    FlightSelector(StudentServicesTab.allCases, value: $store.selectedTab) { tab in
                        tab.title(language: language)
                    }
                    .onChange(of: store.selectedTab) { _, next in
                        hapticTick += 1
                        if next == .myApplications && store.applications.isEmpty {
                            Task { await store.loadApplications() }
                        } else if next == .lockers && store.lockers.isEmpty {
                            Task { await store.loadLockers() }
                        }
                    }

                    if store.selectedTab != .myApplications {
                        inlineSearchField
                    }

                    switch store.selectedTab {
                    case .catalog:
                        catalogContent
                    case .myApplications:
                        myApplicationsContent
                    case .lockers:
                        lockersContent
                    }
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(palette.canvas.ignoresSafeArea())

            if let toastMessage {
                ObsidianCard(
                    padding: VAUSpacing.sm,
                    cornerRadius: VAURadius.pill,
                    elevated: true,
                    borderColor: palette.success.opacity(0.45)
                ) {
                    HStack(spacing: VAUSpacing.xs) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(palette.success)
                        Text(toastMessage)
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, VAUSpacing.xs)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.bottom, VAUSpacing.md)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
        .refreshable {
            await store.loadCatalog(language: language, force: true)
            if store.selectedTab == .myApplications {
                await store.loadApplications()
            } else if store.selectedTab == .lockers {
                await store.loadLockers(force: true)
            }
        }
        .task {
            await store.loadCatalog(language: language)
            hasAppeared = true
        }
        .sheet(item: $selectedService) { service in
            StudentServiceDetailSheet(
                service: service,
                store: store,
                platformBridge: platformBridge,
                language: language,
                onSubmitted: { created in
                    store.selectedTab = .myApplications
                    showToast(
                        language == .en
                            ? "Submitted request \(created.code)"
                            : "Đã nộp hồ sơ \(created.code) thành công"
                    )
                }
            )
        }
        .sheet(item: $selectedApplication) { app in
            StudentServiceApplicationDetailSheet(
                initialApplication: app,
                store: store,
                platformBridge: platformBridge,
                language: language,
                onToast: { msg in showToast(msg) }
            )
        }
    }

    private var inlineSearchField: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return HStack(spacing: VAUSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .font(VAUType.footnote)
                .foregroundStyle(palette.tertiaryInk)
            TextField(
                store.selectedTab == .lockers
                    ? (language == .en ? "Search faculty or locker..." : "Tìm khoa hoặc vị trí tủ giấy tờ...")
                    : (language == .en ? "Search procedures..." : "Tìm thủ tục, giấy xác nhận..."),
                text: $store.searchQuery
            )
            .vauTextStyle(.callout)
            .foregroundStyle(palette.primaryInk)
            .autocorrectionDisabled()
            if !store.searchQuery.isEmpty {
                Button {
                    store.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(VAUType.footnote)
                        .foregroundStyle(palette.tertiaryInk)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, VAUSpacing.sm)
        .padding(.vertical, 10)
        .background(palette.elevatedSurface, in: shape)
        .overlay { shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline) }
    }

    // MARK: - Tab 1: Service Catalog

    @ViewBuilder
    private var catalogContent: some View {
        switch store.state {
        case .idle, .loading:
            VStack(spacing: VAUSpacing.sm) {
                ForEach(0..<4, id: \.self) { _ in
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            VAUSkeletonBlock(width: 190, height: 18)
                            VAUSkeletonBlock(height: 13)
                        }
                    }
                }
            }
        case let .failed(msg):
            VAUErrorRetryView(
                title: L10n.string("common.error", language: language),
                message: msg,
                retryTitle: L10n.string("common.retry", language: language)
            ) {
                Task { await store.loadCatalog(language: language, force: true) }
            }
        case .loaded:
            if !store.groups.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: VAUSpacing.xs) {
                        FlightFilter(
                            language == .en ? "All" : "Tất cả",
                            selected: store.selectedGroupSlug == nil
                        ) {
                            hapticTick += 1
                            store.selectedGroupSlug = nil
                        }
                        ForEach(store.groups) { group in
                            FlightFilter(
                                "\(group.name) (\(group.services.count))",
                                selected: store.selectedGroupSlug == group.slug
                            ) {
                                hapticTick += 1
                                store.selectedGroupSlug = group.slug
                            }
                        }
                    }
                }
            }

            let items = store.filteredServices
            if items.isEmpty {
                VAUEmptyStateView(
                    systemImage: "doc.text.magnifyingglass",
                    title: L10n.string("common.no_data", language: language)
                )
            } else {
                LazyVStack(spacing: VAUSpacing.sm) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, service in
                        Button {
                            hapticTick += 1
                            selectedService = service
                        } label: {
                            serviceCard(service)
                        }
                        .buttonStyle(.obsidianPressable)
                        .vauEntrance(visible: hasAppeared, index: min(idx, 6))
                    }
                }
            }
        }
    }

    // MARK: - Tab 2: My Applications

    @ViewBuilder
    private var myApplicationsContent: some View {
        if store.isLoadingApplications {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.vertical, VAUSpacing.xl)
        } else if let err = store.applicationsError {
            VAUErrorRetryView(
                title: L10n.string("common.error", language: language),
                message: err,
                retryTitle: L10n.string("common.retry", language: language)
            ) {
                Task { await store.loadApplications() }
            }
        } else if store.applications.isEmpty {
            VAUEmptyStateView(
                systemImage: "tray",
                title: language == .en ? "No submitted requests" : "Chưa có hồ sơ đã nộp",
                message: language == .en
                    ? "Your submitted service applications will be tracked here."
                    : "Các hồ sơ dịch vụ công bạn đã gửi sẽ hiển thị tiến độ xử lý tại đây."
            )
        } else {
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(Array(store.applications.enumerated()), id: \.element.id) { idx, app in
                    Button {
                        hapticTick += 1
                        selectedApplication = app
                    } label: {
                        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                HStack(alignment: .top, spacing: VAUSpacing.xs) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(app.serviceName)
                                            .vauTextStyle(.bodyMedium)
                                            .foregroundStyle(palette.primaryInk)
                                            .multilineTextAlignment(.leading)
                                        Text(app.code)
                                            .vauTextStyle(.code)
                                            .foregroundStyle(palette.accentBlue)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    StatusPill(
                                        StudentServicesPresentation.statusLabel(app.status, language: language),
                                        tone: StudentServicesPresentation.applicationTone(app.status),
                                        compact: true
                                    )
                                }

                                HStack(spacing: VAUSpacing.xs) {
                                    if let created = app.createdAt {
                                        Label(
                                            created.formatted(date: .abbreviated, time: .shortened),
                                            systemImage: "clock"
                                        )
                                        .vauTextStyle(.timestamp)
                                        .foregroundStyle(palette.secondaryInk)
                                    }
                                    Spacer(minLength: 4)
                                    if app.paymentRequired || app.feeAmount > 0 {
                                        Text("\(Int(app.feeAmount).formatted()) VND")
                                            .vauTextStyle(.code)
                                            .foregroundStyle(palette.accentCopper)
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(palette.tertiaryInk)
                                }

                                if let note = app.note, !note.isEmpty {
                                    Text(note)
                                        .vauTextStyle(.footnote)
                                        .foregroundStyle(palette.secondaryInk)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                            }
                        }
                    }
                    .buttonStyle(.obsidianPressable)
                    .vauEntrance(visible: true, index: min(idx, 6))
                }
            }
        }
    }

    // MARK: - Tab 3: Document Lockers

    @ViewBuilder
    private var lockersContent: some View {
        if store.isLoadingLockers {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.vertical, VAUSpacing.xl)
        } else if store.filteredLockers.isEmpty {
            VAUEmptyStateView(
                systemImage: "shippingbox",
                title: language == .en ? "No document lockers found" : "Chưa có dữ liệu tủ giấy tờ"
            )
        } else {
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(Array(store.filteredLockers.enumerated()), id: \.element.id) { idx, locker in
                    ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            HStack(spacing: VAUSpacing.xs) {
                                StatusPill(locker.code, tone: .blue, compact: true)
                                Text(locker.name)
                                    .vauTextStyle(.bodyMedium)
                                    .foregroundStyle(palette.primaryInk)
                                    .lineLimit(2)
                            }

                            if let schedule = locker.pickupSchedule, !schedule.isEmpty {
                                Label(schedule, systemImage: "clock")
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.accentCopper)
                            }

                            if !locker.facultyNames.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: VAUSpacing.xs) {
                                        ForEach(locker.facultyNames, id: \.self) { faculty in
                                            StatusPill(faculty, tone: .neutral, compact: true)
                                        }
                                    }
                                }
                            }

                            if let note = locker.note, !note.isEmpty {
                                Text(note)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .vauEntrance(visible: true, index: min(idx, 6))
                }
            }
        }
    }

    private func serviceCard(_ service: StudentServiceItem) -> some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            HStack(alignment: .center, spacing: VAUSpacing.sm) {
                Image(systemName: StudentServicesPresentation.symbol(for: service))
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(service.isOpen && !service.isComingSoon ? palette.accentBlue : palette.tertiaryInk)
                    .frame(width: 38, height: 38)
                    .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(service.name)
                        .vauTextStyle(.bodyMedium)
                        .foregroundStyle(palette.primaryInk)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)

                    if let desc = service.description, !desc.isEmpty {
                        Text(desc)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                    }

                    HStack(spacing: VAUSpacing.xs) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(service.isOpen && !service.isComingSoon ? palette.success : palette.warning)
                                .frame(width: 6, height: 6)
                            Text(
                                service.isComingSoon
                                    ? (language == .en ? "Soon" : "Sắp mở")
                                    : (service.isOpen ? (language == .en ? "Open" : "Đang tiếp nhận") : (language == .en ? "Closed" : "Tạm đóng"))
                            )
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.secondaryInk)
                        }

                        Text("·")
                            .foregroundStyle(palette.tertiaryInk)

                        Text(StudentServicesPresentation.feeLabel(for: service, language: language))
                            .vauTextStyle(.code)
                            .foregroundStyle(service.feeAmount > 0 ? palette.accentCopper : palette.success)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.tertiaryInk)
            }
        }
    }

    private func showToast(_ message: String) {
        withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
            toastMessage = message
        }
        Task {
            try? await Task.sleep(for: .seconds(2.8))
            if toastMessage == message {
                withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                    toastMessage = nil
                }
            }
        }
    }
}

// MARK: - Service Detail & Native Submission Sheet

private struct StudentServiceDetailSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let service: StudentServiceItem
    let store: StudentServicesStore
    let platformBridge: any PlatformBridge
    let language: AppLanguage
    let onSubmitted: (StudentServiceApplication) -> Void

    @State private var schema = StudentServiceFormSchema()
    @State private var isLoading = true
    @State private var isSubmitting = false
    @State private var submitError: String?
    @State private var showsApplicantEditor = false
    @State private var showsGuideExpanded = false
    @State private var hapticTick = 0

    // Prefilled applicant info
    @State private var fullName = ""
    @State private var studentCode = ""
    @State private var email = ""
    @State private var phoneNumber = ""
    @State private var className = ""
    @State private var nationalID = ""
    @State private var dateOfBirth: String?
    @State private var majorID: String?
    @State private var facultyName: String?

    // Dynamic form values
    @State private var textFieldValues: [String: String] = [:]
    @State private var boolFieldValues: [String: Bool] = [:]
    @State private var intFieldValues: [String: Int] = [:]
    @State private var selectedDelivery: String?
    @State private var selectedLockerID: String?
    @State private var purposeText = ""
    @State private var notesText = ""

    // Attachments
    @State private var draftID = UUID().uuidString
    @State private var requestFileIDs: [String] = []
    @State private var identityFileIDs: [String] = []
    @State private var isUploadingRequestFiles = false
    @State private var isUploadingIdentityFiles = false
    #if canImport(PhotosUI) && os(iOS)
    @State private var requestPhotoItems: [PhotosPickerItem] = []
    @State private var identityPhotoItems: [PhotosPickerItem] = []
    #endif

    private var canSubmitNow: Bool {
        service.isOpen && !service.isComingSoon && service.canSubmit && schema.canSubmit
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: VAUSpacing.md) {
                        headerCard
                        requirementsCard

                        if isLoading {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                            .padding(.vertical, VAUSpacing.md)
                        } else {
                            if let guide = schema.guideText, !guide.isEmpty {
                                guideCard(guide)
                            }

                            if let blockReason = schema.submitBlockReason, !blockReason.isEmpty, !schema.canSubmit {
                                let isAuthBlock = blockReason.uppercased() == "AUTHENTICATION_REQUIRED"
                                ObsidianCard(
                                    padding: VAUSpacing.sm,
                                    cornerRadius: VAURadius.control,
                                    elevated: true,
                                    borderColor: palette.warning.opacity(0.4)
                                ) {
                                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                        HStack(spacing: VAUSpacing.xs) {
                                            Image(systemName: isAuthBlock ? "person.badge.key" : "info.circle.fill")
                                                .foregroundStyle(palette.warning)
                                            Text(StudentServicesPresentation.localizedBlockReason(blockReason, language: language))
                                                .vauTextStyle(.footnote)
                                                .foregroundStyle(palette.primaryInk)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        if isAuthBlock {
                                            Button {
                                                hapticTick += 1
                                                Task { await loadInitialData(forceRefreshProfile: true) }
                                            } label: {
                                                Label(
                                                    language == .en ? "Reconnect SSO Session" : "Kết nối lại phiên đăng nhập",
                                                    systemImage: "arrow.clockwise"
                                                )
                                                .vauTextStyle(.footnoteMedium)
                                                .foregroundStyle(palette.accentBlue)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }

                            if canSubmitNow {
                                submissionFormSection
                            }
                        }

                        if let submitError {
                            ObsidianCard(
                                padding: VAUSpacing.sm,
                                cornerRadius: VAURadius.control,
                                elevated: true,
                                borderColor: palette.danger.opacity(0.4)
                            ) {
                                HStack(spacing: VAUSpacing.xs) {
                                    Image(systemName: "exclamationmark.triangle")
                                        .foregroundStyle(palette.danger)
                                    Text(submitError)
                                        .vauTextStyle(.footnote)
                                        .foregroundStyle(palette.primaryInk)
                                }
                            }
                        }
                    }
                    .padding(VAUSpacing.md)
                }
                .scrollDismissesKeyboard(.interactively)

                if !isLoading && canSubmitNow {
                    bottomSubmitBar
                }
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "Service Detail" : "Chi tiết dịch vụ")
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
            .vauSensoryFeedback(trigger: hapticTick, style: .selection)
            .task {
                await loadInitialData()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var headerCard: some View {
        ObsidianCard {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(spacing: VAUSpacing.xs) {
                    StatusPill(
                        service.isComingSoon
                            ? (language == .en ? "Soon" : "Sắp mở")
                            : (service.isOpen ? (language == .en ? "Open" : "Đang tiếp nhận") : (language == .en ? "Closed" : "Tạm đóng")),
                        tone: service.isOpen && !service.isComingSoon ? .success : .neutral,
                        compact: true
                    )
                    StatusPill(
                        StudentServicesPresentation.feeLabel(for: service, language: language),
                        tone: service.feeAmount > 0 ? .copper : .blue,
                        compact: true
                    )
                }

                Text(service.name)
                    .vauTextStyle(.title)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                if let desc = service.description, !desc.isEmpty {
                    Text(desc)
                        .vauTextStyle(.callout)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let templateURL = schema.previewTemplateURL {
                    Button {
                        hapticTick += 1
                        Task { _ = await platformBridge.openExternalURL(templateURL) }
                    } label: {
                        HStack(spacing: VAUSpacing.xs) {
                            Image(systemName: "doc.richtext")
                            Text(language == .en ? "Preview Application Form PDF" : "Xem mẫu đơn PDF")
                                .vauTextStyle(.footnoteMedium)
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                                .font(VAUType.footnote)
                        }
                        .foregroundStyle(palette.accentBlue)
                        .padding(.horizontal, VAUSpacing.sm)
                        .padding(.vertical, 10)
                        .background(
                            palette.accentBlue.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }
    }

    private var requirementsCard: some View {
        ObsidianCard {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                Text(language == .en ? "Procedure Requirements" : "Thành phần & điều kiện hồ sơ")
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)

                requirementRow(
                    label: language == .en ? "Service Code" : "Mã thủ tục",
                    value: service.code
                )
                ObsidianDivider()
                requirementRow(
                    label: language == .en ? "Request Form" : "Đơn đính kèm",
                    value: (schema.requestFilesRequired || service.requiresRequestFiles)
                        ? (language == .en ? "Required" : "Bắt buộc")
                        : (language == .en ? "Optional" : "Không bắt buộc")
                )
                if schema.identityProofEnabled || schema.identityProofRequired {
                    ObsidianDivider()
                    requirementRow(
                        label: language == .en ? "Identity Proof" : "Giấy tờ tùy thân",
                        value: schema.identityProofRequired
                            ? (language == .en ? "Required" : "Bắt buộc")
                            : (language == .en ? "Optional" : "Tùy chọn")
                    )
                }
                if let maxSub = service.maxSubmissions {
                    ObsidianDivider()
                    requirementRow(
                        label: language == .en ? "Active Quota" : "Giới hạn đồng thời",
                        value: "\(maxSub) \(language == .en ? "request(s)" : "hồ sơ")"
                    )
                }
            }
        }
    }

    private func guideCard(_ guide: String) -> some View {
        ObsidianCard {
            if guide.count > 160 {
                DisclosureGroup(isExpanded: $showsGuideExpanded) {
                    Text(guide)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, VAUSpacing.xs)
                } label: {
                    Label(
                        language == .en ? "Submission Guide" : "Hướng dẫn thực hiện",
                        systemImage: "list.bullet.clipboard"
                    )
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)
                }
                .tint(palette.secondaryInk)
            } else {
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    Label(
                        language == .en ? "Submission Guide" : "Hướng dẫn thực hiện",
                        systemImage: "list.bullet.clipboard"
                    )
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)

                    Text(guide)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var submissionFormSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            SectionHeader(language == .en ? "Online Submission" : "Nộp hồ sơ trực tuyến")

            // 1. Applicant Info (compact summary when auto-prefilled; tap to edit)
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    HStack(spacing: VAUSpacing.xs) {
                        Text(language == .en ? "Applicant" : "Thông tin sinh viên")
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                        if !studentCode.isEmpty {
                            StatusPill(language == .en ? "Auto-filled" : "Tự điền", tone: .success, compact: true)
                        }
                        Spacer()
                        if !fullName.isEmpty && !email.isEmpty {
                            Button {
                                hapticTick += 1
                                showsApplicantEditor.toggle()
                            } label: {
                                Text(showsApplicantEditor ? (language == .en ? "Done" : "Thu gọn") : (language == .en ? "Edit" : "Sửa"))
                                    .vauTextStyle(.footnoteMedium)
                                    .foregroundStyle(palette.accentBlue)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !showsApplicantEditor && !fullName.isEmpty && !email.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text([fullName, studentCode].filter { !$0.isEmpty }.joined(separator: " · "))
                                .vauTextStyle(.bodyMedium)
                                .foregroundStyle(palette.primaryInk)
                            Text([className, email, phoneNumber].filter { !$0.isEmpty }.joined(separator: " · "))
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(2)
                        }
                    } else {
                        styledTextField(
                            label: language == .en ? "Full Name *" : "Họ và tên *",
                            placeholder: "Nguyễn Văn A",
                            text: $fullName
                        )
                        styledTextField(
                            label: language == .en ? "Student ID" : "Mã sinh viên",
                            placeholder: "26...",
                            text: $studentCode
                        )
                        styledTextField(
                            label: "Email *",
                            placeholder: "student@vau.edu.vn",
                            text: $email
                        )
                        styledTextField(
                            label: language == .en ? "Phone Number" : "Số điện thoại",
                            placeholder: "09...",
                            text: $phoneNumber
                        )
                        styledTextField(
                            label: language == .en ? "Class" : "Lớp",
                            placeholder: "26IT...",
                            text: $className
                        )
                    }
                }
            }

            // 2. Dynamic Schema Fields
            if !schema.fields.isEmpty {
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                        Text(language == .en ? "Procedure Details" : "Thông tin thủ tục")
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)

                        ForEach(schema.fields) { field in
                            dynamicFieldControl(field)
                        }
                    }
                }
            }

            // 3. Delivery & Locker Selection
            if !schema.deliveryOptions.isEmpty || schema.lockerSelection {
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                        Text(language == .en ? "Delivery Method" : "Hình thức nhận kết quả")
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)

                        if !schema.deliveryOptions.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: VAUSpacing.xs) {
                                    ForEach(schema.deliveryOptions) { opt in
                                        FlightFilter(
                                            opt.label,
                                            selected: selectedDelivery == opt.code
                                        ) {
                                            hapticTick += 1
                                            selectedDelivery = opt.code
                                        }
                                    }
                                }
                            }
                        }

                        if (schema.lockerSelection || selectedDelivery?.lowercased() == "locker"), !store.lockers.isEmpty {
                            Text(language == .en ? "Pickup Locker" : "Chọn tủ nhận giấy tờ")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.secondaryInk)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: VAUSpacing.xs) {
                                    ForEach(store.lockers) { locker in
                                        FlightFilter(
                                            "\(locker.code) · \(locker.name)",
                                            selected: selectedLockerID == locker.id
                                        ) {
                                            hapticTick += 1
                                            selectedLockerID = locker.id
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 4. Purpose & Notes
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    styledTextField(
                        label: language == .en ? "Purpose" : "Mục đích đề nghị",
                        placeholder: language == .en ? "e.g. Scholarship / Visa / Internship" : "VD: Nộp học bổng, thực tập, bổ sung hồ sơ...",
                        text: $purposeText
                    )
                    styledTextField(
                        label: language == .en ? "Additional Notes" : "Ghi chú thêm",
                        placeholder: language == .en ? "Optional note for office staff" : "Ghi chú cho chuyên viên tiếp nhận (nếu có)",
                        text: $notesText
                    )
                }
            }

            // 5. File Attachments (iOS PhotosPicker)
            #if canImport(PhotosUI) && os(iOS)
            if schema.requestFilesEnabled || schema.requestFilesRequired || service.requiresRequestFiles {
                attachmentUploaderCard(
                    title: language == .en ? "Request Form Files" : "Ảnh chụp / Bản scan đơn đề nghị",
                    required: schema.requestFilesRequired || service.requiresRequestFiles,
                    maxCount: schema.requestFilesMaxCount,
                    uploadedIDs: $requestFileIDs,
                    isUploading: isUploadingRequestFiles,
                    pickerSelection: $requestPhotoItems,
                    purpose: "REQUEST_FORM"
                )
            }

            if schema.identityProofEnabled || schema.identityProofRequired {
                attachmentUploaderCard(
                    title: language == .en ? "Identity Proof (ID / Student Card)" : "Ảnh CCCD / Thẻ sinh viên",
                    required: schema.identityProofRequired,
                    maxCount: schema.identityProofMaxCount,
                    uploadedIDs: $identityFileIDs,
                    isUploading: isUploadingIdentityFiles,
                    pickerSelection: $identityPhotoItems,
                    purpose: "IDENTITY_PROOF"
                )
            }
            #endif
        }
    }

    @ViewBuilder
    private func dynamicFieldControl(_ field: StudentServiceFormField) -> some View {
        let fieldType = field.type.lowercased()
        let label = field.required ? "\(field.label) *" : field.label

        if fieldType == "boolean" || fieldType == "checkbox" {
            Toggle(isOn: Binding(
                get: { boolFieldValues[field.name] ?? false },
                set: { boolFieldValues[field.name] = $0 }
            )) {
                Text(label)
                    .vauTextStyle(.callout)
                    .foregroundStyle(palette.primaryInk)
            }
            .tint(palette.accentBlue)
        } else if !field.options.isEmpty {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                Text(label)
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.secondaryInk)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: VAUSpacing.xs) {
                        ForEach(field.options, id: \.self) { opt in
                            FlightFilter(opt, selected: textFieldValues[field.name] == opt) {
                                hapticTick += 1
                                textFieldValues[field.name] = opt
                            }
                        }
                    }
                }
            }
        } else if fieldType == "integer" || fieldType == "number" {
            let minV = field.minValue ?? 1
            let maxV = field.maxValue ?? 20
            if maxV - minV <= 30 {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label)
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.secondaryInk)
                        Text("\(minV) – \(maxV)")
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                    Spacer()
                    Stepper(
                        "\(intFieldValues[field.name] ?? minV)",
                        value: Binding(
                            get: { intFieldValues[field.name] ?? minV },
                            set: { intFieldValues[field.name] = $0 }
                        ),
                        in: minV...maxV
                    )
                    .fixedSize()
                }
            } else {
                styledTextField(
                    label: label,
                    placeholder: field.placeholder ?? "\(minV)",
                    text: Binding(
                        get: { textFieldValues[field.name] ?? "" },
                        set: { textFieldValues[field.name] = $0 }
                    )
                )
            }
        } else {
            styledTextField(
                label: label,
                placeholder: field.placeholder ?? "",
                text: Binding(
                    get: { textFieldValues[field.name] ?? "" },
                    set: { textFieldValues[field.name] = $0 }
                )
            )
        }
    }

    #if canImport(PhotosUI) && os(iOS)
    private func attachmentUploaderCard(
        title: String,
        required: Bool,
        maxCount: Int,
        uploadedIDs: Binding<[String]>,
        isUploading: Bool,
        pickerSelection: Binding<[PhotosPickerItem]>,
        purpose: String
    ) -> some View {
        ObsidianCard {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack {
                    Text(required ? "\(title) *" : title)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                    Spacer()
                    Text("\(uploadedIDs.wrappedValue.count)/\(maxCount)")
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.tertiaryInk)
                }

                if !uploadedIDs.wrappedValue.isEmpty {
                    VStack(spacing: VAUSpacing.xs) {
                        ForEach(Array(uploadedIDs.wrappedValue.enumerated()), id: \.offset) { idx, fileID in
                            HStack(spacing: VAUSpacing.xs) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(palette.success)
                                Text("\(language == .en ? "Uploaded file" : "Tệp đã tải") #\(idx + 1)")
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.primaryInk)
                                Spacer()
                                Text(String(fileID.prefix(8)))
                                    .vauTextStyle(.code)
                                    .foregroundStyle(palette.tertiaryInk)
                                Button {
                                    uploadedIDs.wrappedValue.remove(at: idx)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 13))
                                        .foregroundStyle(palette.danger)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, VAUSpacing.sm)
                            .padding(.vertical, 8)
                            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                        }
                    }
                }

                PhotosPicker(
                    selection: pickerSelection,
                    maxSelectionCount: max(1, maxCount - uploadedIDs.wrappedValue.count),
                    matching: .images
                ) {
                    HStack(spacing: VAUSpacing.xs) {
                        if isUploading {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.up.doc")
                        }
                        Text(
                            isUploading
                                ? (language == .en ? "Uploading..." : "Đang tải tệp lên...")
                                : (language == .en ? "Attach photo / scan" : "Tải ảnh đơn / giấy tờ")
                        )
                        .font(.subheadline.weight(.medium))
                    }
                    .foregroundStyle(palette.accentBlue)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        palette.accentBlue.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                    )
                }
                .disabled(isUploading || uploadedIDs.wrappedValue.count >= maxCount)
                .onChange(of: pickerSelection.wrappedValue) { _, items in
                    guard !items.isEmpty else { return }
                    Task {
                        await uploadPickedImages(
                            items: items,
                            purpose: purpose,
                            maxCount: maxCount,
                            targetIDs: uploadedIDs
                        )
                        pickerSelection.wrappedValue = []
                    }
                }
            }
        }
    }

    private func uploadPickedImages(
        items: [PhotosPickerItem],
        purpose: String,
        maxCount: Int,
        targetIDs: Binding<[String]>
    ) async {
        if purpose == "REQUEST_FORM" {
            isUploadingRequestFiles = true
        } else {
            isUploadingIdentityFiles = true
        }
        submitError = nil
        defer {
            if purpose == "REQUEST_FORM" {
                isUploadingRequestFiles = false
            } else {
                isUploadingIdentityFiles = false
            }
        }

        for item in items where targetIDs.wrappedValue.count < maxCount {
            do {
                guard let raw = try await item.loadTransferable(type: Data.self) else { continue }
                let jpeg = StudentServiceImagePreparer.prepareJPEG(from: raw)
                let filename = "dvsv-\(purpose.lowercased())-\(Int(Date().timeIntervalSince1970)).jpg"
                let fileID = try await store.uploadFile(
                    data: jpeg,
                    filename: filename,
                    mimeType: "image/jpeg",
                    purpose: purpose,
                    draftID: draftID
                )
                targetIDs.wrappedValue.append(fileID)
            } catch {
                submitError = error.localizedDescription
            }
        }
    }
    #endif

    private var bottomSubmitBar: some View {
        VStack(spacing: 0) {
            ObsidianDivider()
            Button {
                Task { await submitApplication() }
            } label: {
                HStack(spacing: VAUSpacing.xs) {
                    if isSubmitting {
                        ProgressView().tint(palette.onAccent).controlSize(.small)
                    } else {
                        Image(systemName: "paperplane.fill")
                    }
                    Text(language == .en ? "Submit Application" : "Gửi hồ sơ dịch vụ")
                        .vauTextStyle(.headline)
                }
                .foregroundStyle(palette.onAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(
                    palette.accentBlue,
                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                )
            }
            .buttonStyle(.obsidianPressable)
            .disabled(isSubmitting || isUploadingRequestFiles || isUploadingIdentityFiles)
            .padding(.horizontal, VAUSpacing.md)
            .padding(.vertical, VAUSpacing.sm)
            .background(palette.canvas)
        }
    }

    private func styledTextField(label: String, placeholder: String, text: Binding<String>) -> some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .vauTextStyle(.footnoteMedium)
                .foregroundStyle(palette.secondaryInk)
            TextField(placeholder, text: text)
                .vauTextStyle(.callout)
                .foregroundStyle(palette.primaryInk)
                .padding(.horizontal, VAUSpacing.sm)
                .padding(.vertical, 10)
                .background(palette.elevatedSurface, in: shape)
                .overlay { shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline) }
        }
    }

    private func requirementRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
            Spacer()
            Text(value)
                .vauTextStyle(.code)
                .foregroundStyle(palette.primaryInk)
        }
    }

    private func loadInitialData(forceRefreshProfile: Bool = false) async {
        isLoading = true
        async let profileTask = store.loadProfilePrefill(force: forceRefreshProfile)
        async let schemaTask = store.loadFormSchema(for: service, language: language)
        async let lockersTask: Void = store.loadLockers()

        let (profile, fetchedSchema, _) = await (profileTask, schemaTask, lockersTask)
        schema = fetchedSchema
        selectedDelivery = fetchedSchema.deliveryDefault ?? fetchedSchema.deliveryOptions.first?.code

        for field in fetchedSchema.fields {
            if field.type.lowercased() == "integer" || field.type.lowercased() == "number" {
                intFieldValues[field.name] = field.minValue ?? 1
            } else if !field.options.isEmpty {
                textFieldValues[field.name] = field.options.first ?? ""
            }
        }

        if let profile {
            fullName = profile.fullName
            studentCode = profile.studentCode
            email = profile.email
            phoneNumber = profile.phoneNumber ?? ""
            className = profile.className ?? ""
            nationalID = profile.nationalID ?? ""
            dateOfBirth = profile.dateOfBirth
            majorID = profile.majorID
            facultyName = profile.facultyName

            if let faculty = profile.facultyName?.lowercased(),
               let matchingLocker = store.lockers.first(where: { locker in
                   locker.facultyNames.contains(where: { $0.lowercased().contains(faculty) || faculty.contains($0.lowercased()) })
               })
            {
                selectedLockerID = matchingLocker.id
            } else {
                selectedLockerID = store.lockers.first?.id
            }
        }
        isLoading = false
    }

    private func submitApplication() async {
        let trimmedName = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedEmail.isEmpty else {
            submitError = language == .en
                ? "Please fill in your full name and email."
                : "Vui lòng điền đầy đủ Họ tên và Email."
            return
        }

        for field in schema.fields where field.required {
            let t = field.type.lowercased()
            if t == "boolean" || t == "checkbox" || t == "integer" || t == "number" { continue }
            let val = textFieldValues[field.name]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if val.isEmpty {
                submitError = language == .en
                    ? "Please complete required field: \(field.label)"
                    : "Vui lòng điền trường bắt buộc: \(field.label)"
                return
            }
        }

        if (schema.requestFilesRequired || service.requiresRequestFiles) && requestFileIDs.isEmpty {
            submitError = language == .en
                ? "Please attach the required request form image."
                : "Vui lòng đính kèm ảnh đơn đề nghị bắt buộc."
            return
        }
        if schema.identityProofRequired && identityFileIDs.isEmpty {
            submitError = language == .en
                ? "Please attach the required identity proof image."
                : "Vui lòng đính kèm ảnh CCCD / Thẻ sinh viên bắt buộc."
            return
        }

        var payloadObj: [String: Any] = [:]
        for field in schema.fields {
            let t = field.type.lowercased()
            if t == "boolean" || t == "checkbox" {
                payloadObj[field.name] = boolFieldValues[field.name] ?? false
            } else if t == "integer" || t == "number" {
                if let intVal = intFieldValues[field.name] {
                    payloadObj[field.name] = intVal
                } else if let raw = textFieldValues[field.name], let parsed = Int(raw) {
                    payloadObj[field.name] = parsed
                }
            } else if let raw = textFieldValues[field.name]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
                payloadObj[field.name] = raw
            }
        }
        if let selectedDelivery {
            payloadObj[schema.deliveryField] = selectedDelivery
        }
        if (schema.lockerSelection || selectedDelivery?.lowercased() == "locker"),
           let selectedLockerID
        {
            payloadObj["lockerId"] = selectedLockerID
        }

        let payloadJSON: String? = if payloadObj.isEmpty {
            nil
        } else {
            (try? JSONSerialization.data(withJSONObject: payloadObj)).flatMap { String(data: $0, encoding: .utf8) }
        }

        isSubmitting = true
        submitError = nil
        defer { isSubmitting = false }

        do {
            let profile = StudentServiceProfilePrefill(
                fullName: trimmedName,
                studentCode: studentCode,
                nationalID: nationalID.isEmpty ? nil : nationalID,
                dateOfBirth: dateOfBirth,
                email: trimmedEmail,
                phoneNumber: phoneNumber.isEmpty ? nil : phoneNumber,
                className: className.isEmpty ? nil : className,
                majorID: majorID,
                facultyName: facultyName
            )
            let created = try await store.submitRequest(
                serviceCode: service.code,
                profile: profile,
                purpose: purposeText,
                notes: notesText,
                payloadJSON: payloadJSON,
                requestFileIDs: requestFileIDs,
                identityProofFileIDs: identityFileIDs
            )
            onSubmitted(created)
            dismiss()
        } catch {
            submitError = error.localizedDescription
        }
    }
}

// MARK: - Application Detail Sheet (Messages + Payment QR + Cancel)

private struct StudentServiceApplicationDetailSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let initialApplication: StudentServiceApplication
    let store: StudentServicesStore
    let platformBridge: any PlatformBridge
    let language: AppLanguage
    let onToast: (String) -> Void

    @State private var application: StudentServiceApplication
    @State private var isLoading = true
    @State private var messageDraft = ""
    @State private var isSendingMessage = false
    @State private var showsCancelConfirm = false
    @State private var isCancelling = false
    @State private var showsPaymentQR = false
    @State private var actionError: String?
    @State private var hapticTick = 0

    init(
        initialApplication: StudentServiceApplication,
        store: StudentServicesStore,
        platformBridge: any PlatformBridge,
        language: AppLanguage,
        onToast: @escaping (String) -> Void
    ) {
        self.initialApplication = initialApplication
        self.store = store
        self.platformBridge = platformBridge
        self.language = language
        self.onToast = onToast
        self._application = State(initialValue: initialApplication)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: VAUSpacing.md) {
                        summaryCard

                        if application.paymentRequired || application.feeAmount > 0 {
                            Button {
                                hapticTick += 1
                                showsPaymentQR = true
                            } label: {
                                HStack(spacing: VAUSpacing.xs) {
                                    Image(systemName: "qrcode")
                                    Text(language == .en ? "Show Payment QR" : "Xem mã QR thanh toán lệ phí")
                                        .vauTextStyle(.headline)
                                    Spacer()
                                    Text("\(Int(application.feeAmount).formatted()) VND")
                                        .vauTextStyle(.code)
                                }
                                .foregroundStyle(palette.onAccent)
                                .padding(.horizontal, VAUSpacing.md)
                                .padding(.vertical, 13)
                                .background(
                                    palette.accentCopper,
                                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                )
                            }
                            .buttonStyle(.obsidianPressable)
                        }

                        if let actionError {
                            ObsidianCard(
                                padding: VAUSpacing.sm,
                                cornerRadius: VAURadius.control,
                                elevated: true,
                                borderColor: palette.danger.opacity(0.4)
                            ) {
                                HStack(spacing: VAUSpacing.xs) {
                                    Image(systemName: "exclamationmark.triangle")
                                        .foregroundStyle(palette.danger)
                                    Text(actionError)
                                        .vauTextStyle(.footnote)
                                        .foregroundStyle(palette.primaryInk)
                                }
                            }
                        }

                        SectionHeader(
                            language == .en ? "Officer Messages" : "Trao đổi với chuyên viên",
                            subtitle: "\(application.messages.count)"
                        )

                        if isLoading && application.messages.isEmpty {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                            .padding(.vertical, VAUSpacing.md)
                        } else if application.messages.isEmpty {
                            VAUEmptyStateView(
                                systemImage: "bubble.left.and.bubble.right",
                                title: language == .en ? "No messages yet" : "Chưa có trao đổi nào",
                                message: language == .en
                                    ? "Send a message below if you need to clarify this request."
                                    : "Bạn có thể gửi tin nhắn bên dưới nếu cần bổ sung thông tin cho chuyên viên."
                            )
                        } else {
                            VStack(spacing: VAUSpacing.xs) {
                                ForEach(application.messages) { msg in
                                    ObsidianCard(
                                        padding: VAUSpacing.sm,
                                        cornerRadius: VAURadius.control,
                                        elevated: msg.isStaff,
                                        borderColor: msg.isStaff ? palette.accentBlue.opacity(0.32) : nil
                                    ) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack {
                                                Label(
                                                    msg.senderName,
                                                    systemImage: msg.isStaff ? "checkmark.seal.fill" : "person.fill"
                                                )
                                                .vauTextStyle(.footnoteMedium)
                                                .foregroundStyle(msg.isStaff ? palette.accentBlue : palette.primaryInk)
                                                Spacer()
                                                if let created = msg.createdAt {
                                                    Text(created.formatted(date: .abbreviated, time: .shortened))
                                                        .vauTextStyle(.timestamp)
                                                        .foregroundStyle(palette.tertiaryInk)
                                                }
                                            }
                                            Text(msg.content)
                                                .vauTextStyle(.callout)
                                                .foregroundStyle(palette.primaryInk)
                                                .textSelection(.enabled)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }
                        }

                        if application.canCancel {
                            Button(role: .destructive) {
                                showsCancelConfirm = true
                            } label: {
                                HStack(spacing: VAUSpacing.xs) {
                                    if isCancelling {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Image(systemName: "xmark.circle")
                                    }
                                    Text(language == .en ? "Cancel Application" : "Hủy hồ sơ này")
                                        .vauTextStyle(.footnoteMedium)
                                }
                                .foregroundStyle(palette.danger)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(
                                    palette.danger.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                )
                            }
                            .buttonStyle(.obsidianPressable)
                            .disabled(isCancelling)
                        }
                    }
                    .padding(VAUSpacing.md)
                }
                .scrollDismissesKeyboard(.interactively)

                messageComposerBar
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(application.code)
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
            .vauSensoryFeedback(trigger: hapticTick, style: .selection)
            .confirmationDialog(
                language == .en ? "Cancel this application?" : "Xác nhận hủy hồ sơ?",
                isPresented: $showsCancelConfirm,
                titleVisibility: .visible
            ) {
                Button(language == .en ? "Cancel Application" : "Xác nhận hủy", role: .destructive) {
                    Task { await cancelRequest() }
                }
                Button(L10n.string("common.close", language: language), role: .cancel) {}
            }
            .sheet(isPresented: $showsPaymentQR) {
                StudentServicePaymentQRSheet(
                    application: application,
                    store: store,
                    platformBridge: platformBridge,
                    language: language,
                    onCopyToast: onToast
                )
            }
            .task {
                await reloadDetail()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var summaryCard: some View {
        ObsidianCard {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(alignment: .top) {
                    Text(application.serviceName)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    StatusPill(
                        StudentServicesPresentation.statusLabel(application.status, language: language),
                        tone: StudentServicesPresentation.applicationTone(application.status),
                        compact: true
                    )
                }

                Button {
                    hapticTick += 1
                    Task {
                        await platformBridge.copyToClipboard(application.code)
                        onToast(language == .en ? "Copied \(application.code)" : "Đã sao chép mã \(application.code)")
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(application.code)
                            .vauTextStyle(.code)
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(palette.accentBlue)
                }
                .buttonStyle(.plain)

                if let created = application.createdAt {
                    HStack {
                        Text(language == .en ? "Submitted" : "Ngày nộp")
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                        Spacer()
                        Text(created.formatted(date: .abbreviated, time: .shortened))
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.primaryInk)
                    }
                }

                if let delivery = application.deliveryMethod, !delivery.isEmpty {
                    HStack {
                        Text(language == .en ? "Delivery" : "Hình thức nhận")
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                        Spacer()
                        Text(delivery)
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.primaryInk)
                    }
                }

                if let note = application.note, !note.isEmpty {
                    ObsidianDivider()
                    Text(note)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var messageComposerBar: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return VStack(spacing: 0) {
            ObsidianDivider()
            HStack(spacing: VAUSpacing.xs) {
                TextField(
                    language == .en ? "Message staff..." : "Nhắn cho chuyên viên...",
                    text: $messageDraft,
                    axis: .vertical
                )
                .lineLimit(1...3)
                .vauTextStyle(.callout)
                .foregroundStyle(palette.primaryInk)
                .padding(.horizontal, VAUSpacing.sm)
                .padding(.vertical, 9)
                .background(palette.elevatedSurface, in: shape)
                .overlay { shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline) }

                Button {
                    Task { await sendMessage() }
                } label: {
                    Group {
                        if isSendingMessage {
                            ProgressView().tint(palette.onAccent).controlSize(.small)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .bold))
                        }
                    }
                    .foregroundStyle(palette.onAccent)
                    .frame(width: 38, height: 38)
                    .background(palette.accentBlue, in: Circle())
                }
                .buttonStyle(.obsidianPressable)
                .disabled(isSendingMessage || messageDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.vertical, VAUSpacing.sm)
            .background(palette.canvas)
        }
    }

    private func reloadDetail() async {
        isLoading = true
        if let fresh = try? await store.loadApplicationDetail(code: application.code) {
            application = fresh
        }
        isLoading = false
    }

    private func sendMessage() async {
        let clean = messageDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        isSendingMessage = true
        actionError = nil
        defer { isSendingMessage = false }
        do {
            _ = try await store.sendMessage(code: application.code, message: clean)
            messageDraft = ""
            await reloadDetail()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func cancelRequest() async {
        isCancelling = true
        actionError = nil
        defer { isCancelling = false }
        do {
            try await store.cancelApplication(code: application.code, reason: nil)
            onToast(language == .en ? "Application cancelled" : "Đã hủy hồ sơ \(application.code)")
            dismiss()
        } catch {
            actionError = error.localizedDescription
        }
    }
}

// MARK: - Payment QR Sheet (Brightness Boosted)

private struct StudentServicePaymentQRSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let application: StudentServiceApplication
    let store: StudentServicesStore
    let platformBridge: any PlatformBridge
    let language: AppLanguage
    let onCopyToast: (String) -> Void

    @State private var paymentQR: StudentServicePaymentQR?
    @State private var generatedQRData: Data?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: VAUSpacing.md) {
                    ObsidianCard(padding: VAUSpacing.lg, cornerRadius: VAURadius.card) {
                        VStack(spacing: VAUSpacing.md) {
                            Text(application.serviceName)
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.center)

                            if isLoading {
                                ProgressView()
                                    .frame(width: 220, height: 220)
                            } else if let errorMessage {
                                VAUErrorRetryView(
                                    title: language == .en ? "Payment QR unavailable" : "Chưa tạo được mã QR",
                                    message: errorMessage,
                                    retryTitle: L10n.string("common.retry", language: language)
                                ) {
                                    Task { await loadQR() }
                                }
                            } else if let qr = paymentQR {
                                if let imageURL = qr.qrImageURL {
                                    AsyncImage(url: imageURL) { phase in
                                        if case let .success(img) = phase {
                                            img.resizable().scaledToFit()
                                        } else {
                                            ProgressView()
                                        }
                                    }
                                    .frame(width: 230, height: 230)
                                    .padding(12)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                } else if let generatedQRData, let img = decodeQRImage(generatedQRData) {
                                    img
                                        .interpolation(.none)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 230, height: 230)
                                        .padding(12)
                                        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }

                                VStack(spacing: VAUSpacing.xs) {
                                    if let bank = qr.bankName {
                                        infoRow(label: language == .en ? "Bank" : "Ngân hàng", value: bank)
                                    }
                                    if let acc = qr.accountNumber {
                                        copyableRow(label: language == .en ? "Account No." : "Số tài khoản", value: acc)
                                    }
                                    if let owner = qr.accountName {
                                        infoRow(label: language == .en ? "Beneficiary" : "Chủ tài khoản", value: owner)
                                    }
                                    if let amount = qr.amount {
                                        infoRow(label: language == .en ? "Amount" : "Số tiền", value: "\(Int(amount).formatted()) VND")
                                    }
                                    if let content = qr.transferContent {
                                        copyableRow(label: language == .en ? "Reference" : "Nội dung CK", value: content)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "Payment QR" : "QR thanh toán")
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
            .task {
                await platformBridge.setScreenBrightnessBoost(enabled: true)
                await loadQR()
            }
            .onDisappear {
                Task { await platformBridge.setScreenBrightnessBoost(enabled: false) }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
            Spacer()
            Text(value)
                .vauTextStyle(.footnoteMedium)
                .foregroundStyle(palette.primaryInk)
                .multilineTextAlignment(.trailing)
        }
    }

    private func copyableRow(label: String, value: String) -> some View {
        Button {
            Task {
                await platformBridge.copyToClipboard(value)
                onCopyToast(language == .en ? "Copied \(value)" : "Đã sao chép \(value)")
            }
        } label: {
            HStack {
                Text(label)
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                Spacer()
                Text(value)
                    .vauTextStyle(.code)
                    .foregroundStyle(palette.accentBlue)
                    .multilineTextAlignment(.trailing)
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.accentBlue)
            }
        }
        .buttonStyle(.plain)
    }

    private func loadQR() async {
        isLoading = true
        errorMessage = nil
        do {
            let qr = try await store.fetchPaymentQR(code: application.code)
            paymentQR = qr
            if qr.qrImageURL == nil, let raw = qr.qrContent, !raw.isEmpty {
                generatedQRData = await platformBridge.generateQRCodePNGData(payload: raw, pixelSize: 512)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func decodeQRImage(_ data: Data) -> Image? {
        #if canImport(UIKit)
        return UIImage(data: data).map(Image.init(uiImage:))
        #elseif canImport(AppKit)
        return NSImage(data: data).map(Image.init(nsImage:))
        #else
        return nil
        #endif
    }
}

// MARK: - Presentation Helpers

private enum StudentServicesPresentation {
    static func feeLabel(for service: StudentServiceItem, language: AppLanguage) -> String {
        if service.feeAmount <= 0 {
            return language == .en ? "Free" : "Miễn phí"
        }
        return "\(Int(service.feeAmount).formatted()) \(service.feeCurrency)"
    }

    static func symbol(for service: StudentServiceItem) -> String {
        let lower = "\(service.slug) \(service.code)".lowercased()
        if lower.contains("transcript") || lower.contains("diem") { return "doc.text" }
        if lower.contains("confirm") || lower.contains("xac_nhan") { return "checkmark.seal" }
        if lower.contains("card") || lower.contains("the") { return "person.text.rectangle" }
        if lower.contains("graduate") || lower.contains("tot_nghiep") { return "graduationcap" }
        if lower.contains("scholarship") || lower.contains("hoc_bong") { return "star.circle" }
        return "doc.badge.gearshape"
    }

    static func statusLabel(_ status: String, language: AppLanguage) -> String {
        switch status.uppercased() {
        case "SUBMITTED", "NEW": language == .en ? "Submitted" : "Đã nộp"
        case "PENDING", "WAITING": language == .en ? "Pending" : "Chờ xử lý"
        case "IN_PROGRESS", "PROCESSING", "REVIEWING": language == .en ? "Processing" : "Đang xử lý"
        case "APPROVED", "COMPLETED", "DONE", "READY": language == .en ? "Ready / Done" : "Hoàn thành"
        case "REJECTED": language == .en ? "Rejected" : "Từ chối"
        case "CANCELLED", "CANCELED": language == .en ? "Cancelled" : "Đã hủy"
        default: status
        }
    }

    static func localizedBlockReason(_ raw: String, language: AppLanguage) -> String {
        switch raw.uppercased() {
        case "AUTHENTICATION_REQUIRED":
            language == .en
                ? "Your service portal session needs to reconnect before submitting."
                : "Phiên cổng dịch vụ cần được kết nối lại trước khi nộp hồ sơ."
        case "FEATURE_UNDER_DEVELOPMENT":
            language == .en
                ? "This service is currently under development by VAU."
                : "Thủ tục trực tuyến này đang được Nhà trường hoàn thiện."
        case "QUOTA_EXCEEDED":
            language == .en
                ? "You have reached the active submission limit for this procedure."
                : "Bạn đã đạt giới hạn số hồ sơ đang xử lý đồng thời cho thủ tục này."
        case "SERVICE_CLOSED", "OUTSIDE_WINDOW":
            language == .en
                ? "This service is currently closed for new submissions."
                : "Thủ tục này hiện đang tạm đóng tiếp nhận hồ sơ."
        default:
            raw
        }
    }

    static func applicationTone(_ status: String) -> StatusPillTone {
        let u = status.uppercased()
        if u.contains("APPROV") || u.contains("COMPLET") || u.contains("DONE") || u.contains("READY") { return .success }
        if u.contains("REJECT") || u.contains("CANCEL") { return .danger }
        if u.contains("PEND") || u.contains("PROCESS") || u.contains("REVIEW") || u.contains("WAIT") { return .copper }
        return .blue
    }
}

#if canImport(UIKit)
private enum StudentServiceImagePreparer {
    static func prepareJPEG(from raw: Data) -> Data {
        guard let image = UIImage(data: raw) else { return raw }
        let maxDim: CGFloat = 1600
        let size = image.size
        let scale = min(1, maxDim / max(size.width, size.height, 1))
        if scale < 1 {
            let newSize = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
            let renderer = UIGraphicsImageRenderer(size: newSize)
            let resized = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: newSize))
            }
            if let jpeg = resized.jpegData(compressionQuality: 0.82) {
                return jpeg
            }
        }
        return image.jpegData(compressionQuality: 0.85) ?? raw
    }
}
#endif
