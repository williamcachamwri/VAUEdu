import Observation
import SwiftUI
import UniformTypeIdentifiers
import VAUCore
import VAUDesignSystem
import VAUNetworking
#if canImport(PhotosUI) && os(iOS)
import PhotosUI
#endif

public enum DisciplineTab: String, CaseIterable, Hashable, Sendable {
    case results
    case appeals

    public func title(language: AppLanguage) -> String {
        switch self {
        case .results: language == .en ? "Results" : "Kết quả"
        case .appeals: language == .en ? "Appeals" : "Phúc khảo"
        }
    }
}

@Observable
public final class DisciplineStore {
    public enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private let endpoints: DisciplineEndpoints

    public private(set) var state: LoadState = .idle
    public private(set) var isRefreshing = false
    public private(set) var results: [DisciplineResultItem] = []
    public private(set) var appeals: [DisciplineAppealSummary] = []
    public private(set) var tasksOverview = DisciplineTasksOverview()
    public private(set) var detailCache: [String: DisciplineSubmissionDetail] = [:]
    public private(set) var appealDetailCache: [String: DisciplineAppealDetail] = [:]
    public private(set) var pdfURLCache: [String: URL] = [:]

    public var selectedTab: DisciplineTab = .results

    public init(endpoints: DisciplineEndpoints) {
        self.endpoints = endpoints
    }

    public var latestResult: DisciplineResultItem? {
        results.first
    }

    public var actionableAppealResult: DisciplineResultItem? {
        results.first(where: { $0.hasActionableAppealWindow && $0.submissionID != nil })
    }

    public var openAppealWindowCount: Int {
        results.filter(\.hasActionableAppealWindow).count
    }

    public func load(force: Bool = false) async {
        if !force, state == .loaded { return }
        if state == .idle {
            state = .loading
        } else {
            isRefreshing = true
        }
        defer { isRefreshing = false }

        do {
            async let resultsTask = endpoints.fetchMyResults()
            async let tasksTask = fetchTasksBestEffort()
            async let appealsTask = fetchAppealsBestEffort()

            let (fetchedResults, fetchedTasks, fetchedAppeals) = try await (resultsTask, tasksTask, appealsTask)
            results = fetchedResults
            tasksOverview = fetchedTasks
            appeals = mergeAppeals(primary: fetchedAppeals, from: fetchedResults)
            state = .loaded
        } catch {
            if state != .loaded {
                state = .failed(error.localizedDescription)
            }
        }
    }

    public func loadSubmissionDetail(id: String, force: Bool = false) async throws -> DisciplineSubmissionDetail {
        if !force, let cached = detailCache[id] {
            return cached
        }
        let detail = try await endpoints.fetchSubmissionDetail(id: id)
        detailCache[id] = detail
        return detail
    }

    public func openTaskSubmission(_ task: DisciplineTaskItem) async throws -> DisciplineSubmissionDetail {
        if let submissionID = task.submissionID, !submissionID.isEmpty {
            return try await loadSubmissionDetail(id: submissionID, force: true)
        }
        guard let creditClassID = task.creditClassID, !creditClassID.isEmpty else {
            throw BFFDecodeError.decodingFailed("Không tìm thấy mã lớp để mở phiếu tự đánh giá.")
        }
        let detail = try await endpoints.ensureSubmission(
            campaignID: task.campaignID,
            creditClassID: creditClassID
        )
        detailCache[detail.id] = detail
        return detail
    }

    public func loadSubmissionPDF(id: String) async throws -> URL {
        if let cached = pdfURLCache[id], FileManager.default.fileExists(atPath: cached.path) {
            return cached
        }
        let data = try await endpoints.fetchSubmissionPDF(id: id)
        let safeID = id.replacingOccurrences(of: "/", with: "_")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Phieu-DRL_\(safeID).pdf")
        try data.write(to: url, options: .atomic)
        pdfURLCache[id] = url
        return url
    }

    public func saveDraft(
        submissionID: String,
        step: Int,
        lines: [DisciplineDraftLineInput]
    ) async throws -> DisciplineSubmissionDetail {
        let updated = try await endpoints.saveSubmissionDraft(id: submissionID, step: step, lines: lines)
        detailCache[submissionID] = updated
        return updated
    }

    public func submitSelfEvaluation(
        submissionID: String,
        step: Int,
        lines: [DisciplineDraftLineInput]
    ) async throws -> DisciplineSubmissionDetail {
        let updated = try await endpoints.submitSubmission(id: submissionID, step: step, lines: lines)
        detailCache[submissionID] = updated
        await load(force: true)
        return updated
    }

    public func uploadEvidence(data: Data, fileName: String, mimeType: String) async throws -> DisciplineFileAsset {
        try await endpoints.uploadEvidenceFile(data: data, fileName: fileName, mimeType: mimeType)
    }

    public func attachSubmissionEvidence(
        submissionID: String,
        criterionID: String,
        fileAssetID: String,
        step: Int
    ) async throws -> DisciplineSubmissionDetail {
        try await endpoints.attachEvidence(
            submissionID: submissionID,
            criterionID: criterionID,
            fileAssetID: fileAssetID,
            step: step
        )
        return try await loadSubmissionDetail(id: submissionID, force: true)
    }

    public func deleteSubmissionEvidence(
        submissionID: String,
        evidenceID: String
    ) async throws -> DisciplineSubmissionDetail {
        try await endpoints.deleteEvidence(evidenceID: evidenceID)
        return try await loadSubmissionDetail(id: submissionID, force: true)
    }

    public func loadAppealDetail(id: String, force: Bool = false) async throws -> DisciplineAppealDetail {
        if !force, let cached = appealDetailCache[id] {
            return cached
        }
        let detail = try await endpoints.fetchAppealDetail(id: id)
        appealDetailCache[id] = detail
        return detail
    }

    public func submitAppeal(
        submissionID: String,
        payload: DisciplineAppealCreatePayload
    ) async throws -> DisciplineAppealSummary {
        let summary = try await endpoints.submitAppeal(submissionID: submissionID, payload: payload)
        detailCache.removeValue(forKey: submissionID)
        await load(force: true)
        return summary
    }

    public func withdrawAppeal(id: String) async throws -> DisciplineAppealDetail {
        let updated = try await endpoints.withdrawAppeal(id: id)
        appealDetailCache[id] = updated
        if let submissionID = updated.submissionID {
            detailCache.removeValue(forKey: submissionID)
        }
        await load(force: true)
        return updated
    }

    public func resubmitAppealSupplement(
        id: String,
        payload: DisciplineAppealSupplementPayload
    ) async throws -> DisciplineAppealDetail {
        let updated = try await endpoints.resubmitAppealSupplement(id: id, payload: payload)
        appealDetailCache[id] = updated
        await load(force: true)
        return updated
    }

    private func fetchTasksBestEffort() async -> DisciplineTasksOverview {
        (try? await endpoints.fetchMyTasks()) ?? DisciplineTasksOverview()
    }

    private func fetchAppealsBestEffort() async -> [DisciplineAppealSummary] {
        (try? await endpoints.fetchMyAppeals()) ?? []
    }

    private func mergeAppeals(
        primary: [DisciplineAppealSummary],
        from results: [DisciplineResultItem]
    ) -> [DisciplineAppealSummary] {
        var seen = Set(primary.map(\.id))
        var merged = primary
        for result in results {
            for appeal in result.appeals where !seen.contains(appeal.id) {
                seen.insert(appeal.id)
                merged.append(appeal)
            }
        }
        return merged
    }
}

private struct DisciplinePDFSheetTarget: Identifiable {
    let id: String
    let title: String
    let fileURL: URL
}

private struct DisciplineSubmissionSheetTarget: Identifiable {
    let id: String
    let title: String
    let fallbackResult: DisciplineResultItem?
}

private struct DisciplineAppealComposerTarget: Identifiable {
    let id: String
    let result: DisciplineResultItem
}

private struct DisciplineAppealDetailTarget: Identifiable {
    let id: String
    let summary: DisciplineAppealSummary
}

