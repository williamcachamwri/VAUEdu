import Observation
import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking

enum StudentServicesTab: String, CaseIterable, Hashable {
    case catalog
    case myApplications

    func title(language: AppLanguage) -> String {
        switch self {
        case .catalog: language == .en ? "Services" : "Danh mục dịch vụ"
        case .myApplications: language == .en ? "My Requests" : "Hồ sơ của tôi"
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
    private(set) var isLoadingApplications = false
    private(set) var applicationsError: String?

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

    func loadCatalog(language: AppLanguage, force: Bool = false) async {
        if !force, state == .loaded { return }
        if state == .idle { state = .loading }
        do {
            groups = try await endpoints.fetchStudentServiceCatalog(language: language)
            if selectedGroupSlug == nil, let student = groups.first(where: { $0.slug == "student" }) {
                selectedGroupSlug = student.slug
            }
            state = .loaded
        } catch {
            state = .failed(error.localizedDescription)
        }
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

    func loadFormSchema(for service: StudentServiceItem, language: AppLanguage) async -> [StudentServiceFormField] {
        let bySlug = await endpoints.fetchStudentServiceFormSchema(codeOrSlug: service.slug, language: language)
        if !bySlug.isEmpty { return bySlug }
        return await endpoints.fetchStudentServiceFormSchema(codeOrSlug: service.code, language: language)
    }
}

public struct StudentServicesView: View {
    @Environment(\.vauPalette) private var palette

    @State private var store: StudentServicesStore
    private let language: AppLanguage

    @State private var hasAppeared = false
    @State private var selectedService: StudentServiceItem?
    @State private var selectedSchema: [StudentServiceFormField] = []
    @State private var isLoadingSchema = false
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
        self.language = language
    }

    public var body: some View {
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
                    }
                }

                switch store.selectedTab {
                case .catalog:
                    catalogContent
                case .myApplications:
                    myApplicationsContent
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .searchable(
            text: $store.searchQuery,
            prompt: Text(language == .en ? "Search procedures..." : "Tìm thủ tục, giấy xác nhận...")
        )
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
        .refreshable {
            await store.loadCatalog(language: language, force: true)
            if store.selectedTab == .myApplications {
                await store.loadApplications()
            }
        }
        .task {
            await store.loadCatalog(language: language)
            hasAppeared = true
        }
        .sheet(item: $selectedService) { service in
            serviceDetailSheet(service)
        }
    }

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
                            selectedSchema = []
                            isLoadingSchema = true
                            Task {
                                selectedSchema = await store.loadFormSchema(for: service, language: language)
                                isLoadingSchema = false
                            }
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
                    ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            HStack(alignment: .top, spacing: VAUSpacing.xs) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(app.serviceName)
                                        .vauTextStyle(.bodyMedium)
                                        .foregroundStyle(palette.primaryInk)
                                    Text(app.code)
                                        .vauTextStyle(.code)
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                StatusPill(app.status, tone: applicationTone(app.status), compact: true)
                            }
                            if let created = app.createdAt {
                                Text(created.formatted(date: .abbreviated, time: .shortened))
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.secondaryInk)
                            }
                            if let note = app.note, !note.isEmpty {
                                Text(note)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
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
                Image(systemName: symbolForService(service))
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(service.isOpen ? palette.accentBlue : palette.tertiaryInk)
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

                        Text(feeLabel(for: service))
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

    private func serviceDetailSheet(_ service: StudentServiceItem) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                            HStack(spacing: VAUSpacing.xs) {
                                StatusPill(
                                    service.isOpen ? (language == .en ? "Open" : "Đang tiếp nhận") : (language == .en ? "Closed" : "Tạm đóng"),
                                    tone: service.isOpen ? .success : .neutral,
                                    compact: true
                                )
                                StatusPill(feeLabel(for: service), tone: service.feeAmount > 0 ? .copper : .blue, compact: true)
                            }

                            Text(service.name)
                                .vauTextStyle(.title)
                                .foregroundStyle(palette.primaryInk)

                            if let desc = service.description, !desc.isEmpty {
                                Text(desc)
                                    .vauTextStyle(.callout)
                                    .foregroundStyle(palette.secondaryInk)
                            }
                        }
                    }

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
                                label: language == .en ? "Attachment" : "Đơn đính kèm",
                                value: service.requiresRequestFiles
                                    ? (language == .en ? "Required" : "Bắt buộc")
                                    : (language == .en ? "Not required" : "Không bắt buộc")
                            )
                            if let maxSub = service.maxSubmissions {
                                ObsidianDivider()
                                requirementRow(
                                    label: language == .en ? "Active Quota" : "Giới hạn đồng thời",
                                    value: "\(maxSub) \(language == .en ? "request(s)" : "hồ sơ")"
                                )
                            }
                        }
                    }

                    if isLoadingSchema {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    } else if !selectedSchema.isEmpty {
                        ObsidianCard {
                            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                Text(language == .en ? "Required Information" : "Trường thông tin cần khai báo")
                                    .vauTextStyle(.headline)
                                    .foregroundStyle(palette.primaryInk)

                                ForEach(selectedSchema) { field in
                                    HStack(spacing: VAUSpacing.xs) {
                                        Circle()
                                            .fill(field.required ? palette.accentCopper : palette.tertiaryInk)
                                            .frame(width: 6, height: 6)
                                        Text(field.label)
                                            .vauTextStyle(.callout)
                                            .foregroundStyle(palette.primaryInk)
                                        Spacer()
                                        if field.required {
                                            Text(language == .en ? "Required" : "Bắt buộc")
                                                .vauTextStyle(.code)
                                                .foregroundStyle(palette.accentCopper)
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "Service Info" : "Chi tiết dịch vụ")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) {
                        selectedService = nil
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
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

    private func feeLabel(for service: StudentServiceItem) -> String {
        if service.feeAmount <= 0 {
            return language == .en ? "Free" : "Miễn phí"
        }
        return "\(Int(service.feeAmount).formatted()) \(service.feeCurrency)"
    }

    private func symbolForService(_ service: StudentServiceItem) -> String {
        let lower = "\(service.slug) \(service.code)".lowercased()
        if lower.contains("transcript") || lower.contains("diem") { return "doc.text" }
        if lower.contains("confirm") || lower.contains("xac_nhan") { return "checkmark.seal" }
        if lower.contains("card") || lower.contains("the") { return "person.text.rectangle" }
        if lower.contains("graduate") || lower.contains("tot_nghiep") { return "graduationcap" }
        if lower.contains("scholarship") || lower.contains("hoc_bong") { return "star.circle" }
        return "doc.badge.gearshape"
    }

    private func applicationTone(_ status: String) -> StatusPillTone {
        let u = status.uppercased()
        if u.contains("APPROV") || u.contains("COMPLET") || u.contains("DONE") { return .success }
        if u.contains("REJECT") || u.contains("CANCEL") { return .danger }
        if u.contains("PEND") || u.contains("PROCESS") || u.contains("REVIEW") { return .copper }
        return .blue
    }
}
