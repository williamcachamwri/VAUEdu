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
#endif

enum VoiceReplyFilter: String, CaseIterable, Hashable {
    case all
    case replied
    case unreplied

    var apiValue: String? {
        switch self {
        case .all: nil
        case .replied: "replied"
        case .unreplied: "unreplied"
        }
    }

    func title(language: AppLanguage) -> String {
        switch self {
        case .all: language == .en ? "All" : "Tất cả"
        case .replied: language == .en ? "Replied" : "Đã phản hồi"
        case .unreplied: language == .en ? "Pending" : "Chờ phản hồi"
        }
    }
}

@Observable
final class VoiceFeedbackStore {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private let endpoints: NativePortalEndpoints

    private(set) var state: LoadState = .idle
    private(set) var sidebar = VoiceSidebarSummary()
    private(set) var departments: [PortalDepartment] = []
    private(set) var topics: [VoiceFeedbackTopic] = []
    private(set) var posts: [VoiceFeedbackPost] = []
    private(set) var currentPage = 1
    private(set) var totalPages = 1
    private(set) var totalCount = 0
    private(set) var isLoadingMore = false
    private(set) var isSubmitting = false

    var searchQuery: String = ""
    var selectedReplyFilter: VoiceReplyFilter = .all
    var selectedDepartmentID: String?
    var selectedTopicID: String?

    private var fetchGeneration: UInt64 = 0

    init(endpoints: NativePortalEndpoints) {
        self.endpoints = endpoints
    }

    var hasNextPage: Bool { currentPage < totalPages }