public struct DisciplineResultsView<PDFContent: View>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: DisciplineStore
    private let language: AppLanguage
    private let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent

    @State private var activeSubmissionTarget: DisciplineSubmissionSheetTarget?
    @State private var activeAppealComposer: DisciplineAppealComposerTarget?
    @State private var activeAppealDetail: DisciplineAppealDetailTarget?
    @State private var activePDFTarget: DisciplinePDFSheetTarget?
    @State private var loadingPDFSubmissionID: String?
    @State private var openingTaskID: String?
    @State private var hasAppeared = false
    @State private var toasts = ToastQueue()
    @State private var hapticTick = 0

    public init(
        environment: AppEnvironment,
        platformBridge: any PlatformBridge,
        language: AppLanguage = .vi,
        @ViewBuilder pdfContent: @escaping (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent
    ) {
        let endpoints = DisciplineEndpoints(
            environment: environment,
            cookieProvider: { force in
                try await platformBridge.acquirePortalCookieHeader(for: .portalWeb, forceRefresh: force)
            }
        )
        self._store = State(initialValue: DisciplineStore(endpoints: endpoints))
        self.language = language
        self.pdfContent = pdfContent
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                FlightHeading(
                    L10n.string("home.utility_discipline", language: language),
                    symbol: "medal"
                )

                summaryMetrics

                if !store.tasksOverview.tasks.isEmpty || store.tasksOverview.requiresAction {
                    pendingTasksSection
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                FlightSelector(DisciplineTab.allCases, value: $store.selectedTab) { tab in
                    switch tab {
                    case .results:
                        "\(tab.title(language: language)) (\(store.results.count))"
                    case .appeals:
                        "\(tab.title(language: language)) (\(store.appeals.count))"
                    }
                }

                contentBody
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.xl)
        }
        .background(palette.canvas)
        .scrollIndicators(.hidden)
        .navigationTitle(L10n.string("home.utility_discipline", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable {
            await store.load(force: true)
        }
        .task {
            await store.load(force: false)
            withAnimation(VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion)) {
                hasAppeared = true
            }
        }
        .sheet(item: $activeSubmissionTarget) { target in
            NavigationStack {
                DisciplineSubmissionDetailSheet(
                    store: store,
                    submissionID: target.id,
                    title: target.title,
                    fallbackResult: target.fallbackResult,
                    language: language,
                    pdfContent: pdfContent,
                    onRequestAppeal: { result in
                        activeSubmissionTarget = nil
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(220))
                            activeAppealComposer = DisciplineAppealComposerTarget(id: result.id, result: result)
                        }
                    },
                    onToast: { msg, isFailure in
                        toasts.show(msg, failure: isFailure)
                    }
                )
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $activeAppealComposer) { target in
            NavigationStack {
                DisciplineAppealComposerSheet(
                    store: store,
                    result: target.result,
                    language: language,
                    onSubmitted: { created in
                        toasts.show(
                            language == .en
                                ? "Appeal \(created.code) submitted"
                                : "Đã gửi hồ sơ phúc khảo \(created.code)"
                        )
                    }
                )
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $activeAppealDetail) { target in
            NavigationStack {
                DisciplineAppealDetailSheet(
                    store: store,
                    summary: target.summary,
                    language: language,
                    onToast: { msg, isFailure in
                        toasts.show(msg, failure: isFailure)
                    }
                )
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $activePDFTarget) { target in
            NavigationStack {
                DisciplinePDFPreviewSheet(
                    title: target.title,
                    fileURL: target.fileURL,
                    language: language,
                    pdfContent: pdfContent
                )
            }
            .presentationDragIndicator(.visible)
        }
        .toastStack(toasts)
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
    }

    private var summaryMetrics: some View {
        let latest = store.latestResult
        let latestScoreText = latest.map { DisciplineDateFormat.formatScore($0.totalScore) } ?? "--"
        let latestRank = latest.map {
            DisciplineDateFormat.rankLabel(code: $0.rankCode, name: $0.rankName, language: language)
        }
        let latestTone: StatusPillTone = latest.map { DisciplineTone.forRank(code: $0.rankCode, score: $0.totalScore) } ?? .neutral

        let appealValue: String
        let appealDetail: String?
        let appealTone: StatusPillTone
        if !store.appeals.isEmpty {
            appealValue = "\(store.appeals.count)"
            appealDetail = store.openAppealWindowCount > 0
                ? (language == .en ? "Window open" : "Đang mở đợt")
                : nil
            appealTone = .blue
        } else if store.openAppealWindowCount > 0 {
            appealValue = language == .en ? "Open" : "Đang mở"
            appealDetail = "\(store.openAppealWindowCount) " + (language == .en ? "period" : "học kỳ")
            appealTone = .copper
        } else {
            appealValue = "0"
            appealDetail = nil
            appealTone = .neutral
        }

        return MetricStrip(
            items: [
                MetricTileItem(
                    id: "discipline-semesters",
                    label: language == .en ? "Semesters" : "Học kỳ",
                    value: "\(store.results.count)",
                    tone: store.results.isEmpty ? .neutral : .blue
                ),
                MetricTileItem(
                    id: "discipline-latest",
                    label: language == .en ? "Latest Score" : "Gần nhất",
                    value: latestScoreText,
                    detail: latestRank,
                    tone: latestTone
                ),
                MetricTileItem(
                    id: "discipline-appeals",
                    label: language == .en ? "Appeals" : "Phúc khảo",
                    value: appealValue,
                    detail: appealDetail,
                    tone: appealTone
                ),
            ]
        )
    }

    private var pendingTasksSection: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(spacing: VAUSpacing.xs) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(palette.accentCopper)
                    Text(language == .en ? "Self-Evaluation Required" : "Đợt tự đánh giá đang mở")
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                    Spacer()
                    StatusPill(
                        "\(max(1, store.tasksOverview.tasks.count))",
                        tone: .copper,
                        compact: true
                    )
                }

                if let reason = store.tasksOverview.blockingReason, !reason.isEmpty {
                    Text(reason)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }

                ForEach(store.tasksOverview.tasks) { task in
                    HStack(alignment: .center, spacing: VAUSpacing.sm) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(task.campaignName)
                                .vauTextStyle(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(palette.primaryInk)
                            if let semester = task.semesterName ?? task.creditClassName {
                                Text(semester)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
                            }
                            if let deadline = DisciplineDateFormat.shortVN(task.endDate) {
                                Text((language == .en ? "Due: " : "Hạn nộp: ") + deadline)
                                    .vauTextStyle(.code)
                                    .foregroundStyle(palette.accentCopper)
                            }
                        }
                        Spacer(minLength: VAUSpacing.xs)

                        Button {
                            hapticTick += 1
                            Task { await openTask(task) }
                        } label: {
                            if openingTaskID == task.id {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(palette.onAccent)
                            } else {
                                Text(language == .en ? "Evaluate" : "Tự chấm")
                                    .vauTextStyle(.footnoteMedium)
                            }
                        }
                        .padding(.horizontal, VAUSpacing.sm)
                        .padding(.vertical, 8)
                        .background(palette.accentCopper, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                        .foregroundStyle(palette.onAccent)
                        .buttonStyle(.obsidianPressable)
                        .disabled(openingTaskID != nil)
                    }
                    .padding(VAUSpacing.sm)
                    .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                }
            }
        }
    }

    @ViewBuilder
    private var contentBody: some View {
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
            switch store.selectedTab {
            case .results:
                resultsTabBody
            case .appeals:
                appealsTabBody
            }
        }
    }

    private var loadingSkeleton: some View {
        VStack(spacing: VAUSpacing.sm) {
            ForEach(0..<2, id: \.self) { _ in
                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                    VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                        VAUSkeletonBlock(width: 160, height: 18)
                        VAUSkeletonBlock(width: 110, height: 32)
                        VAUSkeletonBlock(height: 6)
                        HStack(spacing: VAUSpacing.sm) {
                            VAUSkeletonBlock(width: 120, height: 34)
                            VAUSkeletonBlock(width: 84, height: 34)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var resultsTabBody: some View {
        if store.results.isEmpty {
            VAUEmptyStateView(
                systemImage: "medal",
                title: language == .en ? "No Conduct Results Yet" : "Chưa có kết quả rèn luyện",
                message: language == .en
                    ? "Your semester conduct scores will appear here once published."
                    : "Điểm rèn luyện từng học kỳ sẽ hiển thị tại đây khi trường công bố."
            )
        } else {
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(Array(store.results.enumerated()), id: \.element.id) { idx, item in
                    DisciplineResultCard(
                        item: item,
                        language: language,
                        animateProgress: hasAppeared,
                        isLoadingPDF: loadingPDFSubmissionID == item.submissionID,
                        onOpenDetail: {
                            guard let subID = item.submissionID else { return }
                            hapticTick += 1
                            activeSubmissionTarget = DisciplineSubmissionSheetTarget(
                                id: subID,
                                title: item.semesterName,
                                fallbackResult: item
                            )
                        },
                        onOpenPDF: {
                            guard let subID = item.submissionID else { return }
                            hapticTick += 1
                            Task { await openPDF(submissionID: subID, title: item.semesterName) }
                        },
                        onStartAppeal: {
                            hapticTick += 1
                            activeAppealComposer = DisciplineAppealComposerTarget(id: item.id, result: item)
                        },
                        onOpenAppeal: { appeal in
                            hapticTick += 1
                            activeAppealDetail = DisciplineAppealDetailTarget(id: appeal.id, summary: appeal)
                        }
                    )
                    .vauEntrance(visible: hasAppeared, index: idx)
                }
            }
        }
    }

    @ViewBuilder
    private var appealsTabBody: some View {
        if store.appeals.isEmpty {
            VStack(spacing: VAUSpacing.md) {
                VAUEmptyStateView(
                    systemImage: "doc.badge.clock",
                    title: language == .en ? "No Appeals Submitted" : "Chưa có hồ sơ phúc khảo",
                    message: language == .en
                        ? "When an appeal period is open, you can submit a score review or supplement evidence directly from the Results tab."
                        : "Khi đợt phúc khảo đang mở, bạn có thể gửi yêu cầu phúc khảo hoặc bổ sung minh chứng trực tiếp từ thẻ kết quả."
                )

                if let target = store.actionableAppealResult {
                    Button {
                        hapticTick += 1
                        activeAppealComposer = DisciplineAppealComposerTarget(id: target.id, result: target)
                    } label: {
                        HStack(spacing: VAUSpacing.xs) {
                            Image(systemName: "flag.badge.ellipsis")
                            Text(
                                language == .en
                                    ? "Submit Appeal for \(target.semesterName)"
                                    : "Gửi phúc khảo \(target.semesterName)"
                            )
                            .vauTextStyle(.subheadline)
                            .fontWeight(.semibold)
                        }
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        } else {
            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(store.appeals) { appeal in
                    Button {
                        hapticTick += 1
                        activeAppealDetail = DisciplineAppealDetailTarget(id: appeal.id, summary: appeal)
                    } label: {
                        DisciplineAppealCard(appeal: appeal, language: language)
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }
    }

    private func openPDF(submissionID: String, title: String) async {
        loadingPDFSubmissionID = submissionID
        defer { loadingPDFSubmissionID = nil }
        do {
            let url = try await store.loadSubmissionPDF(id: submissionID)
            activePDFTarget = DisciplinePDFSheetTarget(
                id: submissionID,
                title: title,
                fileURL: url
            )
        } catch {
            toasts.show(error.localizedDescription, failure: true)
        }
    }

    private func openTask(_ task: DisciplineTaskItem) async {
        openingTaskID = task.id
        defer { openingTaskID = nil }
        do {
            let detail = try await store.openTaskSubmission(task)
            activeSubmissionTarget = DisciplineSubmissionSheetTarget(
                id: detail.id,
                title: task.semesterName ?? task.campaignName,
                fallbackResult: nil
            )
        } catch {
            toasts.show(error.localizedDescription, failure: true)
        }
    }
}

private enum DisciplineTone {
    static func forRank(code: String?, score: Double) -> StatusPillTone {
        switch (code ?? "").uppercased() {
        case "XUAT_SAC", "XS": return .success
        case "TOT", "KHA": return .blue
        case "TRUNG_BINH", "TB": return .copper
        case "YEU", "KEM": return .danger
        default:
            if score >= 90 { return .success }
            if score >= 65 { return .blue }
            if score >= 50 { return .copper }
            return .danger
        }
    }

    static func forAppealStatus(_ status: String) -> StatusPillTone {
        switch status {
        case "Approved", "PartiallyApproved": return .success
        case "Rejected": return .danger
        case "NeedsSupplement", "PendingAdvisor": return .warning
        case "PendingFaculty", "PendingStudentAffairs", "Submitted", "InReview": return .blue
        default: return .neutral
        }
    }
}

private struct DisciplineResultCard: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let item: DisciplineResultItem
    let language: AppLanguage
    let animateProgress: Bool
    let isLoadingPDF: Bool
    let onOpenDetail: () -> Void
    let onOpenPDF: () -> Void
    let onStartAppeal: () -> Void
    let onOpenAppeal: (DisciplineAppealSummary) -> Void

    var body: some View {
        let rankTone = DisciplineTone.forRank(code: item.rankCode, score: item.totalScore)
        let rankText = DisciplineDateFormat.rankLabel(code: item.rankCode, name: item.rankName, language: language)
        let progress = min(max(item.totalScore / 100.0, 0), 1)

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(alignment: .top, spacing: VAUSpacing.sm) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.semesterName)
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                            .fixedSize(horizontal: false, vertical: true)

                        if let campaign = item.campaignName, !campaign.isEmpty {
                            Text(campaign)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    StatusPill(rankText, tone: rankTone, compact: true)
                }

                HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.xs) {
                    Text(DisciplineDateFormat.formatScore(item.totalScore))
                        .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(rankTone.foreground(in: palette))
                        .contentTransition(.numericText(value: item.totalScore))

                    Text("/ 100")
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.tertiaryInk)

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        Text(
                            (language == .en ? "Conduct " : "Rèn luyện ")
                                + DisciplineDateFormat.formatScore(item.conductScore)
                        )
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.secondaryInk)

                        if item.academicScore > 0 {
                            Text(
                                (language == .en ? "Academic +" : "Học tập +")
                                    + DisciplineDateFormat.formatScore(item.academicScore)
                            )
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.accentBlue)
                        } else if item.isHistoricalOnly {
                            Text(language == .en ? "Historical record" : "Dữ liệu lịch sử")
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.tertiaryInk)
                        }
                    }
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.elevatedSurface)
                        Capsule()
                            .fill(rankTone.foreground(in: palette))
                            .frame(width: max(6, proxy.size.width * (animateProgress ? progress : 0)))
                            .animation(VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion), value: animateProgress)
                    }
                }
                .frame(height: 6)

                if let activePeriod = item.openAppealPeriods.first(where: \.canSubmitAny) {
                    HStack(alignment: .center, spacing: VAUSpacing.xs) {
                        Image(systemName: "clock.badge.exclamationmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.accentCopper)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(activePeriod.name)
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.primaryInk)
                                .lineLimit(2)

                            let remaining = max(0, activePeriod.maxRoundsPerStudent - activePeriod.usedRounds)
                            let closeText = activePeriod.formattedCloseDate.map {
                                (language == .en ? "Closes " : "Hạn ") + $0
                            } ?? ""
                            let roundsText = language == .en
                                ? "\(remaining)/\(activePeriod.maxRoundsPerStudent) left"
                                : "Còn \(remaining)/\(activePeriod.maxRoundsPerStudent) lượt"
                            Text([closeText, roundsText].filter { !$0.isEmpty }.joined(separator: " · "))
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.secondaryInk)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, VAUSpacing.sm)
                    .padding(.vertical, VAUSpacing.xs)
                    .background(palette.subtleCopperFill, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                            .strokeBorder(palette.accentCopper.opacity(0.24), lineWidth: VAURadius.hairline)
                    }
                }

                if !item.appeals.isEmpty {
                    VStack(spacing: VAUSpacing.xxs) {
                        ForEach(item.appeals) { appeal in
                            Button {
                                onOpenAppeal(appeal)
                            } label: {
                                HStack(spacing: VAUSpacing.xs) {
                                    Text(appeal.code.isEmpty ? "PK" : appeal.code)
                                        .vauTextStyle(.code)
                                        .foregroundStyle(palette.primaryInk)
                                    Spacer()
                                    StatusPill(
                                        DisciplineDateFormat.appealStatusLabel(
                                            appeal.status,
                                            rejectedAtStage: appeal.rejectedAtStage,
                                            language: language
                                        ),
                                        tone: DisciplineTone.forAppealStatus(appeal.status),
                                        compact: true
                                    )
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                                .padding(.horizontal, VAUSpacing.sm)
                                .padding(.vertical, 8)
                                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if item.submissionID != nil {
                    ObsidianDivider()

                    HStack(spacing: VAUSpacing.xs) {
                        if item.canViewSubmission {
                            Button(action: onOpenDetail) {
                                HStack(spacing: 6) {
                                    Image(systemName: "list.bullet.clipboard")
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(language == .en ? "Scorecard" : "Xem phiếu")
                                        .vauTextStyle(.footnoteMedium)
                                        .lineLimit(1)
                                }
                                .foregroundStyle(palette.primaryInk)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                            }
                            .buttonStyle(.obsidianPressable)
                        }

                        if item.canViewSubmission {
                            Button(action: onOpenPDF) {
                                HStack(spacing: 5) {
                                    if isLoadingPDF {
                                        ProgressView()
                                            .controlSize(.mini)
                                    } else {
                                        Image(systemName: "doc.richtext")
                                            .font(.system(size: 13, weight: .semibold))
                                    }
                                    Text("PDF")
                                        .vauTextStyle(.footnoteMedium)
                                        .lineLimit(1)
                                }
                                .foregroundStyle(palette.accentBlue)
                                .padding(.horizontal, VAUSpacing.sm)
                                .padding(.vertical, 9)
                                .background(palette.subtleBlueFill, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                            }
                            .buttonStyle(.obsidianPressable)
                            .disabled(isLoadingPDF)
                        }

                        if item.hasActionableAppealWindow {
                            Button(action: onStartAppeal) {
                                HStack(spacing: 5) {
                                    Image(systemName: "flag.badge.ellipsis")
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(language == .en ? "Appeal" : "Phúc khảo")
                                        .vauTextStyle(.footnoteMedium)
                                        .lineLimit(1)
                                }
                                .foregroundStyle(palette.onAccent)
                                .padding(.horizontal, VAUSpacing.sm)
                                .padding(.vertical, 9)
                                .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                            }
                            .buttonStyle(.obsidianPressable)
                        }
                    }
                }
            }
        }
    }
}

private struct DisciplineAppealCard: View {
    @Environment(\.vauPalette) private var palette

    let appeal: DisciplineAppealSummary
    let language: AppLanguage

    var body: some View {
        let statusTone = DisciplineTone.forAppealStatus(appeal.status)
        let typeText = DisciplineAppealType(rawValue: appeal.appealType)?.label(language: language) ?? appeal.appealType

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                HStack(alignment: .center, spacing: VAUSpacing.xs) {
                    Text(appeal.code.isEmpty ? "PK" : appeal.code)
                        .vauTextStyle(.codeLarge)
                        .foregroundStyle(palette.primaryInk)

                    Spacer()

                    StatusPill(
                        DisciplineDateFormat.appealStatusLabel(
                            appeal.status,
                            rejectedAtStage: appeal.rejectedAtStage,
                            language: language
                        ),
                        tone: statusTone,
                        compact: true
                    )
                }

                HStack(spacing: VAUSpacing.xs) {
                    Text(typeText)
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.accentBlue)

                    if let semester = appeal.semesterName, !semester.isEmpty {
                        Text("·")
                            .foregroundStyle(palette.tertiaryInk)
                        Text(semester)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                    }
                }

                if let reason = appeal.reason, !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(reason)
                        .vauTextStyle(.callout)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                HStack {
                    if let created = appeal.formattedCreatedDate {
                        Text(created)
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.tertiaryInk)
                }
            }
        }
    }
}

