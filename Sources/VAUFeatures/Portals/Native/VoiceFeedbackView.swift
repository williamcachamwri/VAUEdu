import Observation
import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking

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
    private(set) var submitNotice: String?

    var searchQuery: String = ""
    var selectedReplyFilter: VoiceReplyFilter = .all
    var selectedDepartmentID: String?

    private var fetchGeneration: UInt64 = 0

    init(endpoints: NativePortalEndpoints) {
        self.endpoints = endpoints
    }

    var hasNextPage: Bool { currentPage < totalPages }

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

    func toggleLike(on postID: String) async {
        guard let idx = posts.firstIndex(where: { $0.id == postID }) else { return }
        let wasLiked = posts[idx].myReaction != nil
        posts[idx].myReaction = wasLiked ? nil : "LIKE"
        posts[idx].totalReactions = max(0, posts[idx].totalReactions + (wasLiked ? -1 : 1))

        if let updated = try? await endpoints.toggleVoiceReaction(postID: postID, type: "LIKE"),
           let freshIdx = posts.firstIndex(where: { $0.id == postID })
        {
            posts[freshIdx].totalReactions = updated.total
            posts[freshIdx].myReaction = updated.myReaction
        }
    }

    func fetchDetail(for postID: String) async -> VoiceFeedbackPost? {
        try? await endpoints.fetchVoicePostDetail(id: postID)
    }

    func submitFeedback(content: String, departmentIDs: [String], topicIDs: [String]) async -> String? {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await endpoints.submitVoiceFeedback(
                content: content,
                departmentIDs: departmentIDs,
                topicIDs: topicIDs
            )
            submitNotice = "Đã gửi góp ý thành công — đang chờ duyệt hiển thị."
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
    @State private var loadedDetailPost: VoiceFeedbackPost?
    @State private var isLoadingDetail = false
    @State private var showsComposeSheet = false
    @State private var searchDebounce: Task<Void, Never>?
    @State private var hapticTick = 0

    // Compose sheet state
    @State private var draftContent = ""
    @State private var draftDeptIDs: Set<String> = []
    @State private var draftTopicIDs: Set<String> = []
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
        self._store = State(initialValue: VoiceFeedbackStore(endpoints: endpoints))
        self.language = language
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                FlightHeading(
                    language == .en ? "Your Voice" : "Tiếng nói của bạn",
                    symbol: "megaphone"
                )

                if let notice = store.submitNotice {
                    ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control, elevated: true, borderColor: palette.success.opacity(0.35)) {
                        HStack(spacing: VAUSpacing.xs) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(palette.success)
                            Text(notice)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.primaryInk)
                        }
                    }
                }

                weeklyTelemetryStrip
                    .vauEntrance(visible: hasAppeared, index: 0)

                filterRails
                    .vauEntrance(visible: hasAppeared, index: 1)

                forumContent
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
                    showsComposeSheet = true
                } label: {
                    Label(language == .en ? "New Feedback" : "Gửi góp ý", systemImage: "square.and.pencil")
                }
            }
        }
        .searchable(
            text: $store.searchQuery,
            prompt: Text(language == .en ? "Search student feedback..." : "Tìm góp ý, câu hỏi sinh viên...")
        )
        .onChange(of: store.searchQuery) { _, _ in
            searchDebounce?.cancel()
            searchDebounce = Task {
                try? await Task.sleep(for: .milliseconds(220))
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
            threadDetailSheet(loadedDetailPost ?? post)
        }
        .sheet(isPresented: $showsComposeSheet) {
            composeFeedbackSheet
        }
    }

    private var weeklyTelemetryStrip: some View {
        MetricStrip(
            items: [
                MetricTileItem(
                    id: "voice-total",
                    label: language == .en ? "Total Posts" : "Tổng góp ý",
                    value: "\(store.totalCount)",
                    tone: .blue
                ),
                MetricTileItem(
                    id: "voice-week",
                    label: language == .en ? "This Week" : "Trong tuần",
                    value: "\(store.sidebar.weekNewCount)",
                    tone: .copper
                ),
                MetricTileItem(
                    id: "voice-rate",
                    label: language == .en ? "Response Rate" : "Tỉ lệ phản hồi",
                    value: "\(Int(store.sidebar.weekResponseRate.rounded()))%",
                    tone: .success
                ),
            ],
            style: .dividedCard,
            compact: true
        )
    }

    private var filterRails: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            FlightSelector(VoiceReplyFilter.allCases, value: $store.selectedReplyFilter) { filter in
                filter.title(language: language)
            }
            .onChange(of: store.selectedReplyFilter) { _, _ in
                hapticTick += 1
                Task { await store.reloadForum() }
            }

            let trendingDepts = store.sidebar.trending.filter { $0.kind == "department" }.prefix(8)
            if !trendingDepts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: VAUSpacing.xs) {
                        FlightFilter(
                            language == .en ? "All departments" : "Mọi phòng ban",
                            selected: store.selectedDepartmentID == nil
                        ) {
                            hapticTick += 1
                            store.selectedDepartmentID = nil
                            Task { await store.reloadForum() }
                        }

                        ForEach(Array(trendingDepts)) { entry in
                            FlightFilter(
                                entry.name,
                                selected: store.selectedDepartmentID == entry.id
                            ) {
                                hapticTick += 1
                                store.selectedDepartmentID = entry.id
                                Task { await store.reloadForum() }
                            }
                        }
                    }
                }
            }
        }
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
        let isLiked = post.myReaction != nil

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                Button {
                    hapticTick += 1
                    selectedPost = post
                    loadedDetailPost = nil
                    isLoadingDetail = true
                    Task {
                        loadedDetailPost = await store.fetchDetail(for: post.id)
                        isLoadingDetail = false
                    }
                } label: {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        HStack(spacing: VAUSpacing.xs) {
                            Text(post.authorLabel)
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.primaryInk)
                            if let created = post.createdAt {
                                Text("· \(created.formatted(date: .abbreviated, time: .shortened))")
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.tertiaryInk)
                            }
                            Spacer(minLength: 4)
                            if let sla = post.slaLabel, !sla.isEmpty {
                                Text(sla)
                                    .vauTextStyle(.code)
                                    .foregroundStyle(slaColor(post.slaTone))
                                    .lineLimit(1)
                            }
                        }

                        Text(post.content)
                            .vauTextStyle(.callout)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)

                        if let firstDept = post.departmentNames.first {
                            HStack(spacing: VAUSpacing.xs) {
                                StatusPill(firstDept, tone: .blue, compact: true)
                                if post.departmentNames.count > 1 {
                                    Text("+\(post.departmentNames.count - 1)")
                                        .vauTextStyle(.code)
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                ObsidianDivider()

                HStack(spacing: VAUSpacing.md) {
                    Button {
                        hapticTick += 1
                        Task { await store.toggleLike(on: post.id) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                                .font(.system(size: 13, weight: .semibold))
                                .scaleEffect(isLiked ? 1.12 : 1.0)
                                .animation(VAUAnimation.reduced(VAUAnimation.cardFlip, reduceMotion: reduceMotion), value: isLiked)
                            Text("\(post.totalReactions)")
                                .vauTextStyle(.code)
                                .contentTransition(.numericText(value: Double(post.totalReactions)))
                        }
                        .foregroundStyle(isLiked ? palette.accentBlue : palette.secondaryInk)
                    }
                    .buttonStyle(.plain)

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

                    Spacer()
                }
            }
        }
    }

    private func threadDetailSheet(_ post: VoiceFeedbackPost) -> some View {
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

                            Text(post.content)
                                .vauTextStyle(.body)
                                .foregroundStyle(palette.primaryInk)
                                .fixedSize(horizontal: false, vertical: true)

                            if !post.departmentNames.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: VAUSpacing.xs) {
                                        ForEach(post.departmentNames, id: \.self) { name in
                                            StatusPill(name, tone: .blue, compact: true)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    SectionHeader(
                        language == .en ? "Official Replies" : "Phản hồi từ Nhà trường",
                        subtitle: "\(post.replies.count)"
                    )

                    if isLoadingDetail && post.replies.isEmpty {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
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

                                    Text(reply.content)
                                        .vauTextStyle(.callout)
                                        .foregroundStyle(palette.primaryInk)
                                        .fixedSize(horizontal: false, vertical: true)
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
                        selectedPost = nil
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var composeFeedbackSheet: some View {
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
                                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                                .foregroundStyle(palette.primaryInk)

                            Text("\(draftContent.trimmingCharacters(in: .whitespacesAndNewlines).count) ký tự")
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.tertiaryInk)
                        }
                    }

                    if !store.departments.isEmpty {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            SectionHeader(language == .en ? "Recipient Department" : "Đơn vị tiếp nhận")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: VAUSpacing.xs) {
                                    ForEach(store.departments.prefix(15)) { dept in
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
                            SectionHeader(language == .en ? "Topic" : "Chủ đề")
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
                        Text(draftError)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.danger)
                    }

                    Button {
                        Task {
                            let clean = draftContent.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard clean.count >= 10 else {
                                draftError = "Vui lòng nhập ít nhất 10 ký tự."
                                return
                            }
                            if let err = await store.submitFeedback(
                                content: clean,
                                departmentIDs: Array(draftDeptIDs),
                                topicIDs: Array(draftTopicIDs)
                            ) {
                                draftError = err
                            } else {
                                draftContent = ""
                                draftDeptIDs.removeAll()
                                draftTopicIDs.removeAll()
                                showsComposeSheet = false
                            }
                        }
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
                        .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(store.isSubmitting)
                }
                .padding(VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "New Feedback" : "Gửi góp ý mới")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: language)) {
                        showsComposeSheet = false
                    }
                }
            }
        }
        .presentationDetents([.large])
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