    var hasActiveFilters: Bool {
        selectedDepartmentID != nil
            || selectedTopicID != nil
            || selectedReplyFilter != .all
            || !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var departmentRailItems: [(id: String, name: String)] {
        var result: [(id: String, name: String)] = []
        var seen: Set<String> = []
        for entry in sidebar.trending where entry.kind == "department" {
            if seen.insert(entry.id).inserted {
                result.append((entry.id, entry.name))
            }
        }
        for dept in departments where seen.insert(dept.id).inserted {
            result.append((dept.id, dept.name))
        }
        return Array(result.prefix(14))
    }

    func loadInitial() async {
        if state == .loaded { return }
        state = .loading
        async let sidebarTask = endpoints.fetchVoiceSidebar()
        async let deptsTask = endpoints.fetchVoiceDepartments()
        async let topicsTask = endpoints.fetchVoiceTopics()
        async let pageTask: Result<VoiceFeedbackPage, Error> = {
            do {
                return .success(try await endpoints.fetchVoiceForumPage(page: 1))
            } catch {
                return .failure(error)
            }
        }()

        let (sb, depts, tps, pageRes) = await (sidebarTask, deptsTask, topicsTask, pageTask)
        sidebar = sb
        departments = depts
        topics = tps
        switch pageRes {
        case let .success(page):
            posts = page.items
            currentPage = page.page
            totalPages = page.totalPages
            totalCount = page.total
            state = .loaded
        case let .failure(err):
            state = .failed(err.localizedDescription)
        }
    }

    func reloadForum() async {
        fetchGeneration &+= 1
        let gen = fetchGeneration
        if posts.isEmpty { state = .loading }
        do {
            let page = try await endpoints.fetchVoiceForumPage(
                page: 1,
                query: searchQuery,
                departmentID: selectedDepartmentID,
                topicID: selectedTopicID,
                replyStatus: selectedReplyFilter.apiValue
            )
            guard gen == fetchGeneration else { return }
            posts = page.items
            currentPage = page.page
            totalPages = page.totalPages
            totalCount = page.total
            state = .loaded
        } catch {
            guard gen == fetchGeneration else { return }
            if posts.isEmpty { state = .failed(error.localizedDescription) }
        }
    }

    func loadNextPage() async {
        guard hasNextPage, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let gen = fetchGeneration
        do {
            let page = try await endpoints.fetchVoiceForumPage(
                page: currentPage + 1,
                query: searchQuery,
                departmentID: selectedDepartmentID,
                topicID: selectedTopicID,
                replyStatus: selectedReplyFilter.apiValue
            )
            guard gen == fetchGeneration else { return }
            var seen = Set(posts.map(\.id))
            posts.append(contentsOf: page.items.filter { seen.insert($0.id).inserted })
            currentPage = page.page
            totalPages = page.totalPages
            totalCount = page.total
        } catch {}
    }

    @discardableResult
    func toggleReaction(on postID: String, type: VoiceReactionType) async -> VoiceFeedbackPost? {
        if let idx = posts.firstIndex(where: { $0.id == postID }) {
            let previous = posts[idx].myReaction?.uppercased()
            var nextCounts = posts[idx].reactionCounts
            if previous == type.rawValue {
                posts[idx].myReaction = nil
                if let prevCount = nextCounts[type.rawValue], prevCount > 1 {
                    nextCounts[type.rawValue] = prevCount - 1
                } else {
                    nextCounts.removeValue(forKey: type.rawValue)
                }
                posts[idx].totalReactions = max(0, posts[idx].totalReactions - 1)
            } else {
                if let previous {
                    if let prevCount = nextCounts[previous], prevCount > 1 {
                        nextCounts[previous] = prevCount - 1
                    } else {
                        nextCounts.removeValue(forKey: previous)
                    }
                } else {
                    posts[idx].totalReactions += 1
                }
                nextCounts[type.rawValue] = (nextCounts[type.rawValue] ?? 0) + 1
                posts[idx].myReaction = type.rawValue
            }
            posts[idx].reactionCounts = nextCounts
        }

        if let updated = try? await endpoints.toggleVoiceReaction(postID: postID, type: type.rawValue),
           let freshIdx = posts.firstIndex(where: { $0.id == postID })
        {
            posts[freshIdx].reactionCounts = updated.counts
            posts[freshIdx].totalReactions = updated.total
            posts[freshIdx].myReaction = updated.myReaction
            return posts[freshIdx]
        }
        return posts.first(where: { $0.id == postID })
    }

    func fetchDetail(for postID: String) async -> VoiceFeedbackPost? {
        try? await endpoints.fetchVoicePostDetail(id: postID)
    }

    func uploadImage(data: Data, filename: String, mimeType: String) async throws -> URL {
        try await endpoints.uploadVoiceFeedbackImage(data: data, filename: filename, mimeType: mimeType)
    }

    func submitFeedback(
        content: String,
        departmentIDs: [String],
        topicIDs: [String],
        imageURLs: [URL]
    ) async -> String? {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await endpoints.submitVoiceFeedback(
                content: content,
                departmentIDs: departmentIDs,
                topicIDs: topicIDs,
                imageURLs: imageURLs
            )
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

public struct VoiceFeedbackView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: VoiceFeedbackStore
    private let language: AppLanguage

    @State private var hasAppeared = false
    @State private var selectedPost: VoiceFeedbackPost?
    @State private var expandedReactionPostID: String?
    @State private var lightboxPayload: VoiceLightboxPayload?
    @State private var showsComposeSheet = false
    @State private var searchDebounce: Task<Void, Never>?
    @State private var showingFilters = false
    @State private var toasts = ToastQueue()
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
        self._store = State(initialValue: VoiceFeedbackStore(endpoints: endpoints))
        self.language = language
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                    FlightHeading(language == .en ? "Your Voice" : "Tiếng nói của bạn",
                                  symbol: "waveform.and.mic")
                    weeklyTelemetryStrip
                        .vauEntrance(visible: hasAppeared, index: 0)
                    trendingTopics
                    FlightSelector(VoiceReplyFilter.allCases, value: $store.selectedReplyFilter) { filter in
                        filter.title(language: language)
                    }
                    .onChange(of: store.selectedReplyFilter) { _, _ in
                        hapticTick += 1
                        Task { await store.reloadForum() }
                    }
                    .vauEntrance(visible: hasAppeared, index: 1)

                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        HStack(spacing: 8) {
                            inlineSearchField
                            Button {
                                withAnimation(reduceMotion ? nil : .snappy) { showingFilters.toggle() }
                            } label: {
                                let active = store.selectedDepartmentID != nil || store.selectedTopicID != nil
                                Image(systemName: active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                                    .frame(width: 32, height: 34)
                                    .foregroundStyle(active || showingFilters ? palette.accentBlue : palette.primaryInk)
                            }
                            .buttonStyle(.glass)
                            .accessibilityLabel(language == .vi ? "Bộ lọc" : "Filters")
                            .accessibilityValue(showingFilters ? (language == .vi ? "Mở" : "Open") : "")
                        }
                        if showingFilters || store.selectedDepartmentID != nil || store.selectedTopicID != nil {
                            filterDropdownRow
                                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -8)))
                        }
                    }
                    .vauEntrance(visible: hasAppeared, index: 2)

                    forumContent
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(palette.canvas.ignoresSafeArea())
        }
        .toastStack(toasts)
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onChange(of: store.searchQuery) { _, _ in
            searchDebounce?.cancel()
            searchDebounce = Task {
                try? await Task.sleep(for: .milliseconds(240))
                guard !Task.isCancelled else { return }
                await store.reloadForum()
            }
        }
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
        .refreshable {
            await store.reloadForum()
        }
        .task {
            await store.loadInitial()
            hasAppeared = true
        }
        .sheet(item: $selectedPost) { post in
            VoiceThreadDetailSheet(
                initialPost: post,
                store: store,
                language: language,
                onOpenImages: { urls, index in
                    lightboxPayload = VoiceLightboxPayload(urls: urls, index: index)
                }
            )
        }
        .sheet(isPresented: $showsComposeSheet) {
            VoiceComposeSheet(
                store: store,
                language: language,
                onSubmitted: {
                    toasts.show(
                        language == .en
                            ? "Feedback sent — awaiting moderation"
                            : "Đã gửi góp ý thành công — đang chờ duyệt hiển thị"
                    )
                    Task { await store.reloadForum() }
                }
            )
        }
        #if os(iOS)
        .fullScreenCover(item: $lightboxPayload) { payload in
            VoiceImageLightboxView(urls: payload.urls, initialIndex: payload.index)
        }
        #else
        .sheet(item: $lightboxPayload) { payload in
            VoiceImageLightboxView(urls: payload.urls, initialIndex: payload.index)
        }
        #endif
    }

    private var weeklyTelemetryStrip: some View {
        let stats = store.sidebar
        let vi = language == .vi
        let rate = min(100, max(0, stats.weekResponseRate)) / 100
        return ObsidianCard(padding: 18, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label(vi ? "Trong tuần" : "This week", systemImage: "calendar")
                        .font(.subheadline.weight(.medium)).foregroundStyle(palette.secondaryInk)
                    Spacer()
                    Button {
                        hapticTick += 1
                        showsComposeSheet = true
                    } label: {
                        Label(vi ? "Gửi góp ý" : "New post", systemImage: "square.and.pencil")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.obsidianPressable).foregroundStyle(palette.accentBlue)
                }
                HStack(alignment: .top, spacing: 6) {
                    weeklyFigure(vi ? "Góp ý mới" : "New posts", stats.weekNewCount.formatted(), palette.primaryInk)
                    Divider()
                    weeklyFigure(vi ? "Đã trả lời" : "Answered", stats.weekRespondedCount.formatted(), palette.accentBlue)
                    Divider()
                    weeklyFigure(vi ? "Tỉ lệ trả lời" : "Reply rate",
                                 stats.weekNewCount == 0 && stats.weekRespondedCount == 0 ? "—" :
                                    rate.formatted(.percent.precision(.fractionLength(0))), palette.success)
                }.fixedSize(horizontal: false, vertical: true)
                RunwayProgress(hasAppeared ? rate : 0, tint: palette.success)
                    .frame(height: 10).accessibilityHidden(true)
            }
        }
    }

    private func weeklyFigure(_ title: String, _ number: String, _ tone: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(number).font(.title2.bold().monospacedDigit()).foregroundStyle(tone)
                .contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.72)
            Text(title).font(.caption).foregroundStyle(palette.secondaryInk)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var trendingTopics: some View {
        let entries = store.sidebar.trending.filter { ["department", "topic"].contains($0.kind) }
        if !entries.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 9) {
                    ForEach(Array(entries.prefix(8).enumerated()), id: \.offset) { _, item in
                        let dept = item.kind == "department"
                        let active = (dept ? store.selectedDepartmentID : store.selectedTopicID) == item.id
                        Button {
                            hapticTick += 1
                            if dept { store.selectedDepartmentID = active ? nil : item.id }
                            else { store.selectedTopicID = active ? nil : item.id }
                            Task { await store.reloadForum() }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: dept ? "building.2" : "number")
                                Text(item.name).lineLimit(1)
                                Text(item.count.formatted()).monospacedDigit().opacity(0.78)
                            }
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(active ? palette.onAccent : palette.primaryInk)
                            .padding(.horizontal, 14).frame(minHeight: 42)
                            .background(active ? palette.accentBlue : palette.surface, in: Capsule())
                        }
                        .buttonStyle(.obsidianPressable)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
            }
        }
    }

    private var inlineSearchField: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return HStack(spacing: VAUSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .font(VAUType.footnote)
                .foregroundStyle(palette.tertiaryInk)
            TextField(
                language == .en ? "Search student feedback..." : "Tìm góp ý, câu hỏi sinh viên...",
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

    private var selectedDepartmentName: String? {
        guard let id = store.selectedDepartmentID else { return nil }
        return store.departmentRailItems.first(where: { $0.id == id })?.name
            ?? store.departments.first(where: { $0.id == id })?.name
    }

    private var selectedTopicName: String? {
        guard let id = store.selectedTopicID else { return nil }
        return store.topics.first(where: { $0.id == id })?.name
            ?? store.sidebar.trending.first(where: { $0.kind == "topic" && $0.id == id })?.name
    }

    private var trendingCountByID: [String: Int] {
        Dictionary(store.sidebar.trending.map { ($0.id, $0.count) }, uniquingKeysWith: { first, _ in first })
    }

    private var filterDropdownRow: some View {
        let counts = trendingCountByID
        let allDepts = store.departments.isEmpty
            ? store.departmentRailItems.map { PortalDepartment(id: $0.id, name: $0.name) }
            : store.departments

        return HStack(spacing: VAUSpacing.xs) {
            Menu {
                Section(language == .en ? "Department" : "Lọc theo phòng ban") {
                    Button {
                        hapticTick += 1
                        store.selectedDepartmentID = nil
                        Task { await store.reloadForum() }
                    } label: {
                        if store.selectedDepartmentID == nil {
                            Label(language == .en ? "All departments" : "Mọi phòng ban", systemImage: "checkmark")
                        } else {
                            Text(language == .en ? "All departments" : "Mọi phòng ban")
                        }
                    }

                    ForEach(allDepts) { dept in
                        let suffix = counts[dept.id].map { " (\($0))" } ?? ""
                        Button {
                            hapticTick += 1
                            store.selectedDepartmentID = dept.id
                            Task { await store.reloadForum() }
                        } label: {
                            if store.selectedDepartmentID == dept.id {
                                Label("\(dept.name)\(suffix)", systemImage: "checkmark")
                            } else {
                                Text("\(dept.name)\(suffix)")
                            }
                        }
                    }
                }
            } label: {
                filterDropdownCard(
                    eyebrow: language == .en ? "Department" : "Phòng ban",
                    value: selectedDepartmentName ?? (language == .en ? "All" : "Tất cả"),
                    systemImage: "building.2",
                    accent: palette.accentBlue,
                    active: store.selectedDepartmentID != nil
                )
            }
            .buttonStyle(.plain)

            if !store.topics.isEmpty {
                Menu {
                    Section(language == .en ? "Topic" : "Lọc theo chủ đề") {
                        Button {
                            hapticTick += 1
                            store.selectedTopicID = nil
                            Task { await store.reloadForum() }
                        } label: {
                            if store.selectedTopicID == nil {
                                Label(language == .en ? "All topics" : "Mọi chủ đề", systemImage: "checkmark")
                            } else {
                                Text(language == .en ? "All topics" : "Mọi chủ đề")
                            }
                        }

                        ForEach(store.topics) { topic in
                            let suffix = counts[topic.id].map { " (\($0))" } ?? ""
                            Button {
                                hapticTick += 1
                                store.selectedTopicID = topic.id
                                Task { await store.reloadForum() }
                            } label: {
                                if store.selectedTopicID == topic.id {
                                    Label("\(topic.name)\(suffix)", systemImage: "checkmark")
                                } else {
                                    Text("\(topic.name)\(suffix)")
                                }
                            }
                        }
                    }
                } label: {
                    filterDropdownCard(
                        eyebrow: language == .en ? "Topic" : "Chủ đề",
                        value: selectedTopicName ?? (language == .en ? "All" : "Tất cả"),
                        systemImage: "tag",
                        accent: palette.accentCopper,
                        active: store.selectedTopicID != nil
                    )
                }
                .buttonStyle(.plain)
            }

            if store.selectedDepartmentID != nil || store.selectedTopicID != nil {
                Button {
                    hapticTick += 1
                    store.selectedDepartmentID = nil
                    store.selectedTopicID = nil
                    Task { await store.reloadForum() }
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.secondaryInk)
                        .frame(width: 42, height: 48)
                        .background(palette.surface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                        }
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(language == .en ? "Reset filters" : "Đặt lại bộ lọc")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func filterDropdownCard(
        eyebrow: String,
        value: String,
        systemImage: String,
        accent: Color,
        active: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        return HStack(spacing: VAUSpacing.xs) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? accent : palette.secondaryInk)
                .frame(width: 28, height: 28)
                .background(
                    (active ? accent.opacity(0.16) : palette.elevatedSurface),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(eyebrow)
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(active ? accent : palette.tertiaryInk)
                    .lineLimit(1)
                Text(value)
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(active ? accent : palette.tertiaryInk)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(
            active ? accent.opacity(0.08) : palette.surface,
            in: shape
        )
        .overlay {
            shape.strokeBorder(
                active ? accent.opacity(0.4) : palette.hairline,
                lineWidth: active ? 1 : VAURadius.hairline
            )
        }
        .contentShape(shape)
    }

    @ViewBuilder
    private var forumContent: some View {
        switch store.state {
        case .idle, .loading:
            VStack(spacing: VAUSpacing.sm) {
                ForEach(0..<4, id: \.self) { _ in
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            VAUSkeletonBlock(width: 140, height: 14)
                            VAUSkeletonBlock(height: 16)
                            VAUSkeletonBlock(width: 210, height: 14)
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
                Task { await store.reloadForum() }
            }
        case .loaded:
            if store.posts.isEmpty {
                VAUEmptyStateView(
                    systemImage: "megaphone",
                    title: L10n.string("common.no_data", language: language)
                )
            } else {
                LazyVStack(spacing: VAUSpacing.sm) {
                    ForEach(Array(store.posts.enumerated()), id: \.element.id) { idx, post in
                        feedbackCard(post)
                            .vauEntrance(visible: hasAppeared, index: min(idx, 6))
                            .onAppear {
                                if idx >= store.posts.count - 4 {
                                    Task { await store.loadNextPage() }
                                }
                            }
                    }

                    if store.isLoadingMore {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .padding(.vertical, VAUSpacing.sm)
                    }
                }
            }
        }
    }

    private func feedbackCard(_ post: VoiceFeedbackPost) -> some View {
        let activeType = post.myReaction.flatMap { VoiceReactionType(rawValue: $0.uppercased()) }
        let isPickerOpen = expandedReactionPostID == post.id

        return ObsidianCard(padding: 16, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    hapticTick += 1
                    selectedPost = post
                } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            StudentAvatarView(imageData: nil, fullName: post.authorLabel, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(post.authorLabel).font(.subheadline.bold()).foregroundStyle(palette.primaryInk)
                                if let created = post.createdAt {
                                    Text(created, format: .relative(presentation: .named))
                                        .font(.caption).foregroundStyle(palette.secondaryInk)
                                }
                            }
                            Spacer(minLength: 4)
                            if let sla = post.slaLabel, !sla.isEmpty {
                                Text(sla).font(.caption.weight(.medium))
                                    .foregroundStyle(slaColor(post.slaTone)).lineLimit(2)
                            }
                        }
                        .multilineTextAlignment(.leading)

                        if !post.content.isEmpty {
                            Text(post.content)
                                .font(.body)
                                .lineSpacing(3)
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.leading)
                                .lineLimit(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if !post.departmentNames.isEmpty {
                            HStack(spacing: VAUSpacing.xs) {
                                if let firstDept = post.departmentNames.first {
                                    StatusPill(firstDept, tone: .blue, compact: true, flexible: true)
                                }
                                if post.departmentNames.count > 1 {
                                    Text("+\(post.departmentNames.count - 1)")
                                        .vauTextStyle(.code)
                                        .foregroundStyle(palette.tertiaryInk)
                                        .fixedSize()
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if let firstTopic = post.topicNames.first, !firstTopic.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "tag")
                                    .font(.system(size: 10, weight: .medium))
                                Text(firstTopic)
                                    .vauTextStyle(.timestamp)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            .foregroundStyle(palette.tertiaryInk)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !post.imageURLs.isEmpty {
                    VoiceInlineImageStrip(urls: post.imageURLs) { idx in
                        hapticTick += 1
                        lightboxPayload = VoiceLightboxPayload(urls: post.imageURLs, index: idx)
                    }
                }
                if let reply = post.replies.first, !reply.content.isEmpty {
                    Button { selectedPost = post } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reply.authorLabel).font(.caption.bold()).foregroundStyle(palette.accentBlue)
                            Text(reply.content).font(.subheadline).lineLimit(3).foregroundStyle(palette.secondaryInk)
                        }
                        .multilineTextAlignment(.leading)
                        .padding(.leading, 12)
                        .overlay(alignment: .leading) { Capsule().fill(palette.accentBlue).frame(width: 3) }
                    }.buttonStyle(.plain)
                }
                Divider()
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    HStack(spacing: VAUSpacing.sm) {
                        Button {
                            hapticTick += 1
                            let target = activeType ?? .like
                            Task { await store.toggleReaction(on: post.id, type: target) }
                        } label: {
                            HStack(spacing: 5) {
                                let topEmojis = topReactionEmojis(for: post)
                                if !topEmojis.isEmpty {
                                    Text(topEmojis.joined())
                                        .font(.system(size: 13))
                                } else {
                                    Image(systemName: activeType != nil ? "hand.thumbsup.fill" : "hand.thumbsup")
                                        .font(.system(size: 13, weight: .semibold))
                                }
                                Text("\(post.totalReactions)")
                                    .vauTextStyle(.code)
                                    .contentTransition(.numericText(value: Double(post.totalReactions)))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                (activeType != nil ? palette.accentBlue.opacity(0.16) : palette.elevatedSurface),
                                in: Capsule()
                            )
                            .foregroundStyle(activeType != nil ? palette.accentBlue : palette.secondaryInk)
                        }
                        .buttonStyle(.plain)

                        Button {
                            hapticTick += 1
                            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                                expandedReactionPostID = isPickerOpen ? nil : post.id
                            }
                        } label: {
                            Image(systemName: isPickerOpen ? "xmark.circle.fill" : "face.smiling")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(isPickerOpen ? palette.accentBlue : palette.tertiaryInk)
                                .frame(width: 28, height: 28)
                                .background(palette.elevatedSurface, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(language == .en ? "Choose reaction" : "Chọn cảm xúc")

                        Spacer(minLength: 4)

                        Button {
                            hapticTick += 1
                            selectedPost = post
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: post.replyCount > 0 ? "bubble.left.and.text.bubble.right.fill" : "bubble.left")
                                    .font(.system(size: 13))
                                Text(
                                    post.replyCount > 0
                                        ? "\(post.replyCount) \(language == .en ? "replies" : "phản hồi")"
                                        : (language == .en ? "Awaiting reply" : "Chờ phản hồi")
                                )
                                .vauTextStyle(.footnote)
                            }
                            .foregroundStyle(post.replyCount > 0 ? palette.success : palette.tertiaryInk)
                        }
                        .buttonStyle(.plain)
                    }

                    if isPickerOpen {
                        VoiceReactionPickerBar(
                            activeReaction: activeType,
                            counts: post.reactionCounts
                        ) { chosen in
                            hapticTick += 1
                            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                                expandedReactionPostID = nil
                            }
                            Task { await store.toggleReaction(on: post.id, type: chosen) }
                        }
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.82, anchor: .bottomLeading).combined(with: .opacity))
                    }
                }
            }
        }
    }

    private func topReactionEmojis(for post: VoiceFeedbackPost) -> [String] {
        let sorted = post.reactionCounts
            .filter { $0.value > 0 }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .compactMap { VoiceReactionType(rawValue: $0.key.uppercased())?.emoji }
        if !sorted.isEmpty {
            return Array(sorted.prefix(3))
        }
        if let active = post.myReaction.flatMap({ VoiceReactionType(rawValue: $0.uppercased()) }) {
            return [active.emoji]
        }
        return []
    }

    private func slaColor(_ tone: String?) -> Color {
        switch tone?.lowercased() {
        case "green": palette.success
        case "yellow", "amber", "orange": palette.warning
        case "red": palette.danger
        default: palette.tertiaryInk
        }
    }
}

