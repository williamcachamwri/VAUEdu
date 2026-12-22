import Observation
import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking

enum TrainingDaysTab: String, CaseIterable, Hashable {
    case history
    case events
    case registered

    func title(language: AppLanguage) -> String {
        switch self {
        case .history: language == .en ? "History" : "Lịch sử"
        case .events: language == .en ? "Events" : "Sự kiện"
        case .registered: language == .en ? "Registered" : "Đã đăng ký"
        }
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
    var selectedTab: TrainingDaysTab = .history
    var selectedTermID: String?

    init(endpoints: NativePortalEndpoints) {
        self.endpoints = endpoints
    }

    var filteredRecords: [TrainingDayRecord] {
        guard let selectedTermID else { return overview.records }
        return overview.records.filter { $0.termID == selectedTermID }
    }

    func load(force: Bool = false) async {
        if !force, state == .loaded { return }
        if state == .idle { state = .loading }
        do {
            overview = try await endpoints.fetchTrainingDaysOverview()
            state = .loaded
            if overview.records.isEmpty && !overview.events.isEmpty && selectedTab == .history && !overview.isAuthenticated {
                selectedTab = .events
            }
        } catch {
            if overview.events.isEmpty && overview.records.isEmpty {
                state = .failed(error.localizedDescription)
            } else {
                state = .loaded
            }
        }
    }
}

public struct TrainingDaysView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: TrainingDaysStore
    private let language: AppLanguage
    private let onFocusRoom: ((String) -> Void)?

    @State private var hasAppeared = false
    @State private var expandedIDs: Set<String> = []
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

                    FlightSelector(TrainingDaysTab.allCases, value: $store.selectedTab) { tab in
                        tab.title(language: language)
                    }
                    .onChange(of: store.selectedTab) { _, _ in
                        hapticTick += 1
                    }
                    .vauEntrance(visible: hasAppeared, index: 1)

                    if store.selectedTab == .history, !store.overview.terms.isEmpty {
                        termFilterRail
                            .vauEntrance(visible: hasAppeared, index: 2)
                    }

