import Observation
import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking

enum SupportCenterTab: String, CaseIterable, Hashable {
    case tickets
    case departments

    func title(language: AppLanguage) -> String {
        switch self {
        case .tickets: language == .en ? "My Tickets" : "Yêu cầu của tôi"
        case .departments: language == .en ? "Departments" : "Đơn vị hỗ trợ"
        }
    }
}

@Observable
final class SupportCenterStore {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private let endpoints: NativePortalEndpoints

    private(set) var state: LoadState = .idle
    private(set) var tickets: [SupportTicketItem] = []
    private(set) var departments: [PortalDepartment] = []
    private(set) var tags: [SupportTag] = []
    private(set) var authError: String?
    private(set) var isSubmitting = false

    var selectedTab: SupportCenterTab = .tickets
    var selectedStatusFilter: String?

    init(endpoints: NativePortalEndpoints) {
        self.endpoints = endpoints
    }

    var openTicketCount: Int {
        tickets.filter { !$0.status.uppercased().contains("RESOLV") && !$0.status.uppercased().contains("CLOS") }.count
    }

    var resolvedTicketCount: Int {
        tickets.count - openTicketCount
    }

    var filteredTickets: [SupportTicketItem] {
        guard let filter = selectedStatusFilter else { return tickets }
        if filter == "OPEN" {
            return tickets.filter { !$0.status.uppercased().contains("RESOLV") && !$0.status.uppercased().contains("CLOS") }
        }
        return tickets.filter { $0.status.uppercased().contains("RESOLV") || $0.status.uppercased().contains("CLOS") }
    }

    func load(force: Bool = false) async {
        if !force, state == .loaded { return }
        if state == .idle { state = .loading }
        authError = nil

        async let deptsTask = endpoints.fetchSupportDepartments()
        async let tagsTask = endpoints.fetchSupportTags()
        async let ticketsTask: Result<[SupportTicketItem], Error> = {
            do {
                return .success(try await endpoints.fetchMySupportTickets())
            } catch {
                return .failure(error)
            }
        }()

        let (depts, fetchedTags, ticketResult) = await (deptsTask, tagsTask, ticketsTask)
        departments = depts
        tags = fetchedTags
        switch ticketResult {
        case let .success(list):
            tickets = list
        case let .failure(err):
            authError = err.localizedDescription
        }
        state = .loaded
    }

    func loadDetail(id: String) async -> SupportTicketItem? {
        try? await endpoints.fetchSupportTicketDetail(id: id)
    }