// MARK: - Inline 7-Reaction Picker Bar

private struct VoiceReactionPickerBar: View {
    @Environment(\.vauPalette) private var palette
    let activeReaction: VoiceReactionType?
    let counts: [String: Int]
    let onSelect: (VoiceReactionType) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(VoiceReactionType.allCases, id: \.rawValue) { reaction in
                    let isSelected = activeReaction == reaction
                    let count = counts[reaction.rawValue] ?? 0
                    Button {
                        onSelect(reaction)
                    } label: {
                        HStack(spacing: 3) {
                            Text(reaction.emoji)
                                .font(.system(size: 16))
                            if count > 0 {
                                Text("\(count)")
                                    .vauTextStyle(.code)
                                    .foregroundStyle(isSelected ? palette.accentBlue : palette.secondaryInk)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? palette.accentBlue.opacity(0.18) : palette.elevatedSurface,
                            in: Capsule()
                        )
                        .overlay {
                            if isSelected {
                                Capsule().strokeBorder(palette.accentBlue.opacity(0.45), lineWidth: 1)
                            }
                        }
                    }
                    .buttonStyle(.obsidianPressable(scale: 0.92))
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - Inline Image Strip

private struct VoiceInlineImageStrip: View {
    @Environment(\.vauPalette) private var palette
    let urls: [URL]
    let onTap: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: VAUSpacing.xs) {
                ForEach(Array(urls.enumerated()), id: \.offset) { idx, url in
                    Button {
                        onTap(idx)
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
                                    Image(systemName: "photo")
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                            default:
                                ZStack {
                                    palette.elevatedSurface
                                    ProgressView().controlSize(.small)
                                }
                            }
                        }
                        .frame(width: urls.count == 1 ? 180 : 96, height: urls.count == 1 ? 124 : 96)
                        .clipShape(RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                        }
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }
    }
}

// MARK: - Thread Detail Sheet

private struct VoiceThreadDetailSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let initialPost: VoiceFeedbackPost
    let store: VoiceFeedbackStore
    let language: AppLanguage
    let onOpenImages: ([URL], Int) -> Void

