import Observation
import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum TrainingDaysTab: String, CaseIterable, Hashable {
    case events
    case registered
    case history

    func title(language: AppLanguage) -> String {
        switch self {
        case .events: language == .en ? "Events" : "Sự kiện"
        case .registered: language == .en ? "Registered" : "Đã đăng ký"
        case .history: language == .en ? "History" : "Lịch sử NRL"
        }
    }
}

enum TrainingEventFilter: String, CaseIterable, Hashable {
    case all
    case open
    case upcoming
    case ongoing

    func title(language: AppLanguage) -> String {
        switch self {
        case .all: language == .en ? "All" : "Tất cả"
        case .open: language == .en ? "Open" : "Đang mở ĐK"
        case .upcoming: language == .en ? "Upcoming" : "Sắp mở"
        case .ongoing: language == .en ? "Live" : "Đang diễn ra"
        }
    }
}

enum TrainingDaysPresentation {
    static func formatDays(_ value: Double) -> String {
        value.rounded() == value ? "\(Int(value))" : String(format: "%.1f", value)
    }

    static func statusLabel(for event: TrainingEventItem, language: AppLanguage) -> String {
        if event.isRegistered {
            return language == .en ? "Registered" : "Đã đăng ký"
        }
        switch event.resolvedDisplayStatus {
        case "registration_open":
            if event.isFull {
                return language == .en ? "Full" : "Đã đầy"
            }
            return language == .en ? "Open" : "Đang mở ĐK"
        case "registration_upcoming":
            return language == .en ? "Upcoming" : "Sắp mở ĐK"
        case "ongoing":
            return language == .en ? "Ongoing" : "Đang diễn ra"
        case "finished":
            return language == .en ? "Finished" : "Đã kết thúc"
        case "archived":
            return language == .en ? "Archived" : "Đã lưu trữ"
        default:
            return language == .en ? "Closed" : "Đóng đăng ký"
        }
    }

    static func statusTone(for event: TrainingEventItem) -> StatusPillTone {
        if event.isRegistered { return .success }
        switch event.resolvedDisplayStatus {
        case "registration_open": return event.isFull ? .danger : .success
        case "registration_upcoming": return .copper
        case "ongoing": return .blue
        default: return .neutral
        }
    }

    static func extractRoomCode(from text: String) -> String? {
        let pattern = #/\b([A-HJ]\d{3})\b/#
        return text.firstMatch(of: pattern).map { String($0.output.1) }
    }
}

@Observable
final class TrainingDaysStore {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private let endpoints: NativePortalEndpoints

    private(set) var state: LoadState = .idle
    private(set) var overview = TrainingDaysOverview()
    private(set) var isRefreshingTerm = false

    var selectedTab: TrainingDaysTab = .events
    var selectedTermID: String?
    var selectedEventFilter: TrainingEventFilter = .all
    var eventSearchText: String = ""

    init(endpoints: NativePortalEndpoints) {
        self.endpoints = endpoints
    }

    var filteredEvents: [TrainingEventItem] {
        let query = eventSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return overview.events.filter { event in
            switch selectedEventFilter {
            case .all: break
            case .open:
                if event.resolvedDisplayStatus != "registration_open" { return false }
            case .upcoming:
                if event.resolvedDisplayStatus != "registration_upcoming" { return false }
            case .ongoing:
                if event.resolvedDisplayStatus != "ongoing" { return false }
            }
            guard !query.isEmpty else { return true }
            let hay = [event.title, event.location ?? "", event.description ?? ""].joined(separator: " ")
            return hay.localizedCaseInsensitiveContains(query)
        }
    }

    var openEventsCount: Int {
        overview.events.filter { $0.resolvedDisplayStatus == "registration_open" && !$0.isFull }.count
    }

    func load(force: Bool = false) async {
        if !force, state == .loaded { return }
        if state == .idle { state = .loading } else { isRefreshingTerm = true }
        defer { isRefreshingTerm = false }

        do {
            overview = try await endpoints.fetchTrainingDaysOverview(academicTermID: selectedTermID)
            state = .loaded
        } catch {
            if overview.events.isEmpty && overview.records.isEmpty {
                state = .failed(error.localizedDescription)
            } else {
                state = .loaded
            }
        }
    }

    func selectTerm(_ termID: String?) async {
        guard selectedTermID != termID else { return }
        selectedTermID = termID
        await load(force: true)
    }

    func fetchEventDetail(id: String) async throws -> TrainingEventItem {
        try await endpoints.fetchTrainingEventDetail(id: id)
    }

    func register(eventID: String, sessionIDs: [String]) async throws {
        try await endpoints.registerForTrainingEvent(id: eventID, sessionIDs: sessionIDs)
        await load(force: true)
    }