private struct DisciplineSubmissionDetailSheet<PDFContent: View>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let store: DisciplineStore
    let submissionID: String
    let title: String
    let fallbackResult: DisciplineResultItem?
    let language: AppLanguage
    let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent
    let onRequestAppeal: (DisciplineResultItem) -> Void
    let onToast: (String, Bool) -> Void

    @State private var detail: DisciplineSubmissionDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var expandedGroupIDs: Set<String> = []
    @State private var draftScores: [String: Double] = [:]
    @State private var draftNotes: [String: String] = [:]
    @State private var isSavingDraft = false
    @State private var isSubmitting = false
    @State private var showsSubmitConfirm = false
    @State private var isOpeningPDF = false
    @State private var pdfFileURL: URL?
    @State private var showsPDFSheet = false
    @State private var uploadingCriterionID: String?
    @State private var showsFileImporterForCriterionID: String?
    @State private var hapticTick = 0

    var body: some View {
        ZStack {
            palette.canvas.ignoresSafeArea()

            if isLoading && detail == nil {
                VStack(spacing: VAUSpacing.sm) {
                    ProgressView()
                    Text(language == .en ? "Loading scorecard..." : "Đang tải phiếu đánh giá rèn luyện...")
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }
            } else if let errorMessage, detail == nil {
                VAUErrorRetryView(
                    title: L10n.string("common.error", language: language),
                    message: errorMessage,
                    retryTitle: L10n.string("common.retry", language: language)
                ) {
                    Task { await loadDetail(force: true) }
                }
                .padding(VAUSpacing.md)
            } else if let detail {
                submissionBody(detail)
            }
        }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.string("common.close", language: language)) {
                    dismiss()
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if detail != nil {
                    Button {
                        Task { await openPDF() }
                    } label: {
                        if isOpeningPDF {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "doc.richtext")
                        }
                    }
                    .disabled(isOpeningPDF)
                }
            }
        }
        .task(id: submissionID) {
            await loadDetail(force: false)
        }
        .sheet(isPresented: $showsPDFSheet) {
            if let pdfFileURL {
                NavigationStack {
                    DisciplinePDFPreviewSheet(
                        title: title,
                        fileURL: pdfFileURL,
                        language: language,
                        pdfContent: pdfContent
                    )
                }
                .presentationDragIndicator(.visible)
            }
        }
        .fileImporter(
            isPresented: Binding(
                get: { showsFileImporterForCriterionID != nil },
                set: { if !$0 { showsFileImporterForCriterionID = nil } }
            ),
            allowedContentTypes: [.pdf, .image],
            allowsMultipleSelection: false
        ) { result in
            guard let criterionID = showsFileImporterForCriterionID else { return }
            showsFileImporterForCriterionID = nil
            Task { await handleImportedEvidence(result: result, criterionID: criterionID) }
        }
        .confirmationDialog(
            language == .en ? "Submit Self-Evaluation?" : "Nộp phiếu tự đánh giá rèn luyện?",
            isPresented: $showsSubmitConfirm,
            titleVisibility: .visible
        ) {
            Button(language == .en ? "Submit Now" : "Nộp phiếu") {
                Task { await submitSelfEvaluation() }
            }
            Button(L10n.string("common.cancel", language: language), role: .cancel) {}
        } message: {
            Text(
                language == .en
                    ? "Your self-evaluation scores will be sent to the Class Board for step 2 review."
                    : "Điểm tự đánh giá sẽ được gửi chuyển sang Ban cán sự lớp chấm bước 2."
            )
        }
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
    }

    @ViewBuilder
    private func submissionBody(_ detail: DisciplineSubmissionDetail) -> some View {
        let isEditable = detail.canActOnCurrentStep && (detail.editableStep == 1)
        let groups = groupedCriteria(from: detail)

        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                headerCard(detail, isEditable: isEditable)

                if !detail.stepTotals.isEmpty {
                    stepTrajectorySection(detail)
                }

                if canTriggerAppeal(detail) {
                    appealBanner(detail)
                }

                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    SectionHeader(
                        language == .en ? "Evaluation Criteria" : "Chi tiết tiêu chí đánh giá"
                    )

                    ForEach(groups) { group in
                        criteriaGroupCard(group: group, detail: detail, isEditable: isEditable)
                    }
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
            .padding(.bottom, isEditable ? 92 : VAUSpacing.xl)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            if isEditable {
                editableFooterBar(detail)
            }
        }
    }

    private func headerCard(_ detail: DisciplineSubmissionDetail, isEditable: Bool) -> some View {
        let displayedTotal = isEditable ? liveDraftTotal(for: detail) : detail.finalTotalScore
        let tone = DisciplineTone.forRank(code: detail.rankCode, score: displayedTotal)
        let rankLabel = DisciplineDateFormat.rankLabel(code: detail.rankCode, name: detail.rankName, language: language)

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(alignment: .top, spacing: VAUSpacing.sm) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(detail.campaignName ?? title)
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                            .fixedSize(horizontal: false, vertical: true)

                        let subParts = [detail.semesterName, detail.className].compactMap { $0 }.filter { !$0.isEmpty }
                        if !subParts.isEmpty {
                            Text(subParts.joined(separator: " · "))
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    StatusPill(rankLabel, tone: tone, compact: true)
                }

                HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.xs) {
                    Text(DisciplineDateFormat.formatScore(displayedTotal))
                        .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(tone.foreground(in: palette))
                        .contentTransition(.numericText(value: displayedTotal))

                    Text("/ 100")
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.tertiaryInk)

                    Spacer()

                    if let gpa = detail.academicGpaScale4, gpa > 0 {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("GPA \(String(format: "%.2f", gpa))")
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.accentBlue)
                            if let bonus = detail.academicBonusScore, bonus > 0 {
                                Text("+\(DisciplineDateFormat.formatScore(bonus)) đ học tập")
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.secondaryInk)
                            }
                        }
                    }
                }
            }
        }
    }

    private func stepTrajectorySection(_ detail: DisciplineSubmissionDetail) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(language == .en ? "5-Tier Review Progression" : "Tiến trình chấm 5 cấp")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: VAUSpacing.xs) {
                    ForEach(detail.stepTotals) { stepTotal in
                        let isCurrent = stepTotal.step == detail.currentStep || stepTotal.step == detail.stepTotals.last?.step
                        let submitted = detail.stepSubmissions.first(where: { $0.step == stepTotal.step })
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                Text("B\(stepTotal.step)")
                                    .vauTextStyle(.code)
                                    .foregroundStyle(isCurrent ? palette.accentBlue : palette.tertiaryInk)
                                Text(stepTotal.label(language: language))
                                    .vauTextStyle(.footnoteMedium)
                                    .foregroundStyle(palette.secondaryInk)
                                    .lineLimit(1)
                            }

                            Text(DisciplineDateFormat.formatScore(stepTotal.totalScore))
                                .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(isCurrent ? palette.primaryInk : palette.secondaryInk)

                            if let dateStr = DisciplineDateFormat.shortVN(submitted?.submittedAtUtc) {
                                Text(dateStr.split(separator: " ").first.map(String.init) ?? dateStr)
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.tertiaryInk)
                            } else if let rank = stepTotal.rankName {
                                Text(rank)
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.tertiaryInk)
                            }
                        }
                        .padding(.horizontal, VAUSpacing.sm)
                        .padding(.vertical, VAUSpacing.sm)
                        .frame(minWidth: 108, alignment: .leading)
                        .background(
                            isCurrent ? palette.subtleBlueFill : palette.surface,
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                .strokeBorder(
                                    isCurrent ? palette.accentBlue.opacity(0.35) : palette.hairline,
                                    lineWidth: VAURadius.hairline
                                )
                        }
                    }
                }
            }
        }
    }

    private func appealBanner(_ detail: DisciplineSubmissionDetail) -> some View {
        ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.card) {
            HStack(spacing: VAUSpacing.sm) {
                Image(systemName: "flag.badge.ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.accentBlue)
                    .frame(width: 34, height: 34)
                    .background(palette.subtleBlueFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(language == .en ? "Appeal Window Open" : "Đợt phúc khảo đang mở")
                        .vauTextStyle(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(palette.primaryInk)
                    if let first = detail.openAppealPeriods.first {
                        Text(first.name)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    hapticTick += 1
                    let resolvedResult = fallbackResult ?? DisciplineResultItem(
                        submissionID: detail.id,
                        campaignID: detail.campaignID,
                        semesterName: detail.semesterName ?? title,
                        campaignName: detail.campaignName,
                        conductScore: detail.totalScore,
                        academicScore: detail.academicBonusScore ?? 0,
                        totalScore: detail.finalTotalScore,
                        rankCode: detail.rankCode,
                        rankName: detail.rankName,
                        canViewSubmission: true,
                        appealWindowOpen: true,
                        canSubmitAppeal: true,
                        openAppealPeriods: detail.openAppealPeriods
                    )
                    onRequestAppeal(resolvedResult)
                } label: {
                    Text(language == .en ? "Appeal" : "Phúc khảo")
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, VAUSpacing.sm)
                        .padding(.vertical, 8)
                        .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                }
                .buttonStyle(.obsidianPressable)
            }
        }
    }

    private func criteriaGroupCard(
        group: CriteriaSectionGroup,
        detail: DisciplineSubmissionDetail,
        isEditable: Bool
    ) -> some View {
        let isExpanded = expandedGroupIDs.contains(group.id)
        let groupScore = group.leaves.reduce(0.0) { acc, leaf in
            acc + (isEditable ? (draftScores[leaf.id] ?? detail.effectiveScore(forCriterionID: leaf.id)) : detail.effectiveScore(forCriterionID: leaf.id))
        }

        return ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
            VStack(spacing: 0) {
                Button {
                    hapticTick += 1
                    withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                        if isExpanded {
                            expandedGroupIDs.remove(group.id)
                        } else {
                            expandedGroupIDs.insert(group.id)
                        }
                    }
                } label: {
                    HStack(alignment: .center, spacing: VAUSpacing.sm) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: VAUSpacing.xs) {
                                Text(group.code)
                                    .vauTextStyle(.code)
                                    .foregroundStyle(palette.accentBlue)
                                Text("\(group.leaves.count) " + (language == .en ? "items" : "tiêu chí"))
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.tertiaryInk)
                            }
                            Text(group.title)
                                .vauTextStyle(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(DisciplineDateFormat.formatScore(groupScore))
                                .vauTextStyle(.metricCompact)
                                .foregroundStyle(palette.primaryInk)
                            if group.maxScore > 0 {
                                Text("/ \(DisciplineDateFormat.formatScore(group.maxScore))")
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.tertiaryInk)
                            }
                        }

                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.tertiaryInk)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .padding(VAUSpacing.md)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    ObsidianDivider()

                    VStack(spacing: 0) {
                        ForEach(Array(group.leaves.enumerated()), id: \.element.id) { idx, leaf in
                            if idx > 0 {
                                ObsidianDivider(inset: VAUSpacing.md)
                            }
                            criterionRow(leaf: leaf, detail: detail, isEditable: isEditable)
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
    }

    private func criterionRow(
        leaf: DisciplineCriterion,
        detail: DisciplineSubmissionDetail,
        isEditable: Bool
    ) -> some View {
        let effective = detail.effectiveScore(forCriterionID: leaf.id)
        let currentDraft = draftScores[leaf.id] ?? detail.score(forCriterionID: leaf.id, step: 1) ?? effective
        let evidences = detail.evidences.filter { $0.criterionID == leaf.id }
        let stepEntries: [(Int, Double)] = (1...5).compactMap { step in
            detail.score(forCriterionID: leaf.id, step: step).map { (step, $0) }
        }
        let canEditLeaf = isEditable && !leaf.lockSelfScore && !leaf.isAcademicScore

        return VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            HStack(alignment: .top, spacing: VAUSpacing.sm) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: VAUSpacing.xs) {
                        Text(leaf.code)
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.accentBlue)

                        Text("[\(DisciplineDateFormat.formatScore(leaf.minScore))..\(DisciplineDateFormat.formatScore(leaf.maxScore))]")
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.tertiaryInk)

                        if leaf.evidenceRequired {
                            Text(language == .en ? "Evidence" : "Minh chứng")
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.accentCopper)
                        }
                    }

                    Text(leaf.content)
                        .vauTextStyle(.callout)
                        .foregroundStyle(palette.primaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !canEditLeaf {
                    Text(DisciplineDateFormat.formatScore(effective))
                        .vauTextStyle(.metricCompact)
                        .foregroundStyle(
                            effective > 0
                                ? palette.success
                                : (effective < 0 ? palette.danger : palette.secondaryInk)
                        )
                        .frame(minWidth: 32, alignment: .trailing)
                }
            }

            if !canEditLeaf && !stepEntries.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(stepEntries, id: \.0) { step, val in
                            Text("B\(step): \(DisciplineDateFormat.formatScore(val))")
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.secondaryInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                }
            }

            if canEditLeaf {
                HStack(spacing: VAUSpacing.sm) {
                    let stepSize = max(0.5, leaf.step)
                    Button {
                        hapticTick += 1
                        draftScores[leaf.id] = max(leaf.minScore, currentDraft - stepSize)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 13, weight: .bold))
                            .frame(width: 32, height: 32)
                            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(currentDraft <= leaf.minScore)

                    Text(DisciplineDateFormat.formatScore(currentDraft))
                        .vauTextStyle(.metricCompact)
                        .foregroundStyle(palette.primaryInk)
                        .frame(minWidth: 42)
                        .multilineTextAlignment(.center)

                    Button {
                        hapticTick += 1
                        draftScores[leaf.id] = min(leaf.maxScore, currentDraft + stepSize)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .bold))
                            .frame(width: 32, height: 32)
                            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(currentDraft >= leaf.maxScore)

                    Spacer()

                    Button {
                        showsFileImporterForCriterionID = leaf.id
                    } label: {
                        HStack(spacing: 4) {
                            if uploadingCriterionID == leaf.id {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "paperclip")
                            }
                            Text(language == .en ? "Attach" : "Minh chứng")
                                .vauTextStyle(.footnoteMedium)
                        }
                        .foregroundStyle(palette.accentBlue)
                        .padding(.horizontal, VAUSpacing.sm)
                        .padding(.vertical, 6)
                        .background(palette.subtleBlueFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(uploadingCriterionID != nil)
                }

                TextField(
                    language == .en ? "Optional note..." : "Ghi chú minh chứng (tùy chọn)...",
                    text: Binding(
                        get: { draftNotes[leaf.id] ?? detail.note(forCriterionID: leaf.id, step: 1) ?? "" },
                        set: { draftNotes[leaf.id] = $0 }
                    )
                )
                .vauTextStyle(.footnote)
                .padding(.horizontal, VAUSpacing.sm)
                .padding(.vertical, 8)
                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            if !evidences.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(evidences) { evidence in
                        HStack(spacing: 6) {
                            Image(systemName: "paperclip")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.accentBlue)
                            Text(evidence.fileName)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                            Spacer()
                            if isEditable {
                                Button(role: .destructive) {
                                    Task { await removeEvidence(evidence.id) }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, 5)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }
            }
        }
        .padding(.horizontal, VAUSpacing.md)
        .padding(.vertical, VAUSpacing.sm)
    }

    private func editableFooterBar(_ detail: DisciplineSubmissionDetail) -> some View {
        HStack(spacing: VAUSpacing.sm) {
            Button {
                hapticTick += 1
                Task { await saveDraft() }
            } label: {
                HStack(spacing: 6) {
                    if isSavingDraft {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "tray.and.arrow.down")
                    }
                    Text(language == .en ? "Save Draft" : "Lưu nháp")
                        .vauTextStyle(.subheadline)
                        .fontWeight(.semibold)
                }
                .foregroundStyle(palette.primaryInk)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
            }
            .buttonStyle(.obsidianPressable)
            .disabled(isSavingDraft || isSubmitting)

            Button {
                hapticTick += 1
                showsSubmitConfirm = true
            } label: {
                HStack(spacing: 6) {
                    if isSubmitting {
                        ProgressView().controlSize(.small).tint(palette.onAccent)
                    } else {
                        Image(systemName: "paperplane.fill")
                    }
                    Text(language == .en ? "Submit" : "Nộp phiếu")
                        .vauTextStyle(.subheadline)
                        .fontWeight(.semibold)
                }
                .foregroundStyle(palette.onAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
            }
            .buttonStyle(.obsidianPressable)
            .disabled(isSavingDraft || isSubmitting)
        }
        .padding(.horizontal, VAUSpacing.screenHorizontal)
        .padding(.vertical, VAUSpacing.sm)
        .background(palette.surface.opacity(0.96))
        .overlay(alignment: .top) { ObsidianDivider() }
    }

    private struct CriteriaSectionGroup: Identifiable {
        let id: String
        let code: String
        let title: String
        let maxScore: Double
        let leaves: [DisciplineCriterion]
    }

    private func groupedCriteria(from detail: DisciplineSubmissionDetail) -> [CriteriaSectionGroup] {
        let byID = Dictionary(uniqueKeysWithValues: detail.criteria.map { ($0.id, $0) })
        func rootAncestor(of node: DisciplineCriterion) -> DisciplineCriterion {
            var current = node
            var guardCount = 0
            while let pid = current.parentID, let parent = byID[pid], guardCount < 6 {
                current = parent
                guardCount += 1
            }
            return current
        }

        let topGroups = detail.topLevelGroups
        if topGroups.isEmpty {
            return [
                CriteriaSectionGroup(
                    id: "all",
                    code: "I",
                    title: language == .en ? "All Criteria" : "Tất cả tiêu chí",
                    maxScore: 100,
                    leaves: detail.leafCriteria
                ),
            ]
        }

        var buckets: [String: [DisciplineCriterion]] = [:]
        for leaf in detail.leafCriteria {
            let root = rootAncestor(of: leaf)
            buckets[root.id, default: []].append(leaf)
        }

        return topGroups.compactMap { group in
            let leaves = (buckets[group.id] ?? []).sorted { $0.sortOrder < $1.sortOrder }
            guard !leaves.isEmpty else { return nil }
            return CriteriaSectionGroup(
                id: group.id,
                code: group.code,
                title: group.content,
                maxScore: group.maxScore,
                leaves: leaves
            )
        }
    }

    private func canTriggerAppeal(_ detail: DisciplineSubmissionDetail) -> Bool {
        if !detail.openAppealPeriods.isEmpty {
            return detail.openAppealPeriods.contains(where: \.canSubmitAny)
        }
        return detail.canSubmitAppeal || (fallbackResult?.hasActionableAppealWindow ?? false)
    }

    private func liveDraftTotal(for detail: DisciplineSubmissionDetail) -> Double {
        let sum = detail.leafCriteria.reduce(0.0) { acc, leaf in
            acc + (draftScores[leaf.id] ?? detail.score(forCriterionID: leaf.id, step: 1) ?? detail.effectiveScore(forCriterionID: leaf.id))
        }
        return min(max(sum, 0), 100)
    }

    private func buildDraftLines(for detail: DisciplineSubmissionDetail) -> [DisciplineDraftLineInput] {
        detail.leafCriteria.compactMap { leaf in
            guard !leaf.lockSelfScore, !leaf.isAcademicScore else { return nil }
            let score = draftScores[leaf.id] ?? detail.score(forCriterionID: leaf.id, step: 1) ?? 0
            let noteText = (draftNotes[leaf.id] ?? detail.note(forCriterionID: leaf.id, step: 1))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return DisciplineDraftLineInput(
                criterionId: leaf.id,
                score: score,
                note: (noteText?.isEmpty == false) ? noteText : nil
            )
        }
    }

    private func loadDetail(force: Bool) async {
        isLoading = true
        errorMessage = nil
        do {
            let fetched = try await store.loadSubmissionDetail(id: submissionID, force: force)
            detail = fetched
            if expandedGroupIDs.isEmpty, let firstGroup = fetched.topLevelGroups.first {
                expandedGroupIDs.insert(firstGroup.id)
            }
            for leaf in fetched.leafCriteria {
                if draftScores[leaf.id] == nil, let existing = fetched.score(forCriterionID: leaf.id, step: 1) {
                    draftScores[leaf.id] = existing
                }
                if draftNotes[leaf.id] == nil, let note = fetched.note(forCriterionID: leaf.id, step: 1) {
                    draftNotes[leaf.id] = note
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func saveDraft() async {
        guard let detail else { return }
        isSavingDraft = true
        defer { isSavingDraft = false }
        do {
            let updated = try await store.saveDraft(
                submissionID: detail.id,
                step: detail.editableStep ?? 1,
                lines: buildDraftLines(for: detail)
            )
            self.detail = updated
            onToast(language == .en ? "Draft saved" : "Đã lưu bản nháp tự đánh giá", false)
        } catch {
            onToast(error.localizedDescription, true)
        }
    }

    private func submitSelfEvaluation() async {
        guard let detail else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let updated = try await store.submitSelfEvaluation(
                submissionID: detail.id,
                step: detail.editableStep ?? 1,
                lines: buildDraftLines(for: detail)
            )
            self.detail = updated
            onToast(language == .en ? "Self-evaluation submitted" : "Đã nộp phiếu tự đánh giá rèn luyện", false)
        } catch {
            onToast(error.localizedDescription, true)
        }
    }

    private func openPDF() async {
        isOpeningPDF = true
        defer { isOpeningPDF = false }
        do {
            pdfFileURL = try await store.loadSubmissionPDF(id: submissionID)
            showsPDFSheet = true
        } catch {
            onToast(error.localizedDescription, true)
        }
    }

    private func handleImportedEvidence(result: Result<[URL], Error>, criterionID: String) async {
        guard case let .success(urls) = result, let url = urls.first, let detail else { return }
        uploadingCriterionID = criterionID
        defer { uploadingCriterionID = nil }
        let secured = url.startAccessingSecurityScopedResource()
        defer { if secured { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let mime = mimeType(for: url)
            let asset = try await store.uploadEvidence(
                data: data,
                fileName: url.lastPathComponent,
                mimeType: mime
            )
            self.detail = try await store.attachSubmissionEvidence(
                submissionID: detail.id,
                criterionID: criterionID,
                fileAssetID: asset.id,
                step: detail.editableStep ?? 1
            )
            onToast(language == .en ? "Evidence attached" : "Đã đính kèm minh chứng", false)
        } catch {
            onToast(error.localizedDescription, true)
        }
    }

    private func removeEvidence(_ evidenceID: String) async {
        guard let detail else { return }
        do {
            self.detail = try await store.deleteSubmissionEvidence(submissionID: detail.id, evidenceID: evidenceID)
            onToast(language == .en ? "Evidence removed" : "Đã xóa minh chứng", false)
        } catch {
            onToast(error.localizedDescription, true)
        }
    }
}

private struct DisciplinePDFPreviewSheet<PDFContent: View>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let title: String
    let fileURL: URL
    let language: AppLanguage
    let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent

    @State private var currentPage = 1
    @State private var totalPages = 1
    @State private var theme: ReaderTheme = .light
    @State private var searchController = LibraryPDFSearchController()

    var body: some View {
        ZStack {
            palette.canvas.ignoresSafeArea()
            let context = LibraryPDFReaderContext(
                bookID: "discipline-\(fileURL.lastPathComponent)",
                fileURL: fileURL,
                data: Data(),
                searchController: searchController
            ) { pages, _ in
                if pages > 0 { totalPages = pages }
            }
            pdfContent(context, $currentPage, theme)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .bottom) {
            if totalPages > 1 {
                Text("\(language == .en ? "Page" : "Trang") \(currentPage) / \(totalPages)")
                    .vauTextStyle(.code)
                    .foregroundStyle(palette.primaryInk)
                    .padding(.horizontal, VAUSpacing.md)
                    .padding(.vertical, VAUSpacing.xs)
                    .vauFloatingGlass(in: Capsule(), interactive: false)
                    .padding(.bottom, VAUSpacing.md)
            }
        }
        .navigationTitle(language == .en ? "Conduct PDF · \(title)" : "Phiếu DRL · \(title)")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.string("common.close", language: language)) {
                    dismiss()
                }
            }
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: fileURL) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }
}