    @State private var post: VoiceFeedbackPost
    @State private var isLoading = true
    @State private var hapticTick = 0

    init(
        initialPost: VoiceFeedbackPost,
        store: VoiceFeedbackStore,
        language: AppLanguage,
        onOpenImages: @escaping ([URL], Int) -> Void
    ) {
        self.initialPost = initialPost
        self.store = store
        self.language = language
        self.onOpenImages = onOpenImages
        self._post = State(initialValue: initialPost)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                            HStack {
                                Text(post.authorLabel)
                                    .vauTextStyle(.headline)
                                    .foregroundStyle(palette.primaryInk)
                                Spacer()
                                if let created = post.createdAt {
                                    Text(created.formatted(date: .abbreviated, time: .shortened))
                                        .vauTextStyle(.timestamp)
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                            }

                            if !post.content.isEmpty {
                                Text(post.content)
                                    .vauTextStyle(.body)
                                    .foregroundStyle(palette.primaryInk)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            if !post.imageURLs.isEmpty {
                                VoiceInlineImageStrip(urls: post.imageURLs) { idx in
                                    onOpenImages(post.imageURLs, idx)
                                }
                            }

                            if !post.departmentNames.isEmpty || !post.topicNames.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: VAUSpacing.xs) {
                                        ForEach(post.departmentNames, id: \.self) { name in
                                            StatusPill(name, tone: .blue, compact: true, flexible: true)
                                        }
                                        ForEach(post.topicNames, id: \.self) { name in
                                            StatusPill(name, tone: .neutral, compact: true, flexible: true)
                                        }
                                    }
                                }
                            }

