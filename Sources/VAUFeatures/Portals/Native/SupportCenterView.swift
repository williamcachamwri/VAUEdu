import Observation
import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking

#if canImport(PhotosUI)
import PhotosUI
#endif
#if canImport(UIKit)
import UIKit
#endif

enum SupportCenterTab: String, CaseIterable, Hashable {
    case tickets
    case guides
    case departments

    func title(language: AppLanguage) -> String {
        switch self {
        case .tickets: language == .en ? "My Tickets" : "Phiếu của tôi"
        case .guides: language == .en ? "Guides" : "Hướng dẫn"
        case .departments: language == .en ? "Units" : "Đơn vị"
        }
    }
}

enum SupportStatusFilter: String, CaseIterable, Hashable {
    case all = "ALL"
    case pending = "PENDING"
    case inProgress = "IN_PROGRESS"
    case resolved = "RESOLVED"
    case rejected = "REJECTED"

    func title(language: AppLanguage) -> String {
        switch self {
        case .all: language == .en ? "All" : "Tất cả"
        case .pending: language == .en ? "Pending" : "Chờ xử lý"
        case .inProgress: language == .en ? "In Progress" : "Đang xử lý"
        case .resolved: language == .en ? "Resolved" : "Đã giải quyết"
        case .rejected: language == .en ? "Rejected" : "Từ chối"
        }
    }
}

enum SupportPresentationHelper {
    static func statusLabel(_ raw: String, language: AppLanguage) -> String {
        switch raw.uppercased() {
        case "PENDING": language == .en ? "Pending" : "Chờ xử lý"
        case "IN_PROGRESS": language == .en ? "In Progress" : "Đang xử lý"
        case "RESOLVED": language == .en ? "Resolved" : "Đã giải quyết"
        case "REJECTED": language == .en ? "Rejected" : "Từ chối"
        default: raw
        }
    }

    static func statusTone(_ raw: String) -> StatusPillTone {
        switch raw.uppercased() {
        case "RESOLVED", "CLOSED", "DONE": .success
        case "IN_PROGRESS": .blue
        case "PENDING": .copper
        case "REJECTED", "CANCELLED": .danger
        default: .neutral
        }
    }

    static func priorityLabel(_ raw: String?, language: AppLanguage) -> String {
        guard let raw, let p = SupportTicketPriority(rawValue: raw.uppercased()) else {
            return language == .en ? "Normal" : "Bình thường"
        }
        return p.label(language: language)
    }

    static func priorityTone(_ raw: String?) -> StatusPillTone {
        switch raw?.uppercased() {
        case "URGENT": .danger
        case "HIGH": .copper
        case "LOW": .neutral
        default: .blue
        }
    }

    static func colorFromHex(_ hex: String?) -> Color? {
        guard let hex else { return nil }
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard clean.count == 6, let value = UInt64(clean, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    static func displayFilename(for url: URL) -> String {
        let raw = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        // Strip leading "<timestamp>-<rand>-" prefix added by support.vau.edu.vn uploads.
        let cleaned = raw.replacingOccurrences(
            of: #"^\d{10,}-[a-z0-9]+-"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        return cleaned.replacingOccurrences(of: "-", with: " ")
    }
}

@Observable
final class SupportCenterStore {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
    }

    private let endpoints: NativePortalEndpoints

    private(set) var state: LoadState = .idle
    private(set) var tickets: [SupportTicketItem] = []
    private(set) var departments: [PortalDepartment] = []
    private(set) var activeTags: [SupportTag] = []
    private(set) var announcements: [SupportAnnouncement] = []
    private(set) var dismissedAnnouncementIDs: Set<String> = []
    private(set) var notifications: [SupportNotificationItem] = []
    private(set) var unreadNotificationCount: Int = 0
    private(set) var helpCategories: [SupportHelpCategory] = []
    private(set) var helpSearchResults: [SupportHelpArticleSummary] = []
    private(set) var isSearchingHelp = false
    private(set) var authError: String?
    private(set) var isSubmitting = false

    var selectedTab: SupportCenterTab = .tickets
    var selectedStatusFilter: SupportStatusFilter = .all
    var ticketSearchText: String = ""
    var helpSearchText: String = ""
    var departmentSearchText: String = ""

    init(endpoints: NativePortalEndpoints) {
        self.endpoints = endpoints
    }

    var visibleAnnouncements: [SupportAnnouncement] {
        announcements.filter { !dismissedAnnouncementIDs.contains($0.id) }
    }

    var pendingCount: Int {
        tickets.filter { $0.status.uppercased() == "PENDING" }.count
    }

    var inProgressCount: Int {
        tickets.filter { $0.status.uppercased() == "IN_PROGRESS" }.count
    }

    var resolvedCount: Int {
        tickets.filter { $0.status.uppercased() == "RESOLVED" }.count
    }

    var filteredTickets: [SupportTicketItem] {
        let query = ticketSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return tickets.filter { ticket in
            if selectedStatusFilter != .all,
               ticket.status.uppercased() != selectedStatusFilter.rawValue
            {
                return false
            }
            guard !query.isEmpty else { return true }
            let haystack = [
                ticket.code,
                ticket.title,
                ticket.tagName ?? "",
                ticket.departmentName ?? "",
            ].joined(separator: " ")
            return haystack.localizedCaseInsensitiveContains(query)
        }
    }

    var filteredDepartments: [PortalDepartment] {
        let query = departmentSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return departments }
        return departments.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || ($0.description?.localizedCaseInsensitiveContains(query) == true)
        }
    }

    func activeTags(forDepartmentID departmentID: String?) -> [SupportTag] {
        guard let departmentID, !departmentID.isEmpty else { return activeTags }
        let matched = activeTags.filter { $0.departmentID == departmentID }
        return matched.isEmpty ? activeTags : matched
    }

    func dismissAnnouncement(id: String) {
        dismissedAnnouncementIDs.insert(id)
    }

    func load(force: Bool = false) async {
        if !force, state == .loaded { return }
        if state == .idle { state = .loading }
        authError = nil

        async let deptsTask = endpoints.fetchSupportDepartments()
        async let tagsTask = endpoints.fetchSupportTags(activeOnly: true)
        async let announcementsTask = endpoints.fetchSupportAnnouncements()
        async let helpTask = endpoints.fetchSupportHelpCategories(query: nil)
        async let notifTask = endpoints.fetchSupportNotifications()
        async let ticketsTask: Result<[SupportTicketItem], Error> = {
            do {
                return .success(try await endpoints.fetchMySupportTickets())
            } catch {
                return .failure(error)
            }
        }()

        let (depts, fetchedTags, fetchedAnnouncements, helpPack, notifPack, ticketResult) = await (
            deptsTask,
            tagsTask,
            announcementsTask,
            helpTask,
            notifTask,
            ticketsTask
        )

        departments = depts
        activeTags = fetchedTags
        announcements = fetchedAnnouncements
        helpCategories = helpPack.categories
        unreadNotificationCount = notifPack.unreadCount
        notifications = notifPack.items

        switch ticketResult {
        case let .success(list):
            tickets = list
        case let .failure(err):
            authError = err.localizedDescription
        }
        state = .loaded
    }