private struct DisciplineAppealComposerSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let store: DisciplineStore
    let result: DisciplineResultItem
    let language: AppLanguage
    let onSubmitted: (DisciplineAppealSummary) -> Void

    private struct SelectedCriterionDraft {
        var requestedScoreText: String
        var studentNote: String
    }

    @State private var detail: DisciplineSubmissionDetail?
    @State private var isLoadingCriteria = true
    @State private var selectedPeriodID: String?
    @State private var appealType: DisciplineAppealType = .complaint
    @State private var reason: String = ""
    @State private var includeGeneralRequest = false
    @State private var generalNote = ""
    @State private var criterionQuery = ""
    @State private var selectedCriteria: [String: SelectedCriterionDraft] = [:]
    @State private var uploadedFiles: [DisciplineFileAsset] = []
    @State private var isUploadingFile = false
    @State private var showsFileImporter = false
    @State private var isSubmitting = false
    @State private var showsConfirm = false
    @State private var errorMessage: String?
    #if canImport(PhotosUI) && os(iOS)
    @State private var photoPickerItems: [PhotosPickerItem] = []
    #endif

    private var availablePeriods: [DisciplineAppealPeriod] {
        let fromDetail = detail?.openAppealPeriods ?? []
        let combined = fromDetail.isEmpty ? result.openAppealPeriods : fromDetail
        return combined.filter(\.canSubmitAny)
    }

    private var activePeriod: DisciplineAppealPeriod? {
        availablePeriods.first(where: { $0.id == selectedPeriodID }) ?? availablePeriods.first
    }

    private var allowedTypes: [DisciplineAppealType] {
        guard let period = activePeriod else { return DisciplineAppealType.allCases }
        var types: [DisciplineAppealType] = []
        if period.canSubmitComplaint { types.append(.complaint) }
        if period.canSubmitSupplement { types.append(.supplement) }
        return types.isEmpty ? DisciplineAppealType.allCases : types
    }

    private var filteredAppealableCriteria: [DisciplineCriterion] {
        let base = detail?.appealableCriteria ?? []
        let trimmed = criterionQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        let needle = RoomCodeNormalizer.foldVietnameseDiacritics(trimmed).lowercased()
        return base.filter { item in
            let hay = RoomCodeNormalizer.foldVietnameseDiacritics("\(item.code) \(item.content)").lowercased()
            return hay.contains(needle)
        }
    }

    private var canSubmitForm: Bool {
        let hasReason = !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasSelection = !selectedCriteria.isEmpty || includeGeneralRequest
        return hasReason && hasSelection && !isSubmitting && !isUploadingFile
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                periodSection

                if allowedTypes.count > 1 {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        SectionHeader(language == .en ? "Appeal Type" : "Loại hồ sơ")
                        FlightSelector(allowedTypes, value: $appealType) { type in
                            type.label(language: language)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    SectionHeader(language == .en ? "General Reason" : "Lý do phúc khảo *")
                    ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.card) {
                        TextEditor(text: $reason)
                            .scrollContentBackground(.hidden)
                            .vauTextStyle(.callout)
                            .foregroundStyle(palette.primaryInk)
                            .frame(minHeight: 88)
                    }
                }

                criteriaSelectionSection

                evidenceUploadSection

                if let errorMessage {
                    Text(errorMessage)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.danger)
                        .padding(VAUSpacing.sm)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.subtleDangerFill, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
            .padding(.bottom, 90)
        }
        .background(palette.canvas)
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                ObsidianDivider()
                Button {
                    if let validationError = validatePayload() {
                        errorMessage = validationError
                    } else {
                        errorMessage = nil
                        showsConfirm = true
                    }
                } label: {
                    HStack(spacing: VAUSpacing.xs) {
                        if isSubmitting {
                            ProgressView().controlSize(.small).tint(palette.onAccent)
                        } else {
                            Image(systemName: "paperplane.fill")
                        }
                        Text(language == .en ? "Submit Appeal" : "Gửi hồ sơ phúc khảo")
                            .vauTextStyle(.subheadline)
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(palette.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(
                        canSubmitForm ? palette.accentBlue : palette.accentBlue.opacity(0.4),
                        in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                    )
                }
                .buttonStyle(.obsidianPressable)
                .disabled(!canSubmitForm)
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.sm)
                .background(palette.surface.opacity(0.96))
            }
        }
        .navigationTitle(language == .en ? "Submit Appeal" : "Gửi phúc khảo DRL")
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
        .task {
            await loadCriteria()
        }
        .fileImporter(
            isPresented: $showsFileImporter,
            allowedContentTypes: [.pdf, .image],
            allowsMultipleSelection: true
        ) { result in
            Task { await handleImportedFiles(result) }
        }
        #if canImport(PhotosUI) && os(iOS)
        .onChange(of: photoPickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                await handlePickedPhotos(items)
                photoPickerItems = []
            }
        }
        #endif
        .confirmationDialog(
            language == .en ? "Confirm Appeal Submission?" : "Xác nhận gửi hồ sơ phúc khảo?",
            isPresented: $showsConfirm,
            titleVisibility: .visible
        ) {
            Button(language == .en ? "Submit" : "Xác nhận gửi") {
                Task { await submitNow() }
            }
            Button(L10n.string("common.cancel", language: language), role: .cancel) {}
        } message: {
            Text(
                language == .en
                    ? "Each appeal period has a limited number of rounds. Please double-check your selected criteria and evidence."
                    : "Mỗi đợt phúc khảo chỉ giới hạn số lượt gửi. Hãy kiểm tra kỹ các tiêu chí và minh chứng trước khi nộp."
            )
        }
    }

    private var periodSection: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                HStack {
                    Text(result.semesterName)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                    Spacer()
                    Text("\(DisciplineDateFormat.formatScore(result.totalScore)) / 100")
                        .vauTextStyle(.codeLarge)
                        .foregroundStyle(palette.accentBlue)
                }

                if let period = activePeriod {
                    ObsidianDivider()
                    Text(period.name)
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.primaryInk)
                    HStack(spacing: VAUSpacing.sm) {
                        if let close = period.formattedCloseDate {
                            Label(close, systemImage: "calendar.badge.clock")
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.secondaryInk)
                        }
                        Spacer()
                        let remaining = max(0, period.maxRoundsPerStudent - period.usedRounds)
                        Text(
                            language == .en
                                ? "Rounds left: \(remaining)/\(period.maxRoundsPerStudent)"
                                : "Lượt còn lại: \(remaining)/\(period.maxRoundsPerStudent)"
                        )
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.accentCopper)
                    }
                }
            }
        }
    }

    private var criteriaSelectionSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            HStack {
                SectionHeader(language == .en ? "Criteria to Appeal" : "Chọn tiêu chí phúc khảo")
                Spacer()
                let count = selectedCriteria.count + (includeGeneralRequest ? 1 : 0)
                if count > 0 {
                    StatusPill("\(count)", tone: .blue, compact: true)
                }
            }

            ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.card) {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    Toggle(isOn: $includeGeneralRequest) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(language == .en ? "General / Overall Request" : "Đề nghị chung / tổng thể")
                                .vauTextStyle(.subheadline)
                                .foregroundStyle(palette.primaryInk)
                            Text(language == .en ? "Use if not tied to a single criterion" : "Dùng khi nội dung không thuộc riêng 1 tiêu chí")
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.secondaryInk)
                        }
                    }
                    .tint(palette.accentBlue)

                    if includeGeneralRequest {
                        TextField(
                            language == .en ? "General request note..." : "Ghi chú đề nghị chung...",
                            text: $generalNote
                        )
                        .vauTextStyle(.footnote)
                        .padding(VAUSpacing.xs)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    ObsidianDivider()

                    HStack(spacing: VAUSpacing.xs) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(palette.tertiaryInk)
                        TextField(
                            language == .en ? "Search criteria code or text..." : "Tìm mã hoặc nội dung tiêu chí...",
                            text: $criterionQuery
                        )
                        .vauTextStyle(.callout)
                    }
                    .padding(.horizontal, VAUSpacing.sm)
                    .padding(.vertical, 8)
                    .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))

                    if isLoadingCriteria {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .padding(.vertical, VAUSpacing.md)
                    } else {
                        VStack(spacing: VAUSpacing.xs) {
                            ForEach(filteredAppealableCriteria) { criterion in
                                appealCriterionRow(criterion)
                            }
                        }
                    }
                }
            }
        }
    }

    private func appealCriterionRow(_ criterion: DisciplineCriterion) -> some View {
        let isSelected = selectedCriteria[criterion.id] != nil
        let currentScore = detail?.effectiveScore(forCriterionID: criterion.id) ?? 0

        return VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            Button {
                if isSelected {
                    selectedCriteria.removeValue(forKey: criterion.id)
                } else {
                    selectedCriteria[criterion.id] = SelectedCriterionDraft(
                        requestedScoreText: criterion.isAcademicScore ? "" : DisciplineDateFormat.formatScore(criterion.maxScore),
                        studentNote: ""
                    )
                }
            } label: {
                HStack(alignment: .top, spacing: VAUSpacing.sm) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18))
                        .foregroundStyle(isSelected ? palette.accentBlue : palette.tertiaryInk)
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: VAUSpacing.xs) {
                            Text(criterion.code)
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.accentBlue)
                            Text(
                                (language == .en ? "Current: " : "Hiện tại: ")
                                    + DisciplineDateFormat.formatScore(currentScore)
                                    + " / \(DisciplineDateFormat.formatScore(criterion.maxScore))"
                            )
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.secondaryInk)
                        }
                        Text(criterion.content)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isSelected {
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    if criterion.isAcademicScore {
                        Text(
                            language == .en
                                ? "Academic GPA score is re-synced automatically from the training system."
                                : "Tiêu chí điểm học tập sẽ được đối chiếu tự động từ hệ thống đào tạo."
                        )
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(palette.accentBlue)
                    } else {
                        HStack(spacing: VAUSpacing.sm) {
                            Text(language == .en ? "Requested score:" : "Điểm đề nghị:")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.secondaryInk)
                            TextField(
                                "\(DisciplineDateFormat.formatScore(criterion.minScore))..\(DisciplineDateFormat.formatScore(criterion.maxScore))",
                                text: Binding(
                                    get: { selectedCriteria[criterion.id]?.requestedScoreText ?? "" },
                                    set: { selectedCriteria[criterion.id]?.requestedScoreText = $0 }
                                )
                            )
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                            .vauTextStyle(.codeLarge)
                            .frame(width: 74)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(palette.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                    }

                    TextField(
                        language == .en ? "Criterion note..." : "Lý do / hoạt động cho tiêu chí này...",
                        text: Binding(
                            get: { selectedCriteria[criterion.id]?.studentNote ?? "" },
                            set: { selectedCriteria[criterion.id]?.studentNote = $0 }
                        )
                    )
                    .vauTextStyle(.footnote)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .padding(.leading, 28)
            }
        }
        .padding(VAUSpacing.sm)
        .background(
            isSelected ? palette.subtleBlueFill : palette.elevatedSurface,
            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
        )
    }

    private var evidenceUploadSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(language == .en ? "Supporting Evidence" : "Minh chứng đính kèm")
            ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.card) {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    HStack(spacing: VAUSpacing.sm) {
                        #if canImport(PhotosUI) && os(iOS)
                        PhotosPicker(
                            selection: $photoPickerItems,
                            maxSelectionCount: 5,
                            matching: .images
                        ) {
                            Label(language == .en ? "Photos" : "Chọn ảnh", systemImage: "photo.on.rectangle")
                                .font(VAUType.footnoteMedium)
                                .foregroundStyle(palette.accentBlue)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(palette.subtleBlueFill, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                        }
                        #endif

                        Button {
                            showsFileImporter = true
                        } label: {
                            Label(language == .en ? "Files / PDF" : "Chọn tệp PDF", systemImage: "doc.badge.plus")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.primaryInk)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .disabled(isUploadingFile)

                    if isUploadingFile {
                        HStack(spacing: VAUSpacing.xs) {
                            ProgressView().controlSize(.small)
                            Text(language == .en ? "Uploading evidence..." : "Đang tải tệp minh chứng lên...")
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                        }
                    }

                    ForEach(uploadedFiles) { file in
                        HStack(spacing: VAUSpacing.xs) {
                            Image(systemName: "paperclip")
                                .foregroundStyle(palette.accentBlue)
                            Text(file.fileName)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.primaryInk)
                                .lineLimit(1)
                            Spacer()
                            Button {
                                uploadedFiles.removeAll { $0.id == file.id }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(palette.tertiaryInk)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, 6)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
    }

    private func loadCriteria() async {
        defer { isLoadingCriteria = false }
        if let submissionID = result.submissionID {
            detail = try? await store.loadSubmissionDetail(id: submissionID, force: false)
        }
        if selectedPeriodID == nil {
            selectedPeriodID = availablePeriods.first?.id
        }
        if let firstType = allowedTypes.first {
            appealType = firstType
        }
    }

    private func validatePayload() -> String? {
        if reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return language == .en ? "Please enter an appeal reason." : "Vui lòng nhập lý do phúc khảo."
        }
        if selectedCriteria.isEmpty && !includeGeneralRequest {
            return language == .en
                ? "Select at least one criterion or enable General Request."
                : "Vui lòng chọn ít nhất 1 tiêu chí hoặc bật Đề nghị chung."
        }
        for (criterionID, draft) in selectedCriteria {
            guard let criterion = detail?.appealableCriteria.first(where: { $0.id == criterionID }) else { continue }
            if !criterion.isAcademicScore {
                let normalized = draft.requestedScoreText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
                guard let score = Double(normalized), score >= criterion.minScore, score <= criterion.maxScore else {
                    return language == .en
                        ? "Invalid requested score for \(criterion.code)."
                        : "Điểm đề nghị ở mục \(criterion.code) phải nằm trong [\(DisciplineDateFormat.formatScore(criterion.minScore))..\(DisciplineDateFormat.formatScore(criterion.maxScore))]."
                }
            }
        }
        return nil
    }

    private func submitNow() async {
        guard let submissionID = result.submissionID else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        var items: [DisciplineAppealItemInput] = []
        for criterion in detail?.appealableCriteria ?? [] {
            guard let draft = selectedCriteria[criterion.id] else { continue }
            let parsedScore: Double?
            if criterion.isAcademicScore {
                parsedScore = nil
            } else {
                parsedScore = Double(draft.requestedScoreText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines))
            }
            let note = draft.studentNote.trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(
                DisciplineAppealItemInput(
                    criterionId: criterion.id,
                    requestedScore: parsedScore,
                    studentNote: note.isEmpty ? nil : note,
                    fileAssetIds: []
                )
            )
        }
        if includeGeneralRequest {
            let note = generalNote.trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(
                DisciplineAppealItemInput(
                    criterionId: nil,
                    requestedScore: nil,
                    studentNote: note.isEmpty ? nil : note,
                    fileAssetIds: nil
                )
            )
        }

        let payload = DisciplineAppealCreatePayload(
            appealType: appealType,
            appealPeriodId: activePeriod?.id,
            reason: reason.trimmingCharacters(in: .whitespacesAndNewlines),
            items: items,
            fileAssetIds: uploadedFiles.map(\.id)
        )

        do {
            let created = try await store.submitAppeal(submissionID: submissionID, payload: payload)
            onSubmitted(created)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleImportedFiles(_ result: Result<[URL], Error>) async {
        guard case let .success(urls) = result else { return }
        isUploadingFile = true
        defer { isUploadingFile = false }
        for url in urls {
            let secured = url.startAccessingSecurityScopedResource()
            defer { if secured { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let uploaded = try await store.uploadEvidence(
                    data: data,
                    fileName: url.lastPathComponent,
                    mimeType: mimeType(for: url)
                )
                uploadedFiles.append(uploaded)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    #if canImport(PhotosUI) && os(iOS)
    private func handlePickedPhotos(_ items: [PhotosPickerItem]) async {
        isUploadingFile = true
        defer { isUploadingFile = false }
        for (idx, item) in items.enumerated() {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { continue }
                let uploaded = try await store.uploadEvidence(
                    data: data,
                    fileName: "minh-chung-\(Int(Date().timeIntervalSince1970))-\(idx + 1).jpg",
                    mimeType: "image/jpeg"
                )
                uploadedFiles.append(uploaded)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
    #endif
}

private struct DisciplineAppealDetailSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let store: DisciplineStore
    let summary: DisciplineAppealSummary
    let language: AppLanguage
    let onToast: (String, Bool) -> Void

    @State private var detail: DisciplineAppealDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showsWithdrawConfirm = false
    @State private var isWithdrawing = false
    @State private var supplementNote = ""
    @State private var supplementFiles: [DisciplineFileAsset] = []
    @State private var isUploadingSupplement = false
    @State private var isSubmittingSupplement = false
    @State private var showsSupplementImporter = false

    var body: some View {
        ZStack {
            palette.canvas.ignoresSafeArea()

            if isLoading && detail == nil {
                ProgressView()
            } else if let errorMessage, detail == nil {
                VAUErrorRetryView(
                    title: L10n.string("common.error", language: language),
                    message: errorMessage,
                    retryTitle: L10n.string("common.retry", language: language)
                ) {
                    Task { await loadDetail(force: true) }
                }
                .padding(VAUSpacing.md)
            } else if let detail {
                detailContent(detail)
            }
        }
        .navigationTitle(summary.code.isEmpty ? (language == .en ? "Appeal Detail" : "Chi tiết phúc khảo") : summary.code)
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
        .task(id: summary.id) {
            await loadDetail(force: false)
        }
        .fileImporter(
            isPresented: $showsSupplementImporter,
            allowedContentTypes: [.pdf, .image],
            allowsMultipleSelection: true
        ) { result in
            Task { await handleSupplementFiles(result) }
        }
        .confirmationDialog(
            language == .en ? "Withdraw this appeal?" : "Rút hồ sơ phúc khảo này?",
            isPresented: $showsWithdrawConfirm,
            titleVisibility: .visible
        ) {
            Button(language == .en ? "Withdraw Appeal" : "Rút hồ sơ", role: .destructive) {
                Task { await withdraw() }
            }
            Button(L10n.string("common.cancel", language: language), role: .cancel) {}
        }
    }

    private func detailContent(_ detail: DisciplineAppealDetail) -> some View {
        let statusTone = DisciplineTone.forAppealStatus(detail.status)

        return ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        HStack {
                            Text(detail.code.isEmpty ? "PK" : detail.code)
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)
                            Spacer()
                            StatusPill(
                                DisciplineDateFormat.appealStatusLabel(
                                    detail.status,
                                    rejectedAtStage: detail.rejectedAtStage,
                                    language: language
                                ),
                                tone: statusTone,
                                compact: true
                            )
                        }

                        if let typeLabel = DisciplineAppealType(rawValue: detail.appealType)?.label(language: language) {
                            Text(typeLabel)
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.accentBlue)
                        }

                        if let reason = detail.reason, !reason.isEmpty {
                            ObsidianDivider()
                            Text(reason)
                                .vauTextStyle(.callout)
                                .foregroundStyle(palette.primaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if let created = DisciplineDateFormat.shortVN(detail.createdAtUtc) {
                            Text((language == .en ? "Submitted: " : "Ngày gửi: ") + created)
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.tertiaryInk)
                        }
                    }
                }

                if detail.status == "NeedsSupplement" && detail.canResubmitSupplement {
                    supplementResubmitCard(detail)
                }

                if !detail.items.isEmpty {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        SectionHeader(language == .en ? "Appealed Criteria" : "Tiêu chí đề nghị")
                        ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                            VStack(spacing: 0) {
                                ForEach(Array(detail.items.enumerated()), id: \.element.id) { idx, item in
                                    if idx > 0 { ObsidianDivider(inset: VAUSpacing.md) }
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text(item.criterionCode ?? (language == .en ? "General" : "Chung"))
                                                .vauTextStyle(.code)
                                                .foregroundStyle(palette.accentBlue)
                                            Spacer()
                                            HStack(spacing: VAUSpacing.xs) {
                                                if let before = item.currentScore {
                                                    Text(DisciplineDateFormat.formatScore(before))
                                                        .vauTextStyle(.code)
                                                        .foregroundStyle(palette.secondaryInk)
                                                }
                                                if item.isAcademicScore {
                                                    Text("→ KQHT")
                                                        .vauTextStyle(.code)
                                                        .foregroundStyle(palette.accentBlue)
                                                } else if let req = item.requestedScore {
                                                    Text("→ \(DisciplineDateFormat.formatScore(req))")
                                                        .vauTextStyle(.code)
                                                        .foregroundStyle(palette.accentCopper)
                                                }
                                                if let approved = item.approvedScore {
                                                    Text("✓ \(DisciplineDateFormat.formatScore(approved))")
                                                        .vauTextStyle(.code)
                                                        .foregroundStyle(palette.success)
                                                }
                                            }
                                        }
                                        if let content = item.criterionContent, !content.isEmpty {
                                            Text(content)
                                                .vauTextStyle(.footnote)
                                                .foregroundStyle(palette.primaryInk)
                                        }
                                        if let note = item.studentNote, !note.isEmpty {
                                            Text((language == .en ? "Note: " : "Ghi chú SV: ") + note)
                                                .vauTextStyle(.timestamp)
                                                .foregroundStyle(palette.secondaryInk)
                                        }
                                        if let reviewer = item.reviewerNote, !reviewer.isEmpty {
                                            Text((language == .en ? "Reviewer: " : "Phản hồi: ") + reviewer)
                                                .vauTextStyle(.timestamp)
                                                .foregroundStyle(palette.accentBlue)
                                        }
                                    }
                                    .padding(VAUSpacing.md)
                                }
                            }
                        }
                    }
                }

                let notes: [(String, String)] = [
                    (language == .en ? "Academic Advisor" : "Cố vấn học tập", detail.advisorDecisionNote ?? ""),
                    (language == .en ? "Faculty" : "Khoa", detail.facultyDecisionNote ?? ""),
                    (language == .en ? "Student Affairs" : "Phòng TS&CTSV", detail.studentAffairsNote ?? ""),
                ].filter { !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

                if !notes.isEmpty {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        SectionHeader(language == .en ? "Review Decisions" : "Kết quả xét duyệt")
                        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                                ForEach(notes, id: \.0) { stage, note in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(stage)
                                            .vauTextStyle(.footnoteMedium)
                                            .foregroundStyle(palette.accentBlue)
                                        Text(note)
                                            .vauTextStyle(.callout)
                                            .foregroundStyle(palette.primaryInk)
                                    }
                                }
                            }
                        }
                    }
                }

                if !detail.files.isEmpty {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        SectionHeader(language == .en ? "Attachments" : "Minh chứng đã gửi")
                        ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.card) {
                            VStack(spacing: VAUSpacing.xs) {
                                ForEach(detail.files) { file in
                                    HStack(spacing: VAUSpacing.xs) {
                                        Image(systemName: "paperclip")
                                            .foregroundStyle(palette.accentBlue)
                                        Text(file.fileName)
                                            .vauTextStyle(.footnote)
                                            .foregroundStyle(palette.primaryInk)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                    }
                }

                if detail.canWithdraw {
                    Button(role: .destructive) {
                        showsWithdrawConfirm = true
                    } label: {
                        HStack(spacing: VAUSpacing.xs) {
                            if isWithdrawing {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.uturn.backward.circle")
                            }
                            Text(language == .en ? "Withdraw Appeal" : "Rút hồ sơ phúc khảo")
                                .vauTextStyle(.subheadline)
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(palette.danger)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(palette.subtleDangerFill, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(isWithdrawing)
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.xl)
        }
        .scrollIndicators(.hidden)
    }

    private func supplementResubmitCard(_ detail: DisciplineAppealDetail) -> some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(spacing: VAUSpacing.xs) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(palette.warning)
                    Text(language == .en ? "Supplement Requested" : "Yêu cầu bổ sung minh chứng")
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                }

                if let reqNote = detail.supplementRequestNote, !reqNote.isEmpty {
                    Text(reqNote)
                        .vauTextStyle(.callout)
                        .foregroundStyle(palette.secondaryInk)
                }

                TextField(
                    language == .en ? "Explain your supplemental evidence..." : "Nội dung giải trình bổ sung...",
                    text: $supplementNote,
                    axis: .vertical
                )
                .lineLimit(3...6)
                .vauTextStyle(.callout)
                .padding(VAUSpacing.sm)
                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))

                Button {
                    showsSupplementImporter = true
                } label: {
                    Label(
                        isUploadingSupplement
                            ? (language == .en ? "Uploading..." : "Đang tải tệp...")
                            : (language == .en ? "Attach PDF / Image" : "Đính kèm tệp bổ sung"),
                        systemImage: "paperclip"
                    )
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.accentBlue)
                }
                .disabled(isUploadingSupplement)

                ForEach(supplementFiles) { file in
                    HStack {
                        Text(file.fileName)
                            .vauTextStyle(.footnote)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            supplementFiles.removeAll { $0.id == file.id }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(palette.tertiaryInk)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    Task { await resubmitSupplement() }
                } label: {
                    HStack(spacing: VAUSpacing.xs) {
                        if isSubmittingSupplement {
                            ProgressView().controlSize(.small).tint(palette.onAccent)
                        }
                        Text(language == .en ? "Submit Supplement" : "Gửi bổ sung minh chứng")
                            .vauTextStyle(.subheadline)
                            .fontWeight(.semibold)
                    }
                    .foregroundStyle(palette.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                }
                .buttonStyle(.obsidianPressable)
                .disabled(supplementNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmittingSupplement || isUploadingSupplement)
            }
        }
    }

    private func loadDetail(force: Bool) async {
        isLoading = true
        errorMessage = nil
        do {
            detail = try await store.loadAppealDetail(id: summary.id, force: force)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func withdraw() async {
        isWithdrawing = true
        defer { isWithdrawing = false }
        do {
            detail = try await store.withdrawAppeal(id: summary.id)
            onToast(language == .en ? "Appeal withdrawn" : "Đã rút hồ sơ phúc khảo", false)
        } catch {
            onToast(error.localizedDescription, true)
        }
    }

    private func handleSupplementFiles(_ result: Result<[URL], Error>) async {
        guard case let .success(urls) = result else { return }
        isUploadingSupplement = true
        defer { isUploadingSupplement = false }
        for url in urls {
            let secured = url.startAccessingSecurityScopedResource()
            defer { if secured { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let uploaded = try await store.uploadEvidence(
                    data: data,
                    fileName: url.lastPathComponent,
                    mimeType: mimeType(for: url)
                )
                supplementFiles.append(uploaded)
            } catch {
                onToast(error.localizedDescription, true)
            }
        }
    }

    private func resubmitSupplement() async {
        isSubmittingSupplement = true
        defer { isSubmittingSupplement = false }
        do {
            let payload = DisciplineAppealSupplementPayload(
                responseNote: supplementNote.trimmingCharacters(in: .whitespacesAndNewlines),
                fileAssetIds: supplementFiles.map(\.id)
            )
            detail = try await store.resubmitAppealSupplement(id: summary.id, payload: payload)
            supplementNote = ""
            supplementFiles = []
            onToast(language == .en ? "Supplement submitted" : "Đã gửi bổ sung minh chứng", false)
        } catch {
            onToast(error.localizedDescription, true)
        }
    }
}

private func mimeType(for url: URL) -> String {
    let ext = url.pathExtension.lowercased()
    switch ext {
    case "pdf": return "application/pdf"
    case "png": return "image/png"
    case "heic": return "image/heic"
    case "webp": return "image/webp"
    default: return "image/jpeg"
    }
}