    func createTicket(title: String, description: String, departmentID: String, tagIDs: [String]) async -> String? {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let created = try await endpoints.createSupportTicket(
                title: title,
                description: description,
                departmentID: departmentID,
                tagIDs: tagIDs
            )
            tickets.insert(created, at: 0)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

public struct SupportCenterView: View {
    @Environment(\.vauPalette) private var palette

    @State private var store: SupportCenterStore
    private let language: AppLanguage

    @State private var hasAppeared = false
    @State private var selectedTicket: SupportTicketItem?
    @State private var detailTicket: SupportTicketItem?
    @State private var isLoadingDetail = false
    @State private var showsCreateSheet = false
    @State private var hapticTick = 0

    // Create ticket form
    @State private var draftTitle = ""
    @State private var draftDescription = ""
    @State private var draftDepartmentID = ""
    @State private var draftTagIDs: Set<String> = []
    @State private var draftError: String?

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
        self._store = State(initialValue: SupportCenterStore(endpoints: endpoints))
        self.language = language
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                FlightHeading(
                    language == .en ? "Support Center" : "Trung tâm hỗ trợ",
                    symbol: "lifepreserver"
                )

                MetricStrip(
                    items: [
                        MetricTileItem(
                            id: "sup-total",
                            label: language == .en ? "Tickets" : "Tổng yêu cầu",
                            value: "\(store.tickets.count)",
                            tone: .blue
                        ),
                        MetricTileItem(
                            id: "sup-open",
                            label: language == .en ? "In Progress" : "Đang xử lý",
                            value: "\(store.openTicketCount)",
                            tone: .copper
                        ),
                        MetricTileItem(
                            id: "sup-done",
                            label: language == .en ? "Resolved" : "Đã giải quyết",
                            value: "\(store.resolvedTicketCount)",
                            tone: .success
                        ),
                    ],
                    style: .dividedCard,
                    compact: true
                )
                .vauEntrance(visible: hasAppeared, index: 0)

                FlightSelector(SupportCenterTab.allCases, value: $store.selectedTab) { tab in
                    tab.title(language: language)
                }
                .onChange(of: store.selectedTab) { _, _ in
                    hapticTick += 1
                }
                .vauEntrance(visible: hasAppeared, index: 1)

                switch store.selectedTab {
                case .tickets:
                    ticketsContent
                case .departments:
                    departmentsContent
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
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    hapticTick += 1
                    draftError = nil
                    if draftDepartmentID.isEmpty, let first = store.departments.first {
                        draftDepartmentID = first.id
                    }
                    showsCreateSheet = true
                } label: {
                    Label(language == .en ? "New Ticket" : "Tạo yêu cầu", systemImage: "plus")
                }
            }
        }
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
        .refreshable {
            await store.load(force: true)
        }
        .task {
            await store.load()
            hasAppeared = true
        }
        .sheet(item: $selectedTicket) { ticket in
            ticketDetailSheet(detailTicket ?? ticket)
        }
        .sheet(isPresented: $showsCreateSheet) {
            createTicketSheet
        }
    }

    @ViewBuilder
    private var ticketsContent: some View {
        if store.state == .idle || store.state == .loading {
            VStack(spacing: VAUSpacing.sm) {
                ForEach(0..<3, id: \.self) { _ in
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            VAUSkeletonBlock(width: 170, height: 17)
                            VAUSkeletonBlock(width: 110, height: 13)
                        }
                    }
                }
            }
        } else {
            if let authError = store.authError, store.tickets.isEmpty {
                VAUErrorRetryView(
                    title: language == .en ? "Cannot load tickets" : "Chưa tải được yêu cầu hỗ trợ",
                    message: authError,
                    retryTitle: L10n.string("common.retry", language: language)
                ) {
                    Task { await store.load(force: true) }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: VAUSpacing.xs) {
                        FlightFilter(language == .en ? "All" : "Tất cả", selected: store.selectedStatusFilter == nil) {
                            hapticTick += 1
                            store.selectedStatusFilter = nil
                        }
                        FlightFilter(language == .en ? "Open" : "Đang xử lý", selected: store.selectedStatusFilter == "OPEN") {
                            hapticTick += 1
                            store.selectedStatusFilter = "OPEN"
                        }
                        FlightFilter(language == .en ? "Resolved" : "Đã giải quyết", selected: store.selectedStatusFilter == "DONE") {
                            hapticTick += 1
                            store.selectedStatusFilter = "DONE"
                        }
                    }
                }

                let list = store.filteredTickets
                if list.isEmpty {
                    VAUEmptyStateView(
                        systemImage: "lifepreserver",
                        title: language == .en ? "No support tickets" : "Chưa có yêu cầu hỗ trợ",
                        message: language == .en
                            ? "Tap + above to submit a new support request to any VAU department."
                            : "Nhấn nút + ở góc phải để gửi yêu cầu hỗ trợ kỹ thuật hoặc học vụ.",
                        actionTitle: language == .en ? "Create Ticket" : "Tạo yêu cầu mới"
                    ) {
                        if draftDepartmentID.isEmpty, let first = store.departments.first {
                            draftDepartmentID = first.id
                        }
                        showsCreateSheet = true
                    }
                } else {
                    LazyVStack(spacing: VAUSpacing.sm) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { idx, ticket in
                            Button {
                                hapticTick += 1
                                selectedTicket = ticket
                                detailTicket = nil
                                isLoadingDetail = true
                                Task {
                                    detailTicket = await store.loadDetail(id: ticket.id)
                                    isLoadingDetail = false
                                }
                            } label: {
                                ticketCard(ticket)
                            }
                            .buttonStyle(.obsidianPressable)
                            .vauEntrance(visible: hasAppeared, index: min(idx, 6))
                        }
                    }
                }
            }
        }
    }

    private var departmentsContent: some View {
        LazyVStack(spacing: VAUSpacing.sm) {
            ForEach(Array(store.departments.enumerated()), id: \.element.id) { idx, dept in
                Button {
                    hapticTick += 1
                    draftDepartmentID = dept.id
                    showsCreateSheet = true
                } label: {
                    ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                        HStack(spacing: VAUSpacing.sm) {
                            Image(systemName: "building.2")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(palette.accentBlue)
                                .frame(width: 34, height: 34)
                                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))

                            VStack(alignment: .leading, spacing: 3) {
                                Text(dept.name)
                                    .vauTextStyle(.bodyMedium)
                                    .foregroundStyle(palette.primaryInk)
                                    .multilineTextAlignment(.leading)
                                if let desc = dept.description, !desc.isEmpty {
                                    Text(desc)
                                        .vauTextStyle(.footnote)
                                        .foregroundStyle(palette.secondaryInk)
                                        .lineLimit(2)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Image(systemName: "plus.circle")
                                .foregroundStyle(palette.accentBlue)
                        }
                    }
                }
                .buttonStyle(.obsidianPressable)
                .vauEntrance(visible: hasAppeared, index: min(idx, 6))
            }
        }
    }

    private func ticketCard(_ ticket: SupportTicketItem) -> some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                HStack(alignment: .top, spacing: VAUSpacing.xs) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ticket.title)
                            .vauTextStyle(.bodyMedium)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            Text(ticket.code)
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.tertiaryInk)
                            if let dept = ticket.departmentName, !dept.isEmpty {
                                Text("· \(dept)")
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    StatusPill(ticket.status, tone: ticketTone(ticket.status), compact: true)
                }

                if let created = ticket.createdAt {
                    Text(created.formatted(date: .abbreviated, time: .shortened))
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(palette.tertiaryInk)
                }
            }
        }
    }

    private func ticketDetailSheet(_ ticket: SupportTicketItem) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                            HStack {
                                Text(ticket.code)
                                    .vauTextStyle(.code)
                                    .foregroundStyle(palette.tertiaryInk)
                                Spacer()
                                StatusPill(ticket.status, tone: ticketTone(ticket.status), compact: true)
                            }
                            Text(ticket.title)
                                .vauTextStyle(.title)
                                .foregroundStyle(palette.primaryInk)
                            if let dept = ticket.departmentName {
                                StatusPill(dept, tone: .blue, compact: true)
                            }
                            if let desc = ticket.description, !desc.isEmpty {
                                ObsidianDivider()
                                Text(desc)
                                    .vauTextStyle(.body)
                                    .foregroundStyle(palette.secondaryInk)
                            }
                        }
                    }

                    if isLoadingDetail && ticket.messages.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    } else if !ticket.messages.isEmpty {
                        SectionHeader(language == .en ? "Conversation" : "Trao đổi xử lý", subtitle: "\(ticket.messages.count)")
                        ForEach(ticket.messages) { msg in
                            ObsidianCard(elevated: msg.isStaff) {
                                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                    HStack {
                                        Text(msg.authorName)
                                            .vauTextStyle(.footnoteMedium)
                                            .foregroundStyle(msg.isStaff ? palette.accentBlue : palette.primaryInk)
                                        Spacer()
                                        if let date = msg.createdAt {
                                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                                .vauTextStyle(.timestamp)
                                                .foregroundStyle(palette.tertiaryInk)
                                        }
                                    }
                                    Text(msg.content)
                                        .vauTextStyle(.callout)
                                        .foregroundStyle(palette.primaryInk)
                                }
                            }
                        }
                    }
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(ticket.code)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) {
                        selectedTicket = nil
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var createTicketSheet: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                            Text(language == .en ? "Title" : "Tiêu đề yêu cầu")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.secondaryInk)
                            TextField(language == .en ? "Short summary" : "Tóm tắt vấn đề cần hỗ trợ", text: $draftTitle)
                                .vauTextStyle(.body)
                                .padding(.horizontal, VAUSpacing.sm)
                                .padding(.vertical, 10)
                                .background(palette.elevatedSurface, in: shape)

                            Text(language == .en ? "Details" : "Mô tả chi tiết")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.secondaryInk)
                            TextEditor(text: $draftDescription)
                                .frame(minHeight: 110)
                                .scrollContentBackground(.hidden)
                                .padding(VAUSpacing.xs)
                                .background(palette.elevatedSurface, in: shape)
                        }
                    }

                    if !store.departments.isEmpty {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            SectionHeader(language == .en ? "Department" : "Chọn đơn vị xử lý")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: VAUSpacing.xs) {
                                    ForEach(store.departments.prefix(15)) { dept in
                                        FlightFilter(dept.name, selected: draftDepartmentID == dept.id) {
                                            hapticTick += 1
                                            draftDepartmentID = dept.id
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if !store.tags.isEmpty {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            SectionHeader(language == .en ? "Category Tags" : "Phân loại")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: VAUSpacing.xs) {
                                    ForEach(store.tags.prefix(15)) { tag in
                                        let selected = draftTagIDs.contains(tag.id)
                                        FlightFilter(tag.name, selected: selected) {
                                            hapticTick += 1
                                            if selected { draftTagIDs.remove(tag.id) } else { draftTagIDs.insert(tag.id) }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if let draftError {
                        Text(draftError)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.danger)
                    }

                    Button {
                        Task {
                            let cleanTitle = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            let cleanDesc = draftDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cleanTitle.isEmpty, !cleanDesc.isEmpty, !draftDepartmentID.isEmpty else {
                                draftError = "Vui lòng nhập tiêu đề, mô tả và chọn đơn vị xử lý."
                                return
                            }
                            if let err = await store.createTicket(
                                title: cleanTitle,
                                description: cleanDesc,
                                departmentID: draftDepartmentID,
                                tagIDs: Array(draftTagIDs)
                            ) {
                                draftError = err
                            } else {
                                draftTitle = ""
                                draftDescription = ""
                                draftTagIDs.removeAll()
                                showsCreateSheet = false
                            }
                        }
                    } label: {
                        HStack(spacing: VAUSpacing.xs) {
                            if store.isSubmitting {
                                ProgressView().tint(palette.onAccent).controlSize(.small)
                            }
                            Text(language == .en ? "Submit Ticket" : "Gửi yêu cầu hỗ trợ")
                                .vauTextStyle(.headline)
                        }
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(palette.accentBlue, in: shape)
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(store.isSubmitting)
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "New Ticket" : "Tạo yêu cầu hỗ trợ")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: language)) {
                        showsCreateSheet = false
                    }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func ticketTone(_ status: String) -> StatusPillTone {
        let u = status.uppercased()
        if u.contains("RESOLV") || u.contains("CLOS") || u.contains("DONE") { return .success }
        if u.contains("PROGRESS") || u.contains("PEND") || u.contains("ASSIGN") { return .copper }
        if u.contains("REJECT") || u.contains("CANCEL") { return .danger }
        return .blue
    }
}