    func searchHelp(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            helpSearchResults = []
            return
        }
        isSearchingHelp = true
        defer { isSearchingHelp = false }
        let result = await endpoints.fetchSupportHelpCategories(query: trimmed)
        helpSearchResults = result.searchResults
    }

    func loadHelpArticle(slug: String, categorySlug: String) async throws -> SupportHelpArticleDetail {
        try await endpoints.fetchSupportHelpArticle(slug: slug, categorySlug: categorySlug)
    }

    func loadDetail(id: String) async throws -> SupportTicketItem {
        let detail = try await endpoints.fetchSupportTicketDetail(id: id)
        if let idx = tickets.firstIndex(where: { $0.id == detail.id }) {
            tickets[idx] = detail
        }
        let notifPack = await endpoints.fetchSupportNotifications()
        unreadNotificationCount = notifPack.unreadCount
        notifications = notifPack.items
        return detail
    }

    func uploadImage(data: Data, filename: String, mimeType: String) async throws -> URL {
        try await endpoints.uploadSupportImage(data: data, filename: filename, mimeType: mimeType)
    }

    func createTicket(
        title: String,
        description: String,
        tagID: String,
        priority: SupportTicketPriority,
        imageURLs: [URL]
    ) async -> Result<SupportTicketItem, Error> {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let created = try await endpoints.createSupportTicket(
                title: title,
                description: description,
                tagID: tagID,
                priority: priority,
                imageURLs: imageURLs
            )
            tickets.insert(created, at: 0)
            return .success(created)
        } catch {
            return .failure(error)
        }
    }

    func updateTicket(
        id: String,
        title: String,
        description: String,
        tagID: String,
        priority: SupportTicketPriority,
        imageURLs: [URL]
    ) async -> Result<SupportTicketItem, Error> {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let updated = try await endpoints.updateSupportTicket(
                id: id,
                title: title,
                description: description,
                tagID: tagID,
                priority: priority,
                imageURLs: imageURLs
            )
            if let idx = tickets.firstIndex(where: { $0.id == updated.id }) {
                tickets[idx] = updated
            }
            return .success(updated)
        } catch {
            return .failure(error)
        }
    }

    func deleteTicket(id: String) async -> String? {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await endpoints.deleteSupportTicket(id: id)
            tickets.removeAll { $0.id == id }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func postComment(
        ticketID: String,
        comment: String,
        imageURLs: [URL]
    ) async throws -> SupportTicketMessage {
        let message = try await endpoints.postSupportTicketComment(
            ticketID: ticketID,
            comment: comment,
            imageURLs: imageURLs
        )
        if let idx = tickets.firstIndex(where: { $0.id == ticketID }) {
            let existing = tickets[idx]
            var updatedMessages = existing.messages
            updatedMessages.append(message)
            tickets[idx] = SupportTicketItem(
                id: existing.id,
                ticketNumber: existing.ticketNumber,
                code: existing.code,
                title: existing.title,
                description: existing.description,
                status: existing.status,
                priority: existing.priority,
                tagID: existing.tagID,
                tagName: existing.tagName,
                tagColorHex: existing.tagColorHex,
                departmentID: existing.departmentID,
                departmentName: existing.departmentName,
                assignedUserName: existing.assignedUserName,
                creatorName: existing.creatorName,
                imageURLs: existing.imageURLs,
                createdAt: existing.createdAt,
                updatedAt: Date(),
                messages: updatedMessages,
                history: existing.history
            )
        }
        return message
    }

    func markNotificationRead(_ item: SupportNotificationItem) async {
        notifications.removeAll { $0.id == item.id }
        unreadNotificationCount = max(0, notifications.count)
        await endpoints.markSupportNotificationRead(sourceType: item.sourceType, sourceID: item.sourceID)
    }

    func markAllNotificationsRead() async {
        notifications.removeAll()
        unreadNotificationCount = 0
        await endpoints.markSupportNotificationRead(all: true)
    }
}