    func updateRegistration(eventID: String, sessionIDs: [String]) async throws {
        try await endpoints.updateTrainingEventRegistration(id: eventID, sessionIDs: sessionIDs)
        await load(force: true)
    }

    func cancelRegistration(eventID: String) async throws {
        try await endpoints.cancelTrainingEventRegistration(id: eventID)
        await load(force: true)
    }

    func fetchCheckInQR(eventID: String) async throws -> String {
        try await endpoints.fetchTrainingEventCheckInQR(id: eventID)
    }
}

public struct TrainingDaysView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: TrainingDaysStore
    private let platformBridge: any PlatformBridge
    private let language: AppLanguage
    private let onFocusRoom: ((String) -> Void)?

    @State private var hasAppeared = false
    @State private var selectedEvent: TrainingEventItem?
    @State private var qrSheetEvent: TrainingEventItem?
    @State private var toastMessage: String?
    @State private var hapticTick = 0

    public init(
        environment: AppEnvironment,
        platformBridge: any PlatformBridge,
        language: AppLanguage = .vi,
        onFocusRoom: ((String) -> Void)? = nil
    ) {
        let endpoints = NativePortalEndpoints(
            environment: environment,
            cookieProvider: { scope, force in
                try await platformBridge.acquirePortalCookieHeader(for: scope, forceRefresh: force)
            }
        )
        self._store = State(initialValue: TrainingDaysStore(endpoints: endpoints))
        self.platformBridge = platformBridge
        self.language = language
        self.onFocusRoom = onFocusRoom
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                FlightHeading(
                    language == .en ? "Training Days" : "Ngày rèn luyện",
                    symbol: "flame"
                )

                switch store.state {
                case .idle, .loading:
                    loadingSkeleton
                case let .failed(message):
                    VAUErrorRetryView(
                        title: L10n.string("common.error", language: language),
                        message: message,
                        retryTitle: L10n.string("common.retry", language: language)
                    ) {
                        Task { await store.load(force: true) }
                    }
                case .loaded:
                    heroLedgerCard
                        .vauEntrance(visible: hasAppeared, index: 0)

                    if !store.overview.terms.isEmpty {
                        termFilterRail
                            .vauEntrance(visible: hasAppeared, index: 1)
                    }

                    FlightSelector(TrainingDaysTab.allCases, value: $store.selectedTab) { tab in
                        tab.title(language: language)
                    }
                    .onChange(of: store.selectedTab) { _, _ in
                        hapticTick += 1
                    }
                    .vauEntrance(visible: hasAppeared, index: 2)

                    tabContent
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
        .sheet(item: $selectedEvent) { event in
            TrainingEventDetailSheet(
                initialEvent: event,
                store: store,
                platformBridge: platformBridge,
                language: language,
                onFocusRoom: onFocusRoom,
                onToast: { msg in showToast(msg) }
            )
        }
        .sheet(item: $qrSheetEvent) { event in
            TrainingCheckInQRSheet(
                event: event,
                store: store,
                platformBridge: platformBridge,
                language: language
            )
        }
    }

    // MARK: - Hero Ledger

    private var heroLedgerCard: some View {
        let overview = store.overview
        let fraction = overview.completionFraction
        let pct = Int((fraction * 100).rounded())
        let anim = VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion)

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                HStack(alignment: .center, spacing: VAUSpacing.xs) {
                    Text(language == .en ? "CUMULATIVE TRAINING DAYS" : "TỔNG NGÀY RÈN LUYỆN")
                        .font(VAUType.code)
                        .tracking(0.8)
                        .foregroundStyle(palette.secondaryInk)
                    Spacer(minLength: VAUSpacing.xs)
                    if store.isRefreshingTerm {
                        ProgressView().controlSize(.mini)
                    } else {
                        StatusPill(
                            overview.isAuthenticated
                                ? (language == .en ? "Synced" : "Đã đồng bộ")
                                : (language == .en ? "Public" : "Công khai"),
                            tone: overview.isAuthenticated ? .success : .neutral,
                            compact: true
                        )
                    }
                }

                HStack(alignment: .lastTextBaseline, spacing: VAUSpacing.xs) {
                    Text(TrainingDaysPresentation.formatDays(overview.totalDays))
                        .font(.system(size: 46, weight: .bold, design: .rounded).monospacedDigit())
                        .tracking(-1.0)
                        .foregroundStyle(palette.primaryInk)
                        .contentTransition(.numericText(value: overview.totalDays))
                        .animation(anim, value: overview.totalDays)

                    Text("/ \(TrainingDaysPresentation.formatDays(overview.requiredDays)) \(language == .en ? "days" : "ngày")")
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.tertiaryInk)

                    Spacer(minLength: VAUSpacing.xs)

                    Text("\(pct)%")
                        .vauTextStyle(.metricCompact)
                        .foregroundStyle(palette.accentCopper)
                        .contentTransition(.numericText(value: Double(pct)))
                }

                RunwayProgress(fraction)

                TicketSeam().padding(.horizontal, -VAUSpacing.md)

                HStack(spacing: VAUSpacing.xs) {
                    heroStatColumn(
                        label: language == .en ? "Events" : "Từ sự kiện",
                        value: TrainingDaysPresentation.formatDays(overview.pointsFromEvents),
                        color: palette.accentBlue
                    )
                    ObsidianDivider(axis: .vertical).frame(height: 28)
                    heroStatColumn(
                        label: language == .en ? "Imported" : "Quy đổi",
                        value: TrainingDaysPresentation.formatDays(overview.importedPoints),
                        color: palette.accentCopper
                    )
                    ObsidianDivider(axis: .vertical).frame(height: 28)
                    heroStatColumn(
                        label: language == .en ? "Joined" : "Đã ĐK",
                        value: "\(overview.registrations.count)",
                        color: palette.primaryInk
                    )
                    ObsidianDivider(axis: .vertical).frame(height: 28)
                    heroStatColumn(
                        label: language == .en ? "Open" : "Đang mở",
                        value: "\(store.openEventsCount)",
                        color: palette.success
                    )
                }
            }
        }
    }

    private func heroStatColumn(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .vauTextStyle(.timestamp)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(value)
                .vauTextStyle(.metricCompact)
                .foregroundStyle(color)
                .lineLimit(1)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var termFilterRail: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: VAUSpacing.xs) {
                FlightFilter(
                    language == .en ? "All terms" : "Tất cả kỳ",
                    selected: store.selectedTermID == nil
                ) {
                    hapticTick += 1
                    Task { await store.selectTerm(nil) }
                }

                ForEach(store.overview.terms) { term in
                    FlightFilter(
                        term.displayLabel,
                        selected: store.selectedTermID == term.id
                    ) {
                        hapticTick += 1
                        Task { await store.selectTerm(term.id) }
                    }
                }
            }
        }
    }

    // MARK: - Tabs

    @ViewBuilder
    private var tabContent: some View {
        switch store.selectedTab {
        case .events:
            eventsTabContent
        case .registered:
            registeredTabContent
        case .history:
            historyTabContent
        }
    }

    @ViewBuilder
    private var eventsTabContent: some View {
        searchField(
            placeholder: language == .en ? "Search events, venue..." : "Tìm sự kiện, hội trường, hoạt động...",
            text: $store.eventSearchText
        )

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: VAUSpacing.xs) {
                ForEach(TrainingEventFilter.allCases, id: \.self) { filter in
                    FlightFilter(filter.title(language: language), selected: store.selectedEventFilter == filter) {
                        hapticTick += 1
                        store.selectedEventFilter = filter
                    }
                }
            }
        }

        let list = store.filteredEvents
        if list.isEmpty {
            VAUEmptyStateView(
                systemImage: "calendar.badge.clock",
                title: language == .en ? "No matching events" : "Chưa có sự kiện phù hợp",
                message: language == .en
                    ? "Try switching academic term or clearing the filter."
                    : "Thử chọn tất cả học kỳ hoặc kéo xuống để làm mới."
            )
        } else {
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(Array(list.enumerated()), id: \.element.id) { idx, event in
                    eventCard(event, showQuickQR: event.isRegistered)
                        .vauEntrance(visible: hasAppeared, index: min(idx + 2, 6))
                }
            }
        }
    }

    @ViewBuilder
    private var registeredTabContent: some View {
        if !store.overview.registrations.isEmpty {
            MetricStrip(
                items: [
                    MetricTileItem(
                        id: "nrl-reg-total",
                        label: language == .en ? "Registered" : "Đã đăng ký",
                        value: "\(store.overview.registrations.count)",
                        tone: .blue
                    ),
                    MetricTileItem(
                        id: "nrl-reg-in",
                        label: language == .en ? "Checked In" : "Đã check-in",
                        value: "\(store.overview.checkedInCount)",
                        tone: .success
                    ),
                    MetricTileItem(
                        id: "nrl-reg-wait",
                        label: language == .en ? "Pending" : "Chưa check-in",
                        value: "\(store.overview.notCheckedInCount)",
                        tone: .copper
                    ),
                ],
                style: .dividedCard,
                compact: true
            )
        }

        if store.overview.registrations.isEmpty {
            VAUEmptyStateView(
                systemImage: "checklist",
                title: language == .en ? "No registered events" : "Chưa đăng ký sự kiện nào",
                message: language == .en
                    ? "Browse open events in the Events tab and tap to pick sessions."
                    : "Mở tab Sự kiện để xem các hoạt động đang mở và chọn buổi tham gia.",
                actionTitle: language == .en ? "Browse Events" : "Xem sự kiện đang mở"
            ) {
                store.selectedTab = .events
            }
        } else {
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(Array(store.overview.registrations.enumerated()), id: \.element.id) { idx, event in
                    eventCard(event, showQuickQR: true)
                        .vauEntrance(visible: hasAppeared, index: min(idx + 2, 6))
                }
            }
        }
    }

    @ViewBuilder
    private var historyTabContent: some View {
        if !store.overview.importedSources.isEmpty {
            SectionHeader(
                language == .en ? "Imported / Converted Points" : "Ngày rèn luyện quy đổi",
                subtitle: "+\(TrainingDaysPresentation.formatDays(store.overview.importedPoints))"
            )
            ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                VStack(spacing: 0) {
                    ForEach(Array(store.overview.importedSources.enumerated()), id: \.element.id) { idx, src in
                        if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                        HStack(spacing: VAUSpacing.sm) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(src.title)
                                    .vauTextStyle(.subheadline)
                                    .foregroundStyle(palette.primaryInk)
                                if let term = src.termLabel, !term.isEmpty {
                                    Text(term)
                                        .vauTextStyle(.timestamp)
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            StatusPill(
                                "+\(TrainingDaysPresentation.formatDays(src.days))",
                                tone: .copper,
                                compact: true
                            )
                        }
                        .padding(.horizontal, VAUSpacing.md)
                        .padding(.vertical, VAUSpacing.sm)
                    }
                }
            }
        }

        if store.overview.records.isEmpty {
            VAUEmptyStateView(
                systemImage: "flame",
                title: language == .en ? "No completed activities yet" : "Chưa có hoạt động đã ghi nhận",
                message: store.overview.isAuthenticated
                    ? (language == .en
                        ? "After checking in (and checking out if required), points appear here automatically."
                        : "Sau khi check-in (và check-out nếu sự kiện yêu cầu), ngày rèn luyện sẽ tự động cập nhật tại đây.")
                    : (language == .en
                        ? "Sign in again with your password to sync personal training days."
                        : "Đăng xuất và đăng nhập lại bằng mật khẩu để đồng bộ lịch sử cá nhân.")
            )
        } else {
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(Array(store.overview.records.enumerated()), id: \.element.id) { idx, record in
                    recordCard(record)
                        .vauEntrance(visible: hasAppeared, index: min(idx + 2, 6))
                }
            }
        }
    }

    // MARK: - Cards

    private func recordCard(_ record: TrainingDayRecord) -> some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            HStack(alignment: .center, spacing: VAUSpacing.sm) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.title)
                        .vauTextStyle(.bodyMedium)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 6) {
                        if let term = record.termLabel, !term.isEmpty {
                            Text(term)
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.secondaryInk)
                        }
                        if let date = record.dateText, !date.isEmpty {
                            Text("· \(formatISODate(date))")
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.tertiaryInk)
                        }
                    }

                    if let location = record.location, !location.isEmpty {
                        Label(location, systemImage: "mappin.and.ellipse")
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                StatusPill(
                    "+\(TrainingDaysPresentation.formatDays(record.days))",
                    tone: .copper,
                    systemImage: "flame.fill",
                    compact: true
                )
            }
        }
    }

    private func eventCard(_ event: TrainingEventItem, showQuickQR: Bool) -> some View {
        Button {
            hapticTick += 1
            selectedEvent = event
        } label: {
            ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                VStack(alignment: .leading, spacing: 0) {
                    if let imageURL = event.imageURL {
                        AsyncImage(url: imageURL) { phase in
                            switch phase {
                            case let .success(img):
                                img
                                    .resizable()
                                    .scaledToFill()
                            default:
                                Rectangle()
                                    .fill(palette.elevatedSurface)
                                    .overlay {
                                        Image(systemName: "flame")
                                            .font(.title2)
                                            .foregroundStyle(palette.tertiaryInk.opacity(0.4))
                                    }
                            }
                        }
                        .frame(height: 138)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(
                            UnevenRoundedRectangle(
                                topLeadingRadius: VAURadius.card,
                                bottomLeadingRadius: 0,
                                bottomTrailingRadius: 0,
                                topTrailingRadius: VAURadius.card,
                                style: .continuous
                            )
                        )
                    }

                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        HStack(spacing: VAUSpacing.xs) {
                            StatusPill(
                                TrainingDaysPresentation.statusLabel(for: event, language: language),
                                tone: TrainingDaysPresentation.statusTone(for: event),
                                compact: true
                            )
                            if let days = event.trainingDays, days > 0 {
                                StatusPill(
                                    "+\(TrainingDaysPresentation.formatDays(days)) NRL",
                                    tone: .copper,
                                    compact: true
                                )
                            }
                            if event.requiresCheckout {
                                StatusPill(
                                    language == .en ? "Check-out req." : "Bắt buộc Check-out",
                                    tone: .blue,
                                    compact: true
                                )
                            }
                            Spacer(minLength: 0)
                        }

                        Text(event.title)
                            .vauTextStyle(.bodyMedium)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        if let startAt = event.startAt {
                            Label(
                                startAt.formatted(date: .abbreviated, time: .shortened),
                                systemImage: "calendar.badge.clock"
                            )
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                        }

                        if let location = event.location, !location.isEmpty {
                            Label(location, systemImage: "mappin.and.ellipse")
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                        }

                        if let cap = event.capacity, cap > 0, let reg = event.registeredCount {
                            HStack(spacing: VAUSpacing.xs) {
                                RunwayProgress(
                                    CGFloat(reg) / CGFloat(cap),
                                    tint: event.isFull ? palette.danger : palette.accentBlue
                                )
                                Text("\(reg)/\(cap)")
                                    .vauTextStyle(.code)
                                    .foregroundStyle(event.isFull ? palette.danger : palette.tertiaryInk)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(.top, 2)
                        }

                        if showQuickQR {
                            ObsidianDivider()
                            HStack(spacing: VAUSpacing.xs) {
                                if let reg = event.myRegistration {
                                    let denom = max(1, reg.registeredSessionIDs.count)
                                    StatusPill(
                                        reg.checkedInCount > 0
                                            ? "Check-in \(reg.checkedInCount)/\(denom)"
                                            : (language == .en ? "Not checked in" : "Chưa check-in"),
                                        tone: reg.checkedInCount > 0 ? .success : .neutral,
                                        compact: true
                                    )
                                }
                                Spacer()
                                Button {
                                    hapticTick += 1
                                    qrSheetEvent = event
                                } label: {
                                    Label(language == .en ? "QR Pass" : "Mã QR check-in", systemImage: "qrcode")
                                        .vauTextStyle(.footnoteMedium)
                                        .foregroundStyle(palette.accentBlue)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(palette.subtleBlueFill, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(VAUSpacing.md)
                }
            }
        }
        .buttonStyle(.obsidianPressable)
    }

    private func searchField(placeholder: String, text: Binding<String>) -> some View {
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

    private var loadingSkeleton: some View {
        VStack(spacing: VAUSpacing.sm) {
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    VAUSkeletonBlock(width: 150, height: 14)
                    VAUSkeletonBlock(width: 110, height: 40)
                    VAUSkeletonBlock(height: 10)
                }
            }
            ForEach(0..<3, id: \.self) { _ in
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        VAUSkeletonBlock(height: 110)
                        VAUSkeletonBlock(height: 18)
                        VAUSkeletonBlock(width: 180, height: 13)
                    }
                }
            }
        }
    }

    private func formatISODate(_ raw: String) -> String {
        if let date = FlexibleDateParser.parse(raw) {
            return date.formatted(date: .abbreviated, time: .omitted)
        }
        return String(raw.prefix(10))
    }

    private func showToast(_ message: String) {
        withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
            toastMessage = message
        }
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            if toastMessage == message {
                withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                    toastMessage = nil
                }
            }
        }
    }
}