                    tabContent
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
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
        .refreshable {
            await store.load(force: true)
        }
        .task {
            await store.load()
            hasAppeared = true
        }
    }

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
                    StatusPill(
                        overview.isAuthenticated
                            ? (language == .en ? "Synced" : "Đã đồng bộ")
                            : (language == .en ? "Public mode" : "Chế độ công khai"),
                        tone: overview.isAuthenticated ? .success : .neutral,
                        compact: true
                    )
                }

                HStack(alignment: .lastTextBaseline, spacing: VAUSpacing.xs) {
                    Text(formatDays(overview.totalDays))
                        .font(.system(size: 46, weight: .bold, design: .rounded).monospacedDigit())
                        .tracking(-1.0)
                        .foregroundStyle(palette.primaryInk)
                        .contentTransition(.numericText(value: overview.totalDays))
                        .animation(anim, value: overview.totalDays)

                    Text("/ \(formatDays(overview.requiredDays)) \(language == .en ? "days" : "ngày")")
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
                        label: language == .en ? "Activities" : "Hoạt động",
                        value: "\(overview.records.count)",
                        color: palette.accentBlue
                    )
                    ObsidianDivider(axis: .vertical).frame(height: 28)
                    heroStatColumn(
                        label: language == .en ? "Registered" : "Đã đăng ký",
                        value: "\(overview.registrations.count)",
                        color: palette.accentCopper
                    )
                    ObsidianDivider(axis: .vertical).frame(height: 28)
                    heroStatColumn(
                        label: language == .en ? "Open events" : "Sự kiện mở",
                        value: "\(overview.events.count)",
                        color: palette.success
                    )
                }
            }
        }
    }

    private func heroStatColumn(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.76)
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
                    store.selectedTermID = nil
                }

                ForEach(store.overview.terms) { term in
                    FlightFilter(
                        term.displayLabel,
                        selected: store.selectedTermID == term.id
                    ) {
                        hapticTick += 1
                        store.selectedTermID = term.id
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch store.selectedTab {
        case .history:
            let records = store.filteredRecords
            if records.isEmpty {
                VAUEmptyStateView(
                    systemImage: "flame",
                    title: language == .en ? "No training day records yet" : "Chưa có dữ liệu ngày rèn luyện",
                    message: store.overview.isAuthenticated
                        ? (language == .en ? "Completed activities will appear here." : "Các hoạt động bạn đã hoàn thành sẽ hiển thị tại đây.")
                        : (language == .en ? "Sign in again with your password to sync personal training days." : "Đăng xuất và đăng nhập lại bằng mật khẩu để đồng bộ lịch sử cá nhân.")
                )
            } else {
                LazyVStack(spacing: VAUSpacing.sm) {
                    ForEach(Array(records.enumerated()), id: \.element.id) { idx, record in
                        recordCard(record)
                            .vauEntrance(visible: hasAppeared, index: min(idx + 2, 6))
                    }
                }
            }

        case .events:
            if store.overview.events.isEmpty {
                VAUEmptyStateView(
                    systemImage: "calendar.badge.clock",
                    title: language == .en ? "No open events" : "Chưa có sự kiện đang mở"
                )
            } else {
                LazyVStack(spacing: VAUSpacing.sm) {
                    ForEach(Array(store.overview.events.enumerated()), id: \.element.id) { idx, event in
                        eventCard(event)
                            .vauEntrance(visible: hasAppeared, index: min(idx + 2, 6))
                    }
                }
            }

        case .registered:
            if store.overview.registrations.isEmpty {
                VAUEmptyStateView(
                    systemImage: "checklist",
                    title: language == .en ? "No registered events" : "Chưa đăng ký sự kiện nào",
                    message: language == .en
                        ? "Browse open events in the Events tab."
                        : "Xem các hoạt động đang mở đăng ký ở tab Sự kiện."
                )
            } else {
                LazyVStack(spacing: VAUSpacing.sm) {
                    ForEach(Array(store.overview.registrations.enumerated()), id: \.element.id) { idx, event in
                        eventCard(event)
                            .vauEntrance(visible: hasAppeared, index: min(idx + 2, 6))
                    }
                }
            }
        }
    }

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
                    "+\(formatDays(record.days))",
                    tone: .copper,
                    systemImage: "flame.fill",
                    compact: true
                )
            }
        }
    }

    private func eventCard(_ event: TrainingEventItem) -> some View {
        let isExpanded = expandedIDs.contains(event.id)
        let isOpen = event.status.uppercased().contains("OPEN") || event.status.uppercased().contains("REGISTER")

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                Button {
                    hapticTick += 1
                    withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                        if isExpanded {
                            expandedIDs.remove(event.id)
                        } else {
                            expandedIDs.insert(event.id)
                        }
                    }
                } label: {
                    HStack(alignment: .top, spacing: VAUSpacing.sm) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(event.title)
                                .vauTextStyle(.bodyMedium)
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.leading)
                                .lineLimit(isExpanded ? 5 : 2)
                                .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: VAUSpacing.xs) {
                                if let startAt = event.startAt {
                                    Label(
                                        startAt.formatted(date: .abbreviated, time: .shortened),
                                        systemImage: "clock"
                                    )
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.secondaryInk)
                                    .lineLimit(1)
                                }

                                if let days = event.trainingDays, days > 0 {
                                    Text("· +\(formatDays(days)) NRL")
                                        .vauTextStyle(.code)
                                        .foregroundStyle(palette.accentCopper)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .trailing, spacing: 6) {
                            StatusPill(
                                event.isRegistered
                                    ? (language == .en ? "Joined" : "Đã ĐK")
                                    : (isOpen ? (language == .en ? "Open" : "Đang mở") : event.status),
                                tone: event.isRegistered ? .success : (isOpen ? .blue : .neutral),
                                compact: true
                            )
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.tertiaryInk)
                                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if let location = event.location, !location.isEmpty {
                    HStack(spacing: VAUSpacing.xs) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(VAUType.footnote)
                            .foregroundStyle(palette.accentBlue)
                        Text(location)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(isExpanded ? 3 : 1)
                        Spacer(minLength: 4)
                        if let onFocusRoom, let roomCode = extractRoomCode(from: location) {
                            Button {
                                onFocusRoom(roomCode)
                            } label: {
                                Text(language == .en ? "Map" : "Bản đồ")
                                    .vauTextStyle(.code)
                                    .foregroundStyle(palette.accentBlue)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if isExpanded, let desc = event.description, !desc.isEmpty {
                    ObsidianDivider()
                    Text(desc)
                        .vauTextStyle(.callout)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let cap = event.capacity, cap > 0, let reg = event.registeredCount {
                    HStack(spacing: VAUSpacing.xs) {
                        RunwayProgress(CGFloat(reg) / CGFloat(cap), tint: palette.accentBlue)
                        Text("\(reg)/\(cap)")
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.tertiaryInk)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
        }
    }

    private var loadingSkeleton: some View {
        VStack(spacing: VAUSpacing.sm) {
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    VAUSkeletonBlock(width: 140, height: 14)
                    VAUSkeletonBlock(width: 110, height: 38)
                    VAUSkeletonBlock(height: 10)
                }
            }
            ForEach(0..<3, id: \.self) { _ in
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        VAUSkeletonBlock(height: 18)
                        VAUSkeletonBlock(width: 180, height: 13)
                    }
                }
            }
        }
    }

    private func formatDays(_ value: Double) -> String {
        value.rounded() == value ? "\(Int(value))" : String(format: "%.1f", value)
    }

    private func formatISODate(_ raw: String) -> String {
        if let date = FlexibleDateParser.parse(raw) {
            return date.formatted(date: .abbreviated, time: .omitted)
        }
        return String(raw.prefix(10))
    }

    private func extractRoomCode(from text: String) -> String? {
        let pattern = #/\b([A-HJ]\d{3})\b/#
        return text.firstMatch(of: pattern).map { String($0.output.1) }
    }
}