public struct SupportCenterView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: SupportCenterStore
    private let platformBridge: any PlatformBridge
    private let language: AppLanguage

    @State private var hasAppeared = false
    @State private var selectedTicket: SupportTicketItem?
    @State private var editingTicket: SupportTicketItem?
    @State private var composerPreselectedDepartmentID: String?
    @State private var showsCreateSheet = false
    @State private var showsNotificationsSheet = false
    @State private var selectedHelpArticle: SupportHelpArticleSummary?
    @State private var ticketPendingDelete: SupportTicketItem?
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
        self._store = State(initialValue: SupportCenterStore(endpoints: endpoints))
        self.platformBridge = platformBridge
        self.language = language
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                FlightHeading(
                    language == .en ? "Support Center" : "Trung tâm hỗ trợ",
                    symbol: "lifepreserver"
                )

                if let banner = store.visibleAnnouncements.first {
                    announcementCard(banner)
                        .vauEntrance(visible: hasAppeared, index: 0)
                }

                MetricStrip(
                    items: [
                        MetricTileItem(
                            id: "sup-total",
                            label: language == .en ? "Total" : "Tổng",
                            value: "\(store.tickets.count)",
                            tone: .blue
                        ),
                        MetricTileItem(
                            id: "sup-pending",
                            label: language == .en ? "Pending" : "Chờ xử lý",
                            value: "\(store.pendingCount)",
                            tone: .copper
                        ),
                        MetricTileItem(
                            id: "sup-progress",
                            label: language == .en ? "Active" : "Đang xử lý",
                            value: "\(store.inProgressCount)",
                            tone: .blue
                        ),
                        MetricTileItem(
                            id: "sup-done",
                            label: language == .en ? "Resolved" : "Hoàn tất",
                            value: "\(store.resolvedCount)",
                            tone: .success
                        ),
                    ],
                    style: .dividedCard,
                    compact: true
                )
                .vauEntrance(visible: hasAppeared, index: 1)

                FlightSelector(SupportCenterTab.allCases, value: $store.selectedTab) { tab in
                    tab.title(language: language)
                }
                .onChange(of: store.selectedTab) { _, _ in
                    hapticTick += 1
                }
                .vauEntrance(visible: hasAppeared, index: 2)

                switch store.selectedTab {
                case .tickets:
                    ticketsContent
                case .guides:
                    guidesContent
                case .departments:
                    departmentsContent
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    hapticTick += 1
                    showsNotificationsSheet = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: store.unreadNotificationCount > 0 ? "bell.badge" : "bell")
                            .font(.system(size: 16, weight: .medium))
                        if store.unreadNotificationCount > 0 {
                            Circle()
                                .fill(palette.danger)
                                .frame(width: 7, height: 7)
                                .offset(x: 2, y: -1)
                        }
                    }
                }
                .accessibilityLabel(language == .en ? "Notifications" : "Thông báo hỗ trợ")

                Button {
                    hapticTick += 1
                    composerPreselectedDepartmentID = nil
                    editingTicket = nil
                    showsCreateSheet = true
                } label: {
                    Label(language == .en ? "New Ticket" : "Tạo phiếu", systemImage: "plus")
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
        .overlay(alignment: .bottom) {
            if let toastMessage {
                StatusPill(toastMessage, tone: .success, systemImage: "checkmark")
                    .padding(.bottom, VAUSpacing.lg)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(item: $selectedTicket) { ticket in
            SupportTicketDetailSheet(
                initialTicket: ticket,
                store: store,
                language: language,
                onEdit: { target in
                    selectedTicket = nil
                    editingTicket = target
                },
                onDeleted: {
                    selectedTicket = nil
                    showToast(language == .en ? "Ticket deleted" : "Đã xóa phiếu hỗ trợ")
                }
            )
        }
        .sheet(isPresented: $showsCreateSheet) {
            SupportTicketComposerSheet(
                store: store,
                language: language,
                editingTicket: nil,
                preferredDepartmentID: composerPreselectedDepartmentID
            ) { saved in
                showsCreateSheet = false
                showToast(language == .en ? "Ticket submitted" : "Đã tạo phiếu \(saved.code)")
            }
        }
        .sheet(item: $editingTicket) { ticket in
            SupportTicketComposerSheet(
                store: store,
                language: language,
                editingTicket: ticket,
                preferredDepartmentID: ticket.departmentID
            ) { updated in
                editingTicket = nil
                showToast(language == .en ? "Ticket updated" : "Đã cập nhật \(updated.code)")
            }
        }
        .sheet(isPresented: $showsNotificationsSheet) {
            SupportNotificationsSheet(
                store: store,
                language: language
            ) { ticketID in
                showsNotificationsSheet = false
                if let existing = store.tickets.first(where: { $0.id == ticketID }) {
                    selectedTicket = existing
                } else {
                    Task {
                        if let fetched = try? await store.loadDetail(id: ticketID) {
                            selectedTicket = fetched
                        }
                    }
                }
            }
        }
        .sheet(item: $selectedHelpArticle) { article in
            SupportHelpArticleSheet(
                article: article,
                store: store,
                platformBridge: platformBridge,
                language: language
            )
        }
        .confirmationDialog(
            language == .en ? "Delete support ticket?" : "Xóa phiếu hỗ trợ?",
            isPresented: Binding(
                get: { ticketPendingDelete != nil },
                set: { if !$0 { ticketPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = ticketPendingDelete {
                Button(language == .en ? "Delete Ticket" : "Xóa phiếu", role: .destructive) {
                    Task {
                        if let err = await store.deleteTicket(id: target.id) {
                            showToast(err)
                        } else {
                            showToast(language == .en ? "Ticket deleted" : "Đã xóa phiếu \(target.code)")
                        }
                        ticketPendingDelete = nil
                    }
                }
            }
            Button(L10n.string("common.cancel", language: language), role: .cancel) {
                ticketPendingDelete = nil
            }
        } message: {
            Text(
                language == .en
                    ? "This action cannot be undone."
                    : "Hành động này không thể hoàn tác. Chỉ xóa được phiếu đang ở trạng thái Chờ xử lý."
            )
        }
    }

    // MARK: - Announcements

    private func announcementCard(_ item: SupportAnnouncement) -> some View {
        let tone: StatusPillTone = switch item.type.uppercased() {
        case "CRITICAL": .danger
        case "WARNING": .copper
        case "SUCCESS": .success
        default: .blue
        }
        let accent: Color = switch tone {
        case .danger: palette.danger
        case .copper: palette.accentCopper
        case .success: palette.success
        default: palette.accentBlue
        }
        let icon: String = switch tone {
        case .danger: "exclamationmark.octagon"
        case .copper: "exclamationmark.triangle"
        case .success: "checkmark.circle"
        default: "info.circle"
        }

        return ObsidianCard(
            padding: VAUSpacing.sm,
            cornerRadius: VAURadius.control,
            elevated: true,
            borderColor: accent.opacity(0.35)
        ) {
            HStack(alignment: .top, spacing: VAUSpacing.xs) {
                Image(systemName: icon)
                    .font(VAUType.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.primaryInk)
                    if !item.content.isEmpty {
                        Text(item.content)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                        store.dismissAnnouncement(id: item.id)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.tertiaryInk)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Tab 1: My Tickets

    @ViewBuilder
    private var ticketsContent: some View {
        if store.state == .idle || store.state == .loading {
            VStack(spacing: VAUSpacing.sm) {
                ForEach(0..<3, id: \.self) { _ in
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            VAUSkeletonBlock(width: 190, height: 17)
                            VAUSkeletonBlock(width: 130, height: 13)
                            VAUSkeletonBlock(width: 90, height: 12)
                        }
                    }
                }
            }
        } else if let authError = store.authError, store.tickets.isEmpty {
            VAUErrorRetryView(
                title: language == .en ? "Cannot load tickets" : "Chưa tải được phiếu hỗ trợ",
                message: authError,
                retryTitle: L10n.string("common.retry", language: language)
            ) {
                Task { await store.load(force: true) }
            }
        } else {
            searchInputField(
                placeholder: language == .en ? "Search by #code, title, tag..." : "Tìm theo mã #phiếu, tiêu đề, thẻ...",
                text: $store.ticketSearchText
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: VAUSpacing.xs) {
                    ForEach(SupportStatusFilter.allCases, id: \.self) { filter in
                        FlightFilter(filter.title(language: language), selected: store.selectedStatusFilter == filter) {
                            hapticTick += 1
                            store.selectedStatusFilter = filter
                        }
                    }
                }
            }

            let list = store.filteredTickets
            if list.isEmpty {
                VAUEmptyStateView(
                    systemImage: "lifepreserver",
                    title: language == .en ? "No support tickets" : "Chưa có phiếu hỗ trợ",
                    message: store.tickets.isEmpty
                        ? (language == .en
                            ? "Tap + above to submit a new support ticket with screenshots."
                            : "Nhấn nút + ở góc phải để tạo phiếu hỗ trợ kèm ảnh chụp lỗi.")
                        : (language == .en
                            ? "No tickets match the current filter."
                            : "Không có phiếu nào khớp với bộ lọc hiện tại."),
                    actionTitle: store.tickets.isEmpty
                        ? (language == .en ? "Create Ticket" : "Tạo phiếu hỗ trợ")
                        : nil
                ) {
                    composerPreselectedDepartmentID = nil
                    showsCreateSheet = true
                }
            } else {
                LazyVStack(spacing: VAUSpacing.sm) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { idx, ticket in
                        ticketCard(ticket)
                            .vauEntrance(visible: hasAppeared, index: min(idx, 6))
                    }
                }
            }
        }
    }

    private func ticketCard(_ ticket: SupportTicketItem) -> some View {
        Button {
            hapticTick += 1
            selectedTicket = ticket
        } label: {
            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    HStack(alignment: .center, spacing: VAUSpacing.xs) {
                        Text(ticket.code)
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.accentBlue)

                        if let pri = ticket.priority, pri.uppercased() != "NORMAL" {
                            StatusPill(
                                SupportPresentationHelper.priorityLabel(pri, language: language),
                                tone: SupportPresentationHelper.priorityTone(pri),
                                compact: true
                            )
                        }

                        Spacer(minLength: VAUSpacing.xs)

                        StatusPill(
                            SupportPresentationHelper.statusLabel(ticket.status, language: language),
                            tone: SupportPresentationHelper.statusTone(ticket.status),
                            compact: true
                        )
                    }

                    Text(ticket.title)
                        .vauTextStyle(.bodyMedium)
                        .foregroundStyle(palette.primaryInk)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)

                    if let tagName = ticket.tagName, !tagName.isEmpty {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(SupportPresentationHelper.colorFromHex(ticket.tagColorHex) ?? palette.accentBlue)
                                .frame(width: 7, height: 7)
                            Text(tagName)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                        }
                    }

                    ObsidianDivider()

                    HStack(spacing: VAUSpacing.sm) {
                        if let dept = ticket.departmentName, !dept.isEmpty {
                            Label(dept, systemImage: "building.2")
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.tertiaryInk)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        if !ticket.imageURLs.isEmpty {
                            Label("\(ticket.imageURLs.count)", systemImage: "photo")
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.tertiaryInk)
                        }

                        if let created = ticket.createdAt {
                            Text(created.formatted(date: .abbreviated, time: .shortened))
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.tertiaryInk)
                                .lineLimit(1)
                        }
                    }

                    if ticket.canEditOrDelete {
                        HStack(spacing: VAUSpacing.xs) {
                            Button {
                                hapticTick += 1
                                editingTicket = ticket
                            } label: {
                                Label(language == .en ? "Edit" : "Chỉnh sửa", systemImage: "pencil")
                                    .vauTextStyle(.footnoteMedium)
                                    .foregroundStyle(palette.accentBlue)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(palette.subtleBlueFill, in: Capsule())
                            }
                            .buttonStyle(.plain)

                            Button {
                                hapticTick += 1
                                ticketPendingDelete = ticket
                            } label: {
                                Label(language == .en ? "Delete" : "Xóa", systemImage: "trash")
                                    .vauTextStyle(.footnoteMedium)
                                    .foregroundStyle(palette.danger)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(palette.danger.opacity(0.12), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 2)
                    }
                }
            }
        }
        .buttonStyle(.obsidianPressable)
    }

    // MARK: - Tab 2: Help Guides

    @ViewBuilder
    private var guidesContent: some View {
        searchInputField(
            placeholder: language == .en ? "Search guides & manuals..." : "Tìm tài liệu hướng dẫn theo tiêu đề...",
            text: $store.helpSearchText
        )
        .onChange(of: store.helpSearchText) { _, newValue in
            Task {
                try? await Task.sleep(for: .milliseconds(280))
                guard store.helpSearchText == newValue else { return }
                await store.searchHelp(query: newValue)
            }
        }

        let trimmed = store.helpSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            if store.isSearchingHelp {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.vertical, VAUSpacing.lg)
            } else if store.helpSearchResults.isEmpty {
                VAUEmptyStateView(
                    systemImage: "doc.text.magnifyingglass",
                    title: language == .en ? "No matching guides" : "Không tìm thấy hướng dẫn",
                    message: language == .en
                        ? "Try a shorter keyword like LMS, Portal, or exam."
                        : "Thử từ khóa ngắn hơn như LMS, Portal hoặc thi."
                )
            } else {
                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        ForEach(Array(store.helpSearchResults.enumerated()), id: \.element.id) { idx, item in
                            if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                            helpArticleRow(item, showCategory: true)
                        }
                    }
                }
            }
        } else if store.helpCategories.isEmpty {
            VAUEmptyStateView(
                systemImage: "book.pages",
                title: language == .en ? "No guides available" : "Chưa có tài liệu hướng dẫn",
                message: language == .en ? "Pull down to reload." : "Kéo xuống để tải lại danh mục."
            )
        } else {
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(Array(store.helpCategories.enumerated()), id: \.element.id) { idx, category in
                    ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: VAUSpacing.xs) {
                                Text(category.name)
                                    .vauTextStyle(.headline)
                                    .foregroundStyle(palette.primaryInk)
                                Spacer()
                                StatusPill("\(category.articleCount)", tone: .blue, compact: true)
                            }
                            .padding(.horizontal, VAUSpacing.md)
                            .padding(.vertical, VAUSpacing.sm)

                            if !category.articles.isEmpty {
                                ObsidianDivider()
                                ForEach(Array(category.articles.enumerated()), id: \.element.id) { aIdx, article in
                                    if aIdx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                                    helpArticleRow(article, showCategory: false)
                                }
                            }

                            if !category.upcomingFeatures.isEmpty {
                                ObsidianDivider()
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(language == .en ? "Upcoming" : "Sắp ra mắt")
                                        .vauTextStyle(.timestamp)
                                        .foregroundStyle(palette.accentCopper)
                                    ForEach(category.upcomingFeatures) { feature in
                                        HStack(spacing: VAUSpacing.xs) {
                                            Image(systemName: "clock")
                                                .font(.system(size: 12))
                                                .foregroundStyle(palette.accentCopper)
                                            Text(feature.name)
                                                .vauTextStyle(.footnote)
                                                .foregroundStyle(palette.secondaryInk)
                                                .lineLimit(1)
                                            Spacer()
                                            if let date = feature.expectedDate {
                                                Text(date.formatted(date: .numeric, time: .omitted))
                                                    .vauTextStyle(.timestamp)
                                                    .foregroundStyle(palette.tertiaryInk)
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, VAUSpacing.md)
                                .padding(.vertical, VAUSpacing.sm)
                            }
                        }
                    }
                    .vauEntrance(visible: hasAppeared, index: min(idx, 6))
                }
            }
        }
    }

    private func helpArticleRow(_ article: SupportHelpArticleSummary, showCategory: Bool) -> some View {
        Button {
            guard !article.locked else { return }
            hapticTick += 1
            selectedHelpArticle = article
        } label: {
            HStack(spacing: VAUSpacing.sm) {
                Image(systemName: article.locked ? "lock.fill" : "doc.text")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(article.locked ? palette.accentCopper : palette.accentBlue)
                    .frame(width: 22)

                VStack(alignment: .leading, spacing: 2) {
                    Text(article.title)
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(article.locked ? palette.secondaryInk : palette.primaryInk)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    if showCategory && !article.categoryName.isEmpty {
                        Text(article.categoryName)
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !article.locked {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.tertiaryInk)
                }
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(article.locked)
        .opacity(article.locked ? 0.65 : 1)
    }

    // MARK: - Tab 3: Departments

    @ViewBuilder
    private var departmentsContent: some View {
        searchInputField(
            placeholder: language == .en ? "Search departments..." : "Tìm phòng ban, khoa, trung tâm...",
            text: $store.departmentSearchText
        )

        LazyVStack(spacing: VAUSpacing.sm) {
            ForEach(Array(store.filteredDepartments.enumerated()), id: \.element.id) { idx, dept in
                let deptTags = store.activeTags.filter { $0.departmentID == dept.id }
                Button {
                    hapticTick += 1
                    composerPreselectedDepartmentID = dept.id
                    editingTicket = nil
                    showsCreateSheet = true
                } label: {
                    ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                        HStack(spacing: VAUSpacing.sm) {
                            Image(systemName: "building.2")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(palette.accentBlue)
                                .frame(width: 36, height: 36)
                                .background(
                                    palette.elevatedSurface,
                                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                )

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
                                } else if !deptTags.isEmpty {
                                    Text(
                                        language == .en
                                            ? "\(deptTags.count) active support tags"
                                            : "\(deptTags.count) thẻ hỗ trợ đang mở"
                                    )
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.tertiaryInk)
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

    // MARK: - Helpers

    private func searchInputField(placeholder: String, text: Binding<String>) -> some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return HStack(spacing: VAUSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .font(VAUType.footnote)
                .foregroundStyle(palette.tertiaryInk)
            TextField(placeholder, text: text)
                .vauTextStyle(.callout)
                .foregroundStyle(palette.primaryInk)
                .autocorrectionDisabled()
            if !text.wrappedValue.isEmpty {
                Button {
                    text.wrappedValue = ""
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

    private func showToast(_ message: String) {
        withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
            toastMessage = message
        }
        Task {
            try? await Task.sleep(for: .seconds(2.2))
            if toastMessage == message {
                withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                    toastMessage = nil
                }
            }
        }
    }
}

// MARK: - Ticket Detail Sheet (Images + Timeline + Comments + Live Reply)

private struct SupportTicketDetailSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let initialTicket: SupportTicketItem
    let store: SupportCenterStore
    let language: AppLanguage
    let onEdit: (SupportTicketItem) -> Void
    let onDeleted: () -> Void

    @State private var ticket: SupportTicketItem
    @State private var isLoadingDetail = true
    @State private var replyText = ""
    @State private var replyImageURLs: [URL] = []
    @State private var isUploadingReplyImage = false
    @State private var isSendingReply = false
    @State private var replyError: String?
    @State private var showsDeleteConfirm = false
    @State private var lightboxSelection: SupportLightboxPayload?
    #if canImport(PhotosUI)
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    #endif

    init(
        initialTicket: SupportTicketItem,
        store: SupportCenterStore,
        language: AppLanguage,
        onEdit: @escaping (SupportTicketItem) -> Void,
        onDeleted: @escaping () -> Void
    ) {
        self.initialTicket = initialTicket
        self.store = store
        self.language = language
        self.onEdit = onEdit
        self.onDeleted = onDeleted
        self._ticket = State(initialValue: initialTicket)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: VAUSpacing.md) {
                        headerSummaryCard

                        if !ticket.imageURLs.isEmpty {
                            attachmentsSection(
                                title: language == .en ? "Attached Images" : "Hình ảnh đính kèm",
                                urls: ticket.imageURLs
                            )
                        }

                        if !ticket.history.isEmpty {
                            historyTimelineSection
                        }

                        conversationSection
                    }
                    .padding(VAUSpacing.md)
                }
                .scrollDismissesKeyboard(.interactively)

                if ticket.canReply {
                    replyComposerBar
                }
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(ticket.code)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) {
                        dismiss()
                    }
                }
                if ticket.canEditOrDelete {
                    ToolbarItem(placement: .automatic) {
                        Menu {
                            Button {
                                onEdit(ticket)
                            } label: {
                                Label(language == .en ? "Edit Ticket" : "Chỉnh sửa phiếu", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                showsDeleteConfirm = true
                            } label: {
                                Label(language == .en ? "Delete Ticket" : "Xóa phiếu", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
            .task {
                isLoadingDetail = true
                if let loaded = try? await store.loadDetail(id: initialTicket.id) {
                    ticket = loaded
                }
                isLoadingDetail = false
            }
            .confirmationDialog(
                language == .en ? "Delete this ticket?" : "Xóa phiếu hỗ trợ này?",
                isPresented: $showsDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button(language == .en ? "Delete" : "Xóa phiếu", role: .destructive) {
                    Task {
                        if let err = await store.deleteTicket(id: ticket.id) {
                            replyError = err
                        } else {
                            onDeleted()
                        }
                    }
                }
                Button(L10n.string("common.cancel", language: language), role: .cancel) {}
            }
            #if os(iOS)
            .fullScreenCover(item: $lightboxSelection) { payload in
                SupportImageLightboxView(urls: payload.urls, initialIndex: payload.index)
            }
            #else
            .sheet(item: $lightboxSelection) { payload in
                SupportImageLightboxView(urls: payload.urls, initialIndex: payload.index)
            }
            #endif
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var headerSummaryCard: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(spacing: VAUSpacing.xs) {
                    Text(ticket.code)
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.accentBlue)
                    StatusPill(
                        SupportPresentationHelper.priorityLabel(ticket.priority, language: language),
                        tone: SupportPresentationHelper.priorityTone(ticket.priority),
                        compact: true
                    )
                    Spacer()
                    StatusPill(
                        SupportPresentationHelper.statusLabel(ticket.status, language: language),
                        tone: SupportPresentationHelper.statusTone(ticket.status),
                        compact: true
                    )
                }

                Text(ticket.title)
                    .vauTextStyle(.title)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    if let tagName = ticket.tagName, !tagName.isEmpty {
                        metadataRow(
                            label: language == .en ? "Tag" : "Thẻ hỗ trợ",
                            value: tagName
                        )
                    }
                    if let dept = ticket.departmentName, !dept.isEmpty {
                        metadataRow(
                            label: language == .en ? "Department" : "Đơn vị xử lý",
                            value: dept
                        )
                    }
                    if let handler = ticket.assignedUserName, !handler.isEmpty {
                        metadataRow(
                            label: language == .en ? "Assigned" : "Người xử lý",
                            value: handler
                        )
                    }
                    if let created = ticket.createdAt {
                        metadataRow(
                            label: language == .en ? "Created" : "Ngày tạo",
                            value: created.formatted(date: .abbreviated, time: .shortened)
                        )
                    }
                    if let updated = ticket.updatedAt {
                        metadataRow(
                            label: language == .en ? "Updated" : "Cập nhật",
                            value: updated.formatted(date: .abbreviated, time: .shortened)
                        )
                    }
                }
                .padding(.top, 2)

                if let desc = ticket.description, !desc.isEmpty {
                    ObsidianDivider()
                    Text(desc)
                        .vauTextStyle(.callout)
                        .foregroundStyle(palette.primaryInk)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func metadataRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: VAUSpacing.xs) {
            Text(label)
                .vauTextStyle(.timestamp)
                .foregroundStyle(palette.tertiaryInk)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func attachmentsSection(title: String, urls: [URL]) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(title, subtitle: "\(urls.count)")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: VAUSpacing.xs) {
                    ForEach(Array(urls.enumerated()), id: \.offset) { idx, url in
                        Button {
                            lightboxSelection = SupportLightboxPayload(urls: urls, index: idx)
                        } label: {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case let .success(image):
                                    image
                                        .resizable()
                                        .scaledToFill()
                                case .failure:
                                    ZStack {
                                        palette.elevatedSurface
                                        Image(systemName: "photo.badge.exclamationmark")
                                            .foregroundStyle(palette.tertiaryInk)
                                    }
                                default:
                                    ZStack {
                                        palette.elevatedSurface
                                        ProgressView().controlSize(.small)
                                    }
                                }
                            }
                            .frame(width: 96, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                    .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var historyTimelineSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(
                language == .en ? "Status History" : "Lịch sử xử lý",
                subtitle: "\(ticket.history.count)"
            )
            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    ForEach(Array(ticket.history.enumerated()), id: \.element.id) { idx, entry in
                        let isLatest = idx == ticket.history.count - 1
                        HStack(alignment: .top, spacing: VAUSpacing.sm) {
                            VStack(spacing: 0) {
                                Circle()
                                    .fill(isLatest ? palette.accentBlue : palette.tertiaryInk.opacity(0.45))
                                    .frame(width: 9, height: 9)
                                    .padding(.top, 5)
                                if !isLatest {
                                    Rectangle()
                                        .fill(palette.hairline)
                                        .frame(width: 1)
                                        .frame(minHeight: 28)
                                }
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(entry.actorName)
                                        .vauTextStyle(.footnoteMedium)
                                        .foregroundStyle(palette.primaryInk)
                                    Spacer()
                                    if let date = entry.createdAt {
                                        Text(date.formatted(date: .abbreviated, time: .shortened))
                                            .vauTextStyle(.timestamp)
                                            .foregroundStyle(palette.tertiaryInk)
                                    }
                                }
                                if let newStatus = entry.newStatus, entry.oldStatus != nil {
                                    StatusPill(
                                        SupportPresentationHelper.statusLabel(newStatus, language: language),
                                        tone: SupportPresentationHelper.statusTone(newStatus),
                                        compact: true
                                    )
                                } else {
                                    Text(language == .en ? "Ticket created" : "Tạo phiếu hỗ trợ")
                                        .vauTextStyle(.footnote)
                                        .foregroundStyle(palette.success)
                                }
                                if let notes = entry.notes, !notes.isEmpty {
                                    Text(notes)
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
    }

    private var conversationSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(
                language == .en ? "Conversation" : "Trao đổi xử lý",
                subtitle: "\(ticket.messages.count)"
            )

            if isLoadingDetail && ticket.messages.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.vertical, VAUSpacing.md)
            } else if ticket.messages.isEmpty {
                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.control) {
                    Text(
                        language == .en
                            ? "No replies yet. Send a message below if you have more details."
                            : "Chưa có phản hồi nào. Bạn có thể gửi thêm thông tin bên dưới."
                    )
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                }
            } else {
                ForEach(ticket.messages) { msg in
                    ObsidianCard(
                        padding: VAUSpacing.md,
                        cornerRadius: VAURadius.card,
                        elevated: msg.isStaff,
                        borderColor: msg.isStaff ? palette.accentBlue.opacity(0.30) : nil
                    ) {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.xs) {
                                Text(msg.authorName)
                                    .vauTextStyle(.footnoteMedium)
                                    .foregroundStyle(msg.isStaff ? palette.accentBlue : palette.primaryInk)
                                if msg.isStaff {
                                    StatusPill(
                                        language == .en ? "Staff" : "Hỗ trợ",
                                        tone: .blue,
                                        compact: true
                                    )
                                }
                                Spacer()
                                if let date = msg.createdAt {
                                    Text(date.formatted(date: .abbreviated, time: .shortened))
                                        .vauTextStyle(.timestamp)
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                            }

                            if let dept = msg.departmentName, !dept.isEmpty {
                                Text(dept)
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.tertiaryInk)
                            }

                            Text(msg.content)
                                .vauTextStyle(.callout)
                                .foregroundStyle(palette.primaryInk)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)

                            if !msg.imageURLs.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: VAUSpacing.xs) {
                                        ForEach(Array(msg.imageURLs.enumerated()), id: \.offset) { idx, url in
                                            Button {
                                                lightboxSelection = SupportLightboxPayload(urls: msg.imageURLs, index: idx)
                                            } label: {
                                                AsyncImage(url: url) { phase in
                                                    if case let .success(img) = phase {
                                                        img.resizable().scaledToFill()
                                                    } else {
                                                        palette.elevatedSurface
                                                    }
                                                }
                                                .frame(width: 72, height: 72)
                                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                    }
                }
            }
        }
    }

    private var replyComposerBar: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            ObsidianDivider()

            if let replyError {
                Text(replyError)
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(palette.danger)
                    .padding(.horizontal, VAUSpacing.md)
            }

            if !replyImageURLs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: VAUSpacing.xs) {
                        ForEach(Array(replyImageURLs.enumerated()), id: \.offset) { idx, url in
                            ZStack(alignment: .topTrailing) {
                                AsyncImage(url: url) { phase in
                                    if case let .success(img) = phase {
                                        img.resizable().scaledToFill()
                                    } else {
                                        palette.elevatedSurface
                                    }
                                }
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                Button {
                                    replyImageURLs.remove(at: idx)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(.white, palette.danger)
                                }
                                .offset(x: 4, y: -4)
                            }
                        }
                    }
                    .padding(.horizontal, VAUSpacing.md)
                    .padding(.top, 4)
                }
            }

            HStack(alignment: .bottom, spacing: VAUSpacing.xs) {
                #if canImport(PhotosUI) && os(iOS)
                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: max(0, 3 - replyImageURLs.count),
                    matching: .images
                ) {
                    Group {
                        if isUploadingReplyImage {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(replyImageURLs.count >= 3 ? palette.tertiaryInk : palette.accentBlue)
                        }
                    }
                    .frame(width: 38, height: 38)
                    .background(palette.elevatedSurface, in: shape)
                }
                .disabled(isUploadingReplyImage || replyImageURLs.count >= 3)
                .onChange(of: selectedPhotoItems) { _, items in
                    guard !items.isEmpty else { return }
                    Task {
                        await uploadReplyPhotos(items)
                        selectedPhotoItems = []
                    }
                }
                #endif

                TextField(
                    language == .en ? "Write a reply..." : "Nhập phản hồi bổ sung...",
                    text: $replyText,
                    axis: .vertical
                )
                .lineLimit(1...4)
                .vauTextStyle(.callout)
                .padding(.horizontal, VAUSpacing.sm)
                .padding(.vertical, 9)
                .background(palette.elevatedSurface, in: shape)
                .overlay { shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline) }

                Button {
                    Task { await sendReply() }
                } label: {
                    Group {
                        if isSendingReply {
                            ProgressView().tint(palette.onAccent).controlSize(.small)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(palette.onAccent)
                        }
                    }
                    .frame(width: 38, height: 38)
                    .background(
                        canSendReply ? palette.accentBlue : palette.elevatedSurface,
                        in: shape
                    )
                }
                .disabled(!canSendReply)
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.sm)
        }
        .background(palette.surface)
    }

    private var canSendReply: Bool {
        !replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isSendingReply
            && !isUploadingReplyImage
    }

    private func sendReply() async {
        let trimmed = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSendingReply = true
        replyError = nil
        defer { isSendingReply = false }
        do {
            let posted = try await store.postComment(
                ticketID: ticket.id,
                comment: trimmed,
                imageURLs: replyImageURLs
            )
            var updated = ticket.messages
            updated.append(posted)
            ticket = SupportTicketItem(
                id: ticket.id,
                ticketNumber: ticket.ticketNumber,
                code: ticket.code,
                title: ticket.title,
                description: ticket.description,
                status: ticket.status,
                priority: ticket.priority,
                tagID: ticket.tagID,
                tagName: ticket.tagName,
                tagColorHex: ticket.tagColorHex,
                departmentID: ticket.departmentID,
                departmentName: ticket.departmentName,
                assignedUserName: ticket.assignedUserName,
                creatorName: ticket.creatorName,
                imageURLs: ticket.imageURLs,
                createdAt: ticket.createdAt,
                updatedAt: Date(),
                messages: updated,
                history: ticket.history
            )
            replyText = ""
            replyImageURLs = []
        } catch {
            replyError = error.localizedDescription
        }
    }

    #if canImport(PhotosUI) && os(iOS)
    private func uploadReplyPhotos(_ items: [PhotosPickerItem]) async {
        isUploadingReplyImage = true
        replyError = nil
        defer { isUploadingReplyImage = false }
        for item in items {
            guard replyImageURLs.count < 3 else { break }
            if let raw = try? await item.loadTransferable(type: Data.self) {
                let prepared = SupportImageUploader.prepareJPEG(from: raw)
                do {
                    let url = try await store.uploadImage(
                        data: prepared,
                        filename: "comment-\(Int(Date().timeIntervalSince1970)).jpg",
                        mimeType: "image/jpeg"
                    )
                    replyImageURLs.append(url)
                } catch {
                    replyError = error.localizedDescription
                }
            }
        }
    }
    #endif
}