// MARK: - Event Detail & Session Registration Sheet

private struct TrainingEventDetailSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let initialEvent: TrainingEventItem
    let store: TrainingDaysStore
    let platformBridge: any PlatformBridge
    let language: AppLanguage
    let onFocusRoom: ((String) -> Void)?
    let onToast: (String) -> Void

    @State private var event: TrainingEventItem
    @State private var isLoading = true
    @State private var selectedSessionIDs: Set<String> = []
    @State private var isMutating = false
    @State private var actionError: String?
    @State private var showsCancelConfirm = false
    @State private var showsQRSheet = false

    init(
        initialEvent: TrainingEventItem,
        store: TrainingDaysStore,
        platformBridge: any PlatformBridge,
        language: AppLanguage,
        onFocusRoom: ((String) -> Void)?,
        onToast: @escaping (String) -> Void
    ) {
        self.initialEvent = initialEvent
        self.store = store
        self.platformBridge = platformBridge
        self.language = language
        self.onFocusRoom = onFocusRoom
        self.onToast = onToast
        self._event = State(initialValue: initialEvent)
        self._selectedSessionIDs = State(initialValue: Set(initialEvent.myRegistration?.registeredSessionIDs ?? []))
    }

    private var registeredSet: Set<String> {
        Set(event.myRegistration?.registeredSessionIDs ?? [])
    }

    private var hasSessionChanges: Bool {
        selectedSessionIDs != registeredSet
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: VAUSpacing.md) {
                        if let imageURL = event.imageURL {
                            AsyncImage(url: imageURL) { phase in
                                if case let .success(img) = phase {
                                    img.resizable().scaledToFill()
                                } else {
                                    palette.elevatedSurface
                                }
                            }
                            .frame(height: 184)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous))
                        }

                        summaryCard
                        sessionsSection

                        if let desc = event.description, !desc.isEmpty {
                            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                SectionHeader(language == .en ? "Details" : "Thông tin chương trình")
                                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                                    Text(desc)
                                        .vauTextStyle(.callout)
                                        .foregroundStyle(palette.primaryInk)
                                        .textSelection(.enabled)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }

                        if let actionError {
                            ObsidianCard(
                                padding: VAUSpacing.sm,
                                cornerRadius: VAURadius.control,
                                elevated: true,
                                borderColor: palette.danger.opacity(0.35)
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
                    }
                    .padding(VAUSpacing.md)
                }

                bottomActionBar
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "Event Detail" : "Chi tiết sự kiện")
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
                await reloadDetail()
            }
            .sheet(isPresented: $showsQRSheet) {
                TrainingCheckInQRSheet(
                    event: event,
                    store: store,
                    platformBridge: platformBridge,
                    language: language
                )
            }
            .confirmationDialog(
                language == .en ? "Cancel registration?" : "Hủy đăng ký sự kiện?",
                isPresented: $showsCancelConfirm,
                titleVisibility: .visible
            ) {
                Button(language == .en ? "Cancel Registration" : "Xác nhận hủy đăng ký", role: .destructive) {
                    Task { await performCancel() }
                }
                Button(L10n.string("common.cancel", language: language), role: .cancel) {}
            } message: {
                Text(
                    language == .en
                        ? "Your reserved session slot(s) will be released."
                        : "Chỗ đăng ký của bạn cho sự kiện này sẽ được nhả lại cho sinh viên khác."
                )
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var summaryCard: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(spacing: VAUSpacing.xs) {
                    StatusPill(
                        TrainingDaysPresentation.statusLabel(for: event, language: language),
                        tone: TrainingDaysPresentation.statusTone(for: event),
                        compact: true
                    )
                    if let days = event.trainingDays, days > 0 {
                        StatusPill(
                            "+\(TrainingDaysPresentation.formatDays(days)) NRL",
                            tone: .copper,
                            compact: true
                        )
                    }
                    if event.requiresCheckout {
                        StatusPill(
                            language == .en ? "Check-out req." : "Bắt buộc Check-out",
                            tone: .blue,
                            compact: true
                        )
                    }
                    Spacer()
                }

                Text(event.title)
                    .vauTextStyle(.title)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                ObsidianDivider()

                VStack(alignment: .leading, spacing: 6) {
                    if let start = event.startAt {
                        let endText = event.endAt.map { " – \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""
                        detailRow(
                            icon: "calendar",
                            label: language == .en ? "Schedule" : "Diễn ra",
                            value: "\(start.formatted(date: .abbreviated, time: .shortened))\(endText)"
                        )
                    }
                    if let open = event.registrationOpenAt, let close = event.registrationCloseAt {
                        detailRow(
                            icon: "clock",
                            label: language == .en ? "Registration" : "Mở đăng ký",
                            value: "\(open.formatted(date: .abbreviated, time: .shortened)) – \(close.formatted(date: .abbreviated, time: .shortened))"
                        )
                    }
                    if let location = event.location, !location.isEmpty {
                        HStack(alignment: .top, spacing: VAUSpacing.xs) {
                            detailRow(
                                icon: "mappin.and.ellipse",
                                label: language == .en ? "Venue" : "Địa điểm",
                                value: location
                            )
                            if let onFocusRoom, let room = TrainingDaysPresentation.extractRoomCode(from: location) {
                                Button {
                                    dismiss()
                                    onFocusRoom(room)
                                } label: {
                                    Text(room)
                                        .vauTextStyle(.code)
                                        .foregroundStyle(palette.accentBlue)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(palette.subtleBlueFill, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if let cap = event.capacity, cap > 0, let reg = event.registeredCount {
                        detailRow(
                            icon: "person.2",
                            label: language == .en ? "Slots" : "Số lượng",
                            value: "\(reg) / \(cap)"
                        )
                    }
                    if event.oneSessionPerStudent {
                        detailRow(
                            icon: "1.circle",
                            label: language == .en ? "Limit" : "Quy định",
                            value: language == .en ? "Select 1 session only" : "Mỗi sinh viên chỉ được chọn 1 buổi"
                        )
                    }
                }
            }
        }
    }

    private func detailRow(icon: String, label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: VAUSpacing.xs) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(palette.accentBlue)
                .frame(width: 18)
                .padding(.top, 2)
            Text(label)
                .vauTextStyle(.timestamp)
                .foregroundStyle(palette.tertiaryInk)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var sessionsSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(
                language == .en ? "Sessions" : "Chọn buổi tham gia",
                subtitle: isLoading ? nil : "\(event.sessions.count)"
            )

            if isLoading && event.sessions.isEmpty {
                ObsidianCard {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                }
            } else if event.sessions.isEmpty {
                ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control) {
                    Text(language == .en ? "No session schedule published." : "Chưa có lịch buổi chi tiết.")
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }
            } else {
                let attendanceMap = Dictionary(
                    (event.myRegistration?.attendances ?? []).map { ($0.sessionID, $0) },
                    uniquingKeysWith: { first, _ in first }
                )

                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        ForEach(Array(event.sessions.enumerated()), id: \.element.id) { idx, session in
                            if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                            sessionRow(session, attendance: attendanceMap[session.id])
                        }
                    }
                }
            }
        }
    }

    private func sessionRow(_ session: TrainingEventSession, attendance: TrainingSessionAttendance?) -> some View {
        let isSelected = selectedSessionIDs.contains(session.id)
        let wasRegistered = registeredSet.contains(session.id)
        let disabled = (!wasRegistered && session.isFull) || (!event.canRegister && !event.isRegistered)

        return Button {
            guard !disabled else { return }
            actionError = nil
            if isSelected {
                selectedSessionIDs.remove(session.id)
            } else {
                if event.oneSessionPerStudent {
                    selectedSessionIDs = [session.id]
                } else {
                    selectedSessionIDs.insert(session.id)
                }
            }
        } label: {
            HStack(alignment: .center, spacing: VAUSpacing.sm) {
                Image(
                    systemName: isSelected
                        ? (event.oneSessionPerStudent ? "largecircle.fill.circle" : "checkmark.circle.fill")
                        : "circle"
                )
                .font(.system(size: 19))
                .foregroundStyle(isSelected ? palette.accentBlue : palette.tertiaryInk)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: VAUSpacing.xs) {
                        Text("\(language == .en ? "Session" : "Buổi") \(session.sessionSlot)")
                            .vauTextStyle(.subheadline)
                            .foregroundStyle(palette.primaryInk)
                        if let date = session.date ?? session.startTime {
                            Text("· \(date.formatted(date: .abbreviated, time: .omitted))")
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                        }
                    }

                    if let start = session.startTime, let end = session.endTime {
                        Text("\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))")
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.tertiaryInk)
                    }

                    if let attendance {
                        HStack(spacing: 6) {
                            if let ci = attendance.checkinAt {
                                StatusPill(
                                    "Check-in \(ci.formatted(date: .omitted, time: .shortened))",
                                    tone: .success,
                                    compact: true
                                )
                            }
                            if event.requiresCheckout {
                                StatusPill(
                                    attendance.checkoutAt != nil
                                        ? "Check-out ✓"
                                        : (language == .en ? "No check-out" : "Chưa check-out"),
                                    tone: attendance.checkoutAt != nil ? .success : .copper,
                                    compact: true
                                )
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let cap = session.capacity, cap > 0 {
                    StatusPill(
                        session.isFull && !wasRegistered
                            ? (language == .en ? "Full" : "Hết chỗ")
                            : "\(session.registrationCount)/\(cap)",
                        tone: session.isFull && !wasRegistered ? .danger : .neutral,
                        compact: true
                    )
                }
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.vertical, 12)
            .background(isSelected ? palette.subtleBlueFill.opacity(0.55) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled && !wasRegistered ? 0.55 : 1)
    }

    private var bottomActionBar: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return VStack(spacing: VAUSpacing.xs) {
            ObsidianDivider()

            HStack(spacing: VAUSpacing.xs) {
                if event.isRegistered {
                    Button {
                        showsQRSheet = true
                    } label: {
                        Label(language == .en ? "Check-in QR" : "Mã QR check-in", systemImage: "qrcode")
                            .vauTextStyle(.subheadline)
                            .foregroundStyle(palette.onAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(palette.accentBlue, in: shape)
                    }
                    .buttonStyle(.obsidianPressable)

                    if hasSessionChanges && !selectedSessionIDs.isEmpty && event.canRegister {
                        Button {
                            Task { await performUpdate() }
                        } label: {
                            Group {
                                if isMutating {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text(language == .en ? "Save" : "Lưu buổi")
                                        .vauTextStyle(.subheadline)
                                }
                            }
                            .foregroundStyle(palette.accentBlue)
                            .padding(.horizontal, VAUSpacing.md)
                            .padding(.vertical, 12)
                            .background(palette.subtleBlueFill, in: shape)
                        }
                        .buttonStyle(.obsidianPressable)
                        .disabled(isMutating)
                    }

                    Button {
                        showsCancelConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.danger)
                            .frame(width: 46, height: 44)
                            .background(palette.danger.opacity(0.14), in: shape)
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(isMutating)
                    .accessibilityLabel(language == .en ? "Cancel registration" : "Hủy đăng ký")
                } else {
                    Button {
                        Task { await performRegister() }
                    } label: {
                        HStack(spacing: VAUSpacing.xs) {
                            if isMutating {
                                ProgressView().tint(palette.onAccent).controlSize(.small)
                            } else {
                                Image(systemName: "checkmark.seal")
                            }
                            Text(
                                !event.canRegister
                                    ? TrainingDaysPresentation.statusLabel(for: event, language: language)
                                    : (language == .en ? "Register Now" : "Đăng ký tham gia")
                            )
                            .vauTextStyle(.headline)
                        }
                        .foregroundStyle(event.canRegister ? palette.onAccent : palette.tertiaryInk)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(event.canRegister ? palette.accentBlue : palette.elevatedSurface, in: shape)
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(!event.canRegister || isMutating || isLoading)
                }
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.sm)
        }
        .background(palette.surface)
    }

    private func reloadDetail() async {
        isLoading = true
        defer { isLoading = false }
        if let fresh = try? await store.fetchEventDetail(id: initialEvent.id) {
            event = fresh
            if let existing = fresh.myRegistration?.registeredSessionIDs, !existing.isEmpty {
                selectedSessionIDs = Set(existing)
            } else if fresh.sessions.count == 1, let only = fresh.sessions.first, !only.isFull {
                selectedSessionIDs = [only.id]
            }
        }
    }

    private func performRegister() async {
        guard !selectedSessionIDs.isEmpty else {
            actionError = event.oneSessionPerStudent
                ? "Vui lòng chọn 1 buổi để đăng ký."
                : "Vui lòng chọn ít nhất 1 buổi để đăng ký."
            return
        }
        isMutating = true
        actionError = nil
        defer { isMutating = false }
        do {
            try await store.register(eventID: event.id, sessionIDs: Array(selectedSessionIDs))
            await reloadDetail()
            onToast(language == .en ? "Registered successfully" : "Đăng ký sự kiện thành công")
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func performUpdate() async {
        guard !selectedSessionIDs.isEmpty else { return }
        isMutating = true
        actionError = nil
        defer { isMutating = false }
        do {
            try await store.updateRegistration(eventID: event.id, sessionIDs: Array(selectedSessionIDs))
            await reloadDetail()
            onToast(language == .en ? "Sessions updated" : "Đã cập nhật buổi tham gia")
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func performCancel() async {
        isMutating = true
        actionError = nil
        defer { isMutating = false }
        do {
            try await store.cancelRegistration(eventID: event.id)
            selectedSessionIDs.removeAll()
            await reloadDetail()
            onToast(language == .en ? "Registration cancelled" : "Đã hủy đăng ký sự kiện")
        } catch {
            actionError = error.localizedDescription
        }
    }
}

// MARK: - Native Check-in QR Pass Sheet (Brightness Boosted)

private struct TrainingCheckInQRSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let event: TrainingEventItem
    let store: TrainingDaysStore
    let platformBridge: any PlatformBridge
    let language: AppLanguage

    @State private var payload: String?
    @State private var qrData: Data?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: VAUSpacing.md) {
                ObsidianCard(padding: VAUSpacing.lg, cornerRadius: VAURadius.card) {
                    VStack(spacing: VAUSpacing.md) {
                        Text(event.title)
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)

                        if isLoading {
                            ProgressView()
                                .frame(width: 220, height: 220)
                        } else if let errorMessage {
                            VAUErrorRetryView(
                                title: language == .en ? "QR unavailable" : "Chưa tải được mã QR",
                                message: errorMessage,
                                retryTitle: L10n.string("common.retry", language: language)
                            ) {
                                Task { await loadQR() }
                            }
                        } else if let qrData, let img = decodeQRImage(qrData) {
                            img
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 228, height: 228)
                                .padding(14)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        if let payload {
                            Text(payload)
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.accentBlue)
                        }

                        Text(
                            event.requiresCheckout
                                ? (language == .en
                                    ? "Show this QR code to staff for both check-in and check-out."
                                    : "Xuất trình mã QR này cho Ban tổ chức khi check-in và check-out.")
                                : (language == .en
                                    ? "Show this QR code to event staff to record attendance."
                                    : "Xuất trình mã QR này cho Ban tổ chức để điểm danh ghi nhận NRL.")
                        )
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }

                Spacer(minLength: 0)
            }
            .padding(VAUSpacing.md)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "Check-in QR" : "Mã QR điểm danh")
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
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func loadQR() async {
        isLoading = true
        errorMessage = nil
        do {
            let code = try await store.fetchCheckInQR(eventID: event.id)
            payload = code
            qrData = await platformBridge.generateQRCodePNGData(payload: code, pixelSize: 512)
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