                            ObsidianDivider()

                            VoiceReactionPickerBar(
                                activeReaction: post.myReaction.flatMap { VoiceReactionType(rawValue: $0.uppercased()) },
                                counts: post.reactionCounts
                            ) { reaction in
                                hapticTick += 1
                                Task {
                                    if let synced = await store.toggleReaction(on: post.id, type: reaction) {
                                        post.reactionCounts = synced.reactionCounts
                                        post.totalReactions = synced.totalReactions
                                        post.myReaction = synced.myReaction
                                    }
                                }
                            }
                        }
                    }

                    SectionHeader(
                        language == .en ? "Official Replies" : "Phản hồi từ Nhà trường",
                        subtitle: "\(post.replies.count)"
                    )

                    if isLoading && post.replies.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .padding(.vertical, VAUSpacing.md)
                    } else if post.replies.isEmpty {
                        VAUEmptyStateView(
                            systemImage: "clock.badge.questionmark",
                            title: language == .en ? "No reply yet" : "Chưa có phản hồi chính thức"
                        )
                    } else {
                        ForEach(post.replies) { reply in
                            ObsidianCard(
                                padding: VAUSpacing.md,
                                cornerRadius: VAURadius.card,
                                elevated: true,
                                borderColor: reply.isOfficialDepartment ? palette.accentBlue.opacity(0.32) : nil
                            ) {
                                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                    HStack {
                                        Label(
                                            reply.authorLabel,
                                            systemImage: reply.isOfficialDepartment ? "checkmark.seal.fill" : "person.fill"
                                        )
                                        .vauTextStyle(.footnoteMedium)
                                        .foregroundStyle(reply.isOfficialDepartment ? palette.accentBlue : palette.primaryInk)

                                        Spacer()

                                        if let date = reply.createdAt {
                                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                                .vauTextStyle(.timestamp)
                                                .foregroundStyle(palette.tertiaryInk)
                                        }
                                    }

                                    if !reply.content.isEmpty {
                                        Text(reply.content)
                                            .vauTextStyle(.callout)
                                            .foregroundStyle(palette.primaryInk)
                                            .textSelection(.enabled)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }

                                    if !reply.imageURLs.isEmpty {
                                        VoiceInlineImageStrip(urls: reply.imageURLs) { idx in
                                            onOpenImages(reply.imageURLs, idx)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "Feedback Detail" : "Chi tiết góp ý")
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
                isLoading = true
                if let detailed = await store.fetchDetail(for: initialPost.id) {
                    post = detailed
                }
                isLoading = false
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Compose Feedback Sheet (with Photo Uploads + Searchable Departments)

private struct VoiceComposeSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let store: VoiceFeedbackStore
    let language: AppLanguage
    let onSubmitted: () -> Void

    @State private var draftContent = ""
    @State private var draftDeptIDs: Set<String> = []
    @State private var draftTopicIDs: Set<String> = []
    @State private var departmentFilter = ""
    @State private var uploadedImageURLs: [URL] = []
    @State private var isUploadingImages = false
    @State private var draftError: String?
    @State private var hapticTick = 0
    #if canImport(PhotosUI) && os(iOS)
    @State private var photoPickerItems: [PhotosPickerItem] = []
    #endif

    private var filteredDepartments: [PortalDepartment] {
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(
            departmentFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        ).lowercased()
        guard !needle.isEmpty else { return store.departments }
        return store.departments.filter { dept in
            RoomCodeNormalizer.foldVietnameseDiacritics(dept.name).lowercased().contains(needle)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            Text(language == .en ? "Your Message" : "Nội dung góp ý / phản ánh")
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)

                            TextEditor(text: $draftContent)
                                .frame(minHeight: 130)
                                .scrollContentBackground(.hidden)
                                .padding(VAUSpacing.xs)
                                .background(
                                    palette.elevatedSurface,
                                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                )
                                .foregroundStyle(palette.primaryInk)

                            HStack {
                                Text("\(draftContent.trimmingCharacters(in: .whitespacesAndNewlines).count) \(language == .en ? "chars" : "ký tự")")
                                    .vauTextStyle(.code)
                                    .foregroundStyle(palette.tertiaryInk)
                                Spacer()
                                Text(language == .en ? "Min 10 characters" : "Tối thiểu 10 ký tự")
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.tertiaryInk)
                            }
                        }
                    }

                    // Photo attachments
                    #if canImport(PhotosUI) && os(iOS)
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                            HStack {
                                Text(language == .en ? "Photos (optional)" : "Ảnh minh họa (tùy chọn)")
                                    .vauTextStyle(.headline)
                                    .foregroundStyle(palette.primaryInk)
                                Spacer()
                                Text("\(uploadedImageURLs.count)/5")
                                    .vauTextStyle(.code)
                                    .foregroundStyle(palette.tertiaryInk)
                            }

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
                                                .frame(width: 74, height: 74)
                                                .clipShape(RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))

                                                Button {
                                                    uploadedImageURLs.remove(at: idx)
                                                } label: {
                                                    Image(systemName: "xmark.circle.fill")
                                                        .font(.system(size: 18))
                                                        .foregroundStyle(.white, palette.danger)
                                                }
                                                .offset(x: 4, y: -4)
                                            }
                                            .padding(.top, 4)
                                            .padding(.trailing, 4)
                                        }
                                    }
                                }
                            }

                            let attachmentTint = palette.accentBlue
                            let uploading = isUploadingImages
                            let uploadingTitle = language == .en ? "Uploading..." : "Đang tải ảnh lên..."
                            let attachmentTitle = language == .en ? "Attach photos" : "Thêm ảnh minh họa"
                            PhotosPicker(
                                selection: $photoPickerItems,
                                maxSelectionCount: max(1, 5 - uploadedImageURLs.count),
                                matching: .images
                            ) {
                                HStack(spacing: VAUSpacing.xs) {
                                    if uploading {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Image(systemName: "photo.badge.plus")
                                    }
                                    Text(
                                        uploading
                                            ? uploadingTitle
                                            : attachmentTitle
                                    )
                                    .font(.subheadline.weight(.medium))
                                }
                                .foregroundStyle(attachmentTint)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    attachmentTint.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                )
                            }
                            .disabled(isUploadingImages || uploadedImageURLs.count >= 5)
                            .onChange(of: photoPickerItems) { _, items in
                                guard !items.isEmpty else { return }
                                Task { await handlePickedPhotos(items) }
                            }
                        }
                    }
                    #endif

                    if !store.departments.isEmpty {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            SectionHeader(
                                language == .en ? "Recipient Department" : "Đơn vị tiếp nhận",
                                subtitle: draftDeptIDs.isEmpty ? nil : "\(draftDeptIDs.count)"
                            )

                            let searchShape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                            HStack(spacing: VAUSpacing.xs) {
                                Image(systemName: "magnifyingglass")
                                    .font(VAUType.footnote)
                                    .foregroundStyle(palette.tertiaryInk)
                                TextField(
                                    language == .en ? "Filter departments..." : "Tìm nhanh phòng ban / khoa...",
                                    text: $departmentFilter
                                )
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.primaryInk)
                            }
                            .padding(.horizontal, VAUSpacing.sm)
                            .padding(.vertical, 8)
                            .background(palette.elevatedSurface, in: searchShape)
                            .overlay { searchShape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline) }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: VAUSpacing.xs) {
                                    ForEach(filteredDepartments) { dept in
                                        let isOn = draftDeptIDs.contains(dept.id)
                                        FlightFilter(dept.name, selected: isOn) {
                                            hapticTick += 1
                                            if isOn { draftDeptIDs.remove(dept.id) } else { draftDeptIDs.insert(dept.id) }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if !store.topics.isEmpty {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            SectionHeader(
                                language == .en ? "Topic" : "Chủ đề",
                                subtitle: draftTopicIDs.isEmpty ? nil : "\(draftTopicIDs.count)"
                            )
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: VAUSpacing.xs) {
                                    ForEach(store.topics) { topic in
                                        let isOn = draftTopicIDs.contains(topic.id)
                                        FlightFilter(topic.name, selected: isOn) {
                                            hapticTick += 1
                                            if isOn { draftTopicIDs.remove(topic.id) } else { draftTopicIDs.insert(topic.id) }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if let draftError {
                        ObsidianCard(
                            padding: VAUSpacing.sm,
                            cornerRadius: VAURadius.control,
                            elevated: true,
                            borderColor: palette.danger.opacity(0.35)
                        ) {
                            HStack(spacing: VAUSpacing.xs) {
                                Image(systemName: "exclamationmark.triangle")
                                    .foregroundStyle(palette.danger)
                                Text(draftError)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.primaryInk)
                            }
                        }
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: VAUSpacing.xs) {
                            if store.isSubmitting {
                                ProgressView().tint(palette.onAccent).controlSize(.small)
                            }
                            Text(language == .en ? "Send Feedback" : "Gửi góp ý")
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
                    .disabled(store.isSubmitting || isUploadingImages)
                }
                .padding(VAUSpacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "New Feedback" : "Gửi góp ý mới")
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
            .vauSensoryFeedback(trigger: hapticTick, style: .selection)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func submit() async {
        let clean = draftContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 10 else {
            draftError = language == .en ? "Please enter at least 10 characters." : "Vui lòng nhập ít nhất 10 ký tự."
            return
        }
        draftError = nil
        if let err = await store.submitFeedback(
            content: clean,
            departmentIDs: Array(draftDeptIDs),
            topicIDs: Array(draftTopicIDs),
            imageURLs: uploadedImageURLs
        ) {
            draftError = err
        } else {
            onSubmitted()
            dismiss()
        }
    }

    #if canImport(PhotosUI) && os(iOS)
    private func handlePickedPhotos(_ items: [PhotosPickerItem]) async {
        isUploadingImages = true
        draftError = nil
        defer {
            isUploadingImages = false
            photoPickerItems = []
        }

        for item in items where uploadedImageURLs.count < 5 {
            do {
                guard let raw = try await item.loadTransferable(type: Data.self) else { continue }
                let prepared = VoiceImagePreparer.prepareJPEG(from: raw)
                let filename = "voice-\(Int(Date().timeIntervalSince1970))-\(Int.random(in: 100...999)).jpg"
                let url = try await store.uploadImage(data: prepared, filename: filename, mimeType: "image/jpeg")
                uploadedImageURLs.append(url)
            } catch {
                draftError = error.localizedDescription
            }
        }
    }
    #endif
}

// MARK: - Full-Screen Image Lightbox

private struct VoiceLightboxPayload: Identifiable {
    let id = UUID()
    let urls: [URL]
    let index: Int
}

private struct VoiceImageLightboxView: View {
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
private enum VoiceImagePreparer {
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