// MARK: - Create / Edit Ticket Sheet

private struct SupportTicketComposerSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let store: SupportCenterStore
    let language: AppLanguage
    let editingTicket: SupportTicketItem?
    let preferredDepartmentID: String?
    let onSaved: (SupportTicketItem) -> Void

    @State private var titleText: String
    @State private var descriptionText: String
    @State private var selectedTagID: String
    @State private var selectedPriority: SupportTicketPriority
    @State private var tagSearchText = ""
    @State private var uploadedImageURLs: [URL]
    @State private var isUploadingImage = false
    @State private var errorText: String?
    #if canImport(PhotosUI)
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    #endif

    init(
        store: SupportCenterStore,
        language: AppLanguage,
        editingTicket: SupportTicketItem?,
        preferredDepartmentID: String?,
        onSaved: @escaping (SupportTicketItem) -> Void
    ) {
        self.store = store
        self.language = language
        self.editingTicket = editingTicket
        self.preferredDepartmentID = preferredDepartmentID
        self.onSaved = onSaved

        self._titleText = State(initialValue: editingTicket?.title ?? "")
        self._descriptionText = State(initialValue: editingTicket?.description ?? "")
        self._selectedTagID = State(initialValue: editingTicket?.tagID ?? "")
        let initialPriority = editingTicket?.priority.flatMap { SupportTicketPriority(rawValue: $0.uppercased()) } ?? .normal
        self._selectedPriority = State(initialValue: initialPriority)
        self._uploadedImageURLs = State(initialValue: editingTicket?.imageURLs ?? [])
    }

    private var candidateTags: [SupportTag] {
        let base = store.activeTags(forDepartmentID: preferredDepartmentID)
        let query = tagSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return base }
        return base.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || ($0.departmentName?.localizedCaseInsensitiveContains(query) == true)
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                            Text(language == .en ? "Title *" : "Tiêu đề yêu cầu *")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.secondaryInk)
                            TextField(
                                language == .en ? "Short summary of your issue" : "Nhập tiêu đề yêu cầu hỗ trợ",
                                text: $titleText
                            )
                            .vauTextStyle(.body)
                            .padding(.horizontal, VAUSpacing.sm)
                            .padding(.vertical, 10)
                            .background(palette.elevatedSurface, in: shape)

                            Text(language == .en ? "Detailed Description" : "Mô tả chi tiết")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.secondaryInk)
                            TextEditor(text: $descriptionText)
                                .frame(minHeight: 120)
                                .scrollContentBackground(.hidden)
                                .padding(VAUSpacing.xs)
                                .background(palette.elevatedSurface, in: shape)
                        }
                    }

                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        SectionHeader(
                            language == .en ? "Support Tag *" : "Thẻ hỗ trợ *",
                            subtitle: "\(candidateTags.count)"
                        )
                        if store.activeTags.count > 6 {
                            TextField(
                                language == .en ? "Filter tags..." : "Lọc thẻ hỗ trợ...",
                                text: $tagSearchText
                            )
                            .vauTextStyle(.footnote)
                            .padding(.horizontal, VAUSpacing.sm)
                            .padding(.vertical, 8)
                            .background(palette.elevatedSurface, in: shape)
                        }

                        ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                            VStack(spacing: 0) {
                                ForEach(Array(candidateTags.prefix(20).enumerated()), id: \.element.id) { idx, tag in
                                    if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                                    let isSelected = selectedTagID == tag.id
                                    Button {
                                        selectedTagID = tag.id
                                    } label: {
                                        HStack(spacing: VAUSpacing.sm) {
                                            Circle()
                                                .fill(SupportPresentationHelper.colorFromHex(tag.colorHex) ?? palette.accentBlue)
                                                .frame(width: 8, height: 8)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(tag.name)
                                                    .vauTextStyle(.footnoteMedium)
                                                    .foregroundStyle(palette.primaryInk)
                                                    .multilineTextAlignment(.leading)
                                                if let dept = tag.departmentName, !dept.isEmpty {
                                                    Text(dept)
                                                        .vauTextStyle(.timestamp)
                                                        .foregroundStyle(palette.tertiaryInk)
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(isSelected ? palette.accentBlue : palette.tertiaryInk)
                                        }
                                        .padding(.horizontal, VAUSpacing.md)
                                        .padding(.vertical, 10)
                                        .background(isSelected ? palette.subtleBlueFill.opacity(0.6) : .clear)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        SectionHeader(language == .en ? "Priority" : "Mức độ ưu tiên")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: VAUSpacing.xs) {
                                ForEach(SupportTicketPriority.allCases, id: \.self) { pri in
                                    FlightFilter(pri.label(language: language), selected: selectedPriority == pri) {
                                        selectedPriority = pri
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        SectionHeader(
                            language == .en ? "Screenshots" : "Hình ảnh đính kèm",
                            subtitle: "\(uploadedImageURLs.count)/5"
                        )
                        ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control) {
                            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                #if canImport(PhotosUI) && os(iOS)
                                PhotosPicker(
                                    selection: $selectedPhotoItems,
                                    maxSelectionCount: max(0, 5 - uploadedImageURLs.count),
                                    matching: .images
                                ) {
                                    HStack(spacing: VAUSpacing.xs) {
                                        if isUploadingImage {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Image(systemName: "photo.on.rectangle.angled")
                                        }
                                        Text(
                                            isUploadingImage
                                                ? (language == .en ? "Uploading..." : "Đang tải ảnh lên...")
                                                : (language == .en ? "Attach Photos (max 5)" : "Chọn ảnh minh họa (tối đa 5)")
                                        )
                                        .font(.subheadline.weight(.medium))
                                    }
                                    .foregroundStyle(palette.accentBlue)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(palette.subtleBlueFill, in: shape)
                                }
                                .disabled(isUploadingImage || uploadedImageURLs.count >= 5)
                                .onChange(of: selectedPhotoItems) { _, items in
                                    guard !items.isEmpty else { return }
                                    Task {
                                        await uploadDraftPhotos(items)
                                        selectedPhotoItems = []
                                    }
                                }
                                #endif

                                if !uploadedImageURLs.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: VAUSpacing.xs) {
                                            ForEach(Array(uploadedImageURLs.enumerated()), id: \.offset) { idx, url in
                                                ZStack(alignment: .topTrailing) {
                                                    AsyncImage(url: url) { phase in
                                                        if case let .success(img) = phase {
                                                            img.resizable().scaledToFill()
                                                        } else {
                                                            palette.elevatedSurface
                                                        }
                                                    }
                                                    .frame(width: 72, height: 72)
                                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                                    Button {
                                                        uploadedImageURLs.remove(at: idx)
                                                    } label: {
                                                        Image(systemName: "xmark.circle.fill")
                                                            .font(.system(size: 18))
                                                            .foregroundStyle(.white, palette.danger)
                                                    }
                                                    .offset(x: 4, y: -4)
                                                }
                                            }
                                        }
                                        .padding(.top, 4)
                                    }
                                }
                            }
                        }
                    }

                    if let errorText {
                        Text(errorText)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.danger)
                    }

                    Button {
                        Task { await submitForm() }
                    } label: {
                        HStack(spacing: VAUSpacing.xs) {
                            if store.isSubmitting {
                                ProgressView().tint(palette.onAccent).controlSize(.small)
                            }
                            Text(
                                editingTicket == nil
                                    ? (language == .en ? "Submit Support Ticket" : "Tạo phiếu hỗ trợ")
                                    : (language == .en ? "Save Changes" : "Cập nhật phiếu hỗ trợ")
                            )
                            .vauTextStyle(.headline)
                        }
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(palette.accentBlue, in: shape)
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(store.isSubmitting || isUploadingImage)
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(
                editingTicket == nil
                    ? (language == .en ? "New Ticket" : "Tạo phiếu hỗ trợ")
                    : (language == .en ? "Edit Ticket" : "Chỉnh sửa phiếu")
            )
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: language)) {
                        dismiss()
                    }
                }
            }
            .onAppear {
                if selectedTagID.isEmpty, let first = candidateTags.first {
                    selectedTagID = first.id
                }
            }
        }
        .presentationDetents([.large])
    }

    private func submitForm() async {
        let cleanTitle = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDesc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            errorText = language == .en ? "Please enter a title." : "Vui lòng nhập tiêu đề phiếu hỗ trợ."
            return
        }
        guard !selectedTagID.isEmpty else {
            errorText = language == .en ? "Please select a support tag." : "Vui lòng chọn thẻ hỗ trợ."
            return
        }
        errorText = nil

        let result: Result<SupportTicketItem, Error>
        if let editingTicket {
            result = await store.updateTicket(
                id: editingTicket.id,
                title: cleanTitle,
                description: cleanDesc,
                tagID: selectedTagID,
                priority: selectedPriority,
                imageURLs: uploadedImageURLs
            )
        } else {
            result = await store.createTicket(
                title: cleanTitle,
                description: cleanDesc,
                tagID: selectedTagID,
                priority: selectedPriority,
                imageURLs: uploadedImageURLs
            )
        }

        switch result {
        case let .success(saved):
            onSaved(saved)
        case let .failure(err):
            errorText = err.localizedDescription
        }
    }

    #if canImport(PhotosUI) && os(iOS)
    private func uploadDraftPhotos(_ items: [PhotosPickerItem]) async {
        isUploadingImage = true
        errorText = nil
        defer { isUploadingImage = false }
        for item in items {
            guard uploadedImageURLs.count < 5 else { break }
            if let raw = try? await item.loadTransferable(type: Data.self) {
                let prepared = SupportImageUploader.prepareJPEG(from: raw)
                do {
                    let url = try await store.uploadImage(
                        data: prepared,
                        filename: "ticket-\(Int(Date().timeIntervalSince1970)).jpg",
                        mimeType: "image/jpeg"
                    )
                    uploadedImageURLs.append(url)
                } catch {
                    errorText = error.localizedDescription
                }
            }
        }
    }
    #endif
}

// MARK: - Notifications Sheet

private struct SupportNotificationsSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let store: SupportCenterStore
    let language: AppLanguage
    let onOpenTicketID: (String) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    if store.notifications.isEmpty {
                        VAUEmptyStateView(
                            systemImage: "bell.slash",
                            title: language == .en ? "All caught up" : "Không có thông báo mới",
                            message: language == .en
                                ? "Replies and status updates on your tickets appear here."
                                : "Phản hồi và cập nhật tiến độ phiếu hỗ trợ sẽ xuất hiện tại đây."
                        )
                    } else {
                        ForEach(store.notifications) { item in
                            Button {
                                Task { await store.markNotificationRead(item) }
                                if item.sourceType.uppercased().contains("TICKET"), !item.sourceID.isEmpty {
                                    onOpenTicketID(item.sourceID)
                                }
                            } label: {
                                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(item.title)
                                                .vauTextStyle(.footnoteMedium)
                                                .foregroundStyle(palette.primaryInk)
                                            Spacer()
                                            if let date = item.createdAt {
                                                Text(date.formatted(date: .abbreviated, time: .shortened))
                                                    .vauTextStyle(.timestamp)
                                                    .foregroundStyle(palette.tertiaryInk)
                                            }
                                        }
                                        if !item.message.isEmpty {
                                            Text(item.message)
                                                .vauTextStyle(.footnote)
                                                .foregroundStyle(palette.secondaryInk)
                                                .multilineTextAlignment(.leading)
                                        }
                                    }
                                }
                            }
                            .buttonStyle(.obsidianPressable)
                        }
                    }
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "Notifications" : "Thông báo hỗ trợ")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) {
                        dismiss()
                    }
                }
                if !store.notifications.isEmpty {
                    ToolbarItem(placement: .automatic) {
                        Button(language == .en ? "Read All" : "Đọc tất cả") {
                            Task { await store.markAllNotificationsRead() }
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Help Article Reader Sheet

private struct SupportHelpArticleSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let article: SupportHelpArticleSummary
    let store: SupportCenterStore
    let platformBridge: any PlatformBridge
    let language: AppLanguage

    @State private var detail: SupportHelpArticleDetail?
    @State private var isLoading = true
    @State private var loadError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    if isLoading {
                        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                            VAUSkeletonBlock(width: 240, height: 22)
                            VAUSkeletonBlock(width: 140, height: 14)
                            VAUSkeletonBlock(width: 300, height: 16)
                            VAUSkeletonBlock(width: 260, height: 16)
                        }
                    } else if let loadError {
                        VAUErrorRetryView(
                            title: language == .en ? "Cannot load guide" : "Không tải được bài viết",
                            message: loadError,
                            retryTitle: L10n.string("common.retry", language: language)
                        ) {
                            Task { await load() }
                        }
                    } else if let detail {
                        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                                if !detail.categoryName.isEmpty {
                                    StatusPill(detail.categoryName, tone: .blue, compact: true)
                                }
                                Text(detail.title)
                                    .vauTextStyle(.title)
                                    .foregroundStyle(palette.primaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let updated = detail.updatedAt {
                                    Text(
                                        "\(language == .en ? "Updated" : "Cập nhật"): \(updated.formatted(date: .abbreviated, time: .omitted))"
                                    )
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.tertiaryInk)
                                }
                                ObsidianDivider()
                                Text(detail.content)
                                    .vauTextStyle(.body)
                                    .foregroundStyle(palette.primaryInk)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        if !detail.fileURLs.isEmpty {
                            SectionHeader(
                                language == .en ? "Attached Documents" : "Tài liệu đính kèm",
                                subtitle: "\(detail.fileURLs.count)"
                            )
                            ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                                VStack(spacing: 0) {
                                    ForEach(Array(detail.fileURLs.enumerated()), id: \.offset) { idx, fileURL in
                                        if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                                        Button {
                                            Task { _ = await platformBridge.openExternalURL(fileURL) }
                                        } label: {
                                            HStack(spacing: VAUSpacing.sm) {
                                                Image(systemName: "doc.richtext")
                                                    .foregroundStyle(palette.accentCopper)
                                                Text(SupportPresentationHelper.displayFilename(for: fileURL))
                                                    .vauTextStyle(.footnoteMedium)
                                                    .foregroundStyle(palette.primaryInk)
                                                    .multilineTextAlignment(.leading)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                Image(systemName: "arrow.up.right.square")
                                                    .font(VAUType.footnote)
                                                    .foregroundStyle(palette.accentBlue)
                                            }
                                            .padding(.horizontal, VAUSpacing.md)
                                            .padding(.vertical, 12)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(article.categoryName.isEmpty ? (language == .en ? "Guide" : "Hướng dẫn") : article.categoryName)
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
            .task { await load() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func load() async {
        isLoading = true
        loadError = nil
        do {
            detail = try await store.loadHelpArticle(slug: article.slug, categorySlug: article.categorySlug)
        } catch {
            loadError = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Full-Screen Image Lightbox

private struct SupportLightboxPayload: Identifiable {
    let id = UUID()
    let urls: [URL]
    let index: Int
}

private struct SupportImageLightboxView: View {
    @Environment(\.dismiss) private var dismiss

    let urls: [URL]
    @State private var currentIndex: Int
    @State private var zoomScale: CGFloat = 1

    init(urls: [URL], initialIndex: Int) {
        self.urls = urls
        self._currentIndex = State(initialValue: min(max(0, initialIndex), max(0, urls.count - 1)))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if urls.indices.contains(currentIndex) {
                AsyncImage(url: urls[currentIndex]) { phase in
                    switch phase {
                    case let .success(img):
                        img
                            .resizable()
                            .scaledToFit()
                            .scaleEffect(zoomScale)
                            .gesture(
                                MagnifyGesture()
                                    .onChanged { value in
                                        zoomScale = min(max(1, value.magnification), 4)
                                    }
                                    .onEnded { _ in
                                        withAnimation(.spring(duration: 0.25)) {
                                            if zoomScale < 1.1 { zoomScale = 1 }
                                        }
                                    }
                            )
                            .onTapGesture(count: 2) {
                                withAnimation(.spring(duration: 0.25)) {
                                    zoomScale = zoomScale > 1.2 ? 1 : 2.2
                                }
                            }
                    case .failure:
                        Image(systemName: "photo.badge.exclamationmark")
                            .font(.largeTitle)
                            .foregroundStyle(.white.opacity(0.7))
                    default:
                        ProgressView().tint(.white)
                    }
                }
                .padding()
            }

            VStack {
                HStack {
                    Text("\(currentIndex + 1) / \(urls.count)")
                        .vauTextStyle(.code)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.55), in: Capsule())

                    Spacer()

                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(.black.opacity(0.6), in: Circle())
                    }
                }
                .padding()

                Spacer()

                if urls.count > 1 {
                    HStack(spacing: VAUSpacing.lg) {
                        Button {
                            zoomScale = 1
                            currentIndex = max(0, currentIndex - 1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(.black.opacity(0.55), in: Circle())
                        }
                        .disabled(currentIndex == 0)
                        .opacity(currentIndex == 0 ? 0.35 : 1)

                        Button {
                            zoomScale = 1
                            currentIndex = min(urls.count - 1, currentIndex + 1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(.black.opacity(0.55), in: Circle())
                        }
                        .disabled(currentIndex >= urls.count - 1)
                        .opacity(currentIndex >= urls.count - 1 ? 0.35 : 1)
                    }
                    .padding(.bottom, VAUSpacing.lg)
                }
            }
        }
    }
}

#if canImport(UIKit)
private enum SupportImageUploader {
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
