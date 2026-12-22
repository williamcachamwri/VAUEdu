import SwiftUI
import VAUCore
import VAUDesignSystem

public struct SurveysView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable private var store: SurveyStore
    private let language: AppLanguage

    @State private var selectedSummary: SurveySummary?
    @State private var showsBatchConfirm = false
    @State private var toasts = ToastQueue()
    @State private var hapticTick = 0

    public init(store: SurveyStore, language: AppLanguage = .vi) {
        self.store = store
        self.language = language
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                FlightHeading(
                    language == .en ? "Surveys" : "Khảo sát",
                    symbol: "checklist"
                )

                MetricStrip(
                    items: [
                        MetricTileItem(
                            id: "survey-pending",
                            label: language == .en ? "Pending" : "Chưa làm",
                            value: "\(store.pendingSurveys.count)",
                            tone: store.pendingSurveys.isEmpty ? .neutral : .copper
                        ),
                        MetricTileItem(
                            id: "survey-completed",
                            label: language == .en ? "Completed" : "Đã làm",
                            value: "\(store.completedSurveys.count)",
                            tone: .success
                        ),
                        MetricTileItem(
                            id: "survey-mandatory",
                            label: language == .en ? "Required" : "Bắt buộc",
                            value: "\(store.mandatoryPendingCount)",
                            tone: store.mandatoryPendingCount > 0 ? .danger : .blue
                        ),
                    ]
                )

                FlightSelector(SurveyListStatus.allCases, value: $store.selectedTab) { tab in
                    switch tab {
                    case .pending:
                        (language == .en ? "Pending" : "Chưa khảo sát") + " (\(store.pendingSurveys.count))"
                    case .completed:
                        (language == .en ? "Completed" : "Đã khảo sát") + " (\(store.completedSurveys.count))"
                    }
                }

                if store.selectedTab == .pending && !store.pendingSurveys.isEmpty {
                    autoCompleteBanner
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                contentBody
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.xl)
        }
        .background(palette.canvas)
        .scrollIndicators(.hidden)
        .navigationTitle(language == .en ? "Surveys" : "Khảo sát")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable {
            await store.loadLists(force: true)
        }
        .task(id: ObjectIdentifier(store)) {
            await store.loadLists(force: false)
        }
        .sheet(item: $selectedSummary) { summary in
            NavigationStack {
                SurveyDetailView(
                    store: store,
                    summary: summary,
                    language: language,
                    onFinishedAction: { message, isFailure in
                        toasts.show(message, failure: isFailure)
                    }
                )
            }
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            language == .en ? "Auto-submit all pending surveys?" : "Tự động nộp tất cả khảo sát?",
            isPresented: $showsBatchConfirm,
            titleVisibility: .visible
        ) {
            Button(
                language == .en
                    ? "Auto-Submit All (\(store.pendingSurveys.count))"
                    : "Tự động nộp tất cả (\(store.pendingSurveys.count))"
            ) {
                hapticTick += 1
                Task {
                    let result = await store.autoCompleteAllPending()
                    if result.failedCount == 0 {
                        toasts.show(
                            language == .en
                                ? "Submitted \(result.submittedCount) surveys"
                                : "Đã tự động nộp \(result.submittedCount) phiếu khảo sát"
                        )
                    } else {
                        toasts.show(
                            language == .en
                                ? "Submitted \(result.submittedCount), failed \(result.failedCount)"
                                : "Đã nộp \(result.submittedCount), lỗi \(result.failedCount) phiếu",
                            failure: result.submittedCount == 0
                        )
                    }
                }
            }
            Button(L10n.string("common.cancel", language: language), role: .cancel) {}
        } message: {
            Text(
                language == .en
                    ? "Selects \"Hoàn toàn đồng ý\" for every question, fills \"Không có\" in comment fields, and submits all \(store.pendingSurveys.count) pending surveys automatically."
                    : "Hệ thống sẽ tự động chọn «Hoàn toàn đồng ý» cho mọi câu hỏi, điền «Không có» ở ô góp ý cuối và nộp toàn bộ \(store.pendingSurveys.count) phiếu chưa khảo sát."
            )
        }
        .toastStack(toasts)
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
    }

    private var autoCompleteBanner: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(alignment: .center, spacing: VAUSpacing.sm) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(palette.accentBlue)
                        .frame(width: 34, height: 34)
                        .background(palette.accentBlue.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(language == .en ? "Auto-Submit All Surveys" : "Tự động nộp tất cả khảo sát")
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                        Text(
                            language == .en
                                ? "Selects \"Hoàn toàn đồng ý\", fills \"Không có\", and submits all pending forms at once."
                                : "Tự chọn «Hoàn toàn đồng ý», điền «Không có» và nộp hàng loạt không cần mở từng phiếu."
                        )
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let progress = store.batchProgress {
                    VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                        ProgressView(
                            value: Double(progress.completed),
                            total: Double(max(1, progress.total))
                        )
                        .tint(palette.accentBlue)
                        Text(
                            language == .en
                                ? "Submitting \(min(progress.completed + 1, progress.total))/\(progress.total): \(progress.currentTitle)"
                                : "Đang tự động nộp \(min(progress.completed + 1, progress.total))/\(progress.total): \(progress.currentTitle)"
                        )
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                    }
                } else {
                    Button {
                        showsBatchConfirm = true
                    } label: {
                        HStack(spacing: VAUSpacing.xs) {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 13, weight: .semibold))
                            Text(
                                language == .en
                                    ? "Auto-Submit All (\(store.pendingSurveys.count))"
                                    : "Tự động nộp tất cả (\(store.pendingSurveys.count))"
                            )
                            .vauTextStyle(.subheadline)
                            .fontWeight(.semibold)
                        }
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            palette.accentBlue,
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(store.isMutating)
                }
            }
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        switch store.loadState {
        case .idle, .loading:
            VStack(spacing: VAUSpacing.sm) {
                ForEach(0..<3, id: \.self) { _ in
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            VAUSkeletonBlock(width: 110, height: 14)
                            VAUSkeletonBlock(height: 18)
                            VAUSkeletonBlock(width: 180, height: 14)
                        }
                    }
                }
            }
        case let .failed(message):
            VAUErrorRetryView(
                title: L10n.string("common.error", language: language),
                message: message,
                retryTitle: L10n.string("common.retry", language: language)
            ) {
                Task { await store.loadLists(force: true) }
            }
        case .loaded:
            let items = store.displayedSurveys
            if items.isEmpty {
                VAUEmptyStateView(
                    systemImage: store.selectedTab == .pending ? "checkmark.seal" : "doc.text",
                    title: store.selectedTab == .pending
                        ? (language == .en ? "All caught up" : "Không còn phiếu cần khảo sát")
                        : (language == .en ? "No completed surveys yet" : "Chưa có phiếu đã khảo sát"),
                    message: store.selectedTab == .pending
                        ? (language == .en
                            ? "New course and institutional surveys will appear here."
                            : "Khi có phiếu khảo sát môn học mới, danh sách sẽ xuất hiện tại đây.")
                        : (language == .en
                            ? "Submitted surveys stay available here for review or updates."
                            : "Các phiếu đã gửi sẽ được lưu tại đây để bạn xem lại hoặc cập nhật.")
                )
            } else {
                LazyVStack(spacing: VAUSpacing.sm) {
                    ForEach(items) { item in
                        surveyRow(item)
                    }
                }
                .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: store.selectedTab)
            }
        }
    }

    private func surveyRow(_ item: SurveySummary) -> some View {
        Button {
            selectedSummary = item
        } label: {
            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    HStack(spacing: VAUSpacing.xs) {
                        if item.mandatory {
                            StatusPill(
                                language == .en ? "Required" : "Bắt buộc",
                                tone: .danger,
                                compact: true
                            )
                        }
                        if item.status == .pending && item.isDraft {
                            StatusPill(
                                language == .en ? "Draft" : "Đã lưu nháp",
                                tone: .copper,
                                compact: true
                            )
                        } else if item.status == .completed {
                            StatusPill(
                                language == .en ? "Submitted" : "Đã gửi",
                                tone: .success,
                                compact: true
                            )
                        }
                        if item.status == .completed && item.canUpdate {
                            StatusPill(
                                language == .en ? "Editable" : "Sửa được",
                                tone: .blue,
                                compact: true
                            )
                        }
                        Spacer(minLength: 0)
                        if let deadline = item.formattedDeadline {
                            Text(deadline)
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.tertiaryInk)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }

                    HStack(alignment: .top, spacing: VAUSpacing.sm) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.displayHeading)
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)

                            if let courseCode = item.courseCode, !courseCode.isEmpty {
                                Text(courseCode)
                                    .vauTextStyle(.code)
                                    .foregroundStyle(palette.accentBlue)
                            }

                            if let lecturer = item.lecturerName, !lecturer.isEmpty {
                                Label(lecturer, systemImage: "person")
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
                                    .lineLimit(1)
                            }

                            if item.displayHeading != item.title {
                                Text(item.title)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.tertiaryInk)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(VAUType.footnote)
                            .foregroundStyle(palette.tertiaryInk)
                            .padding(.top, 4)
                    }
                }
            }
        }
        .buttonStyle(.obsidianPressable)
    }
}

private struct SurveyDetailView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable var store: SurveyStore
    let summary: SurveySummary
    let language: AppLanguage
    let onFinishedAction: (String, Bool) -> Void

    @State private var showsSubmitConfirm = false
    @State private var localToasts = ToastQueue()
    @State private var hapticTick = 0

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    if store.isLoadingDetail {
                        loadingBody
                    } else if let error = store.detailErrorMessage {
                        VAUErrorRetryView(
                            title: L10n.string("common.error", language: language),
                            message: error,
                            retryTitle: L10n.string("common.retry", language: language)
                        ) {
                            Task { await store.openSurvey(summary) }
                        }
                    } else if let detail = store.activeDetail {
                        headerCard(detail)

                        if store.canEditActiveSurvey {
                            quickActionBar
                        }

                        ForEach(detail.sections) { section in
                            sectionCard(section)
                        }

                        if let footer = detail.plainFooter {
                            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                                Text(footer)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.tertiaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.md)
                .padding(.bottom, VAUSpacing.lg)
            }
            .background(palette.canvas)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(summary.displayHeading)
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
            .safeAreaInset(edge: .bottom) {
                if store.activeDetail != nil && store.canEditActiveSurvey {
                    bottomActionBar(scrollProxy: scrollProxy)
                }
            }
        }
        .task(id: summary.id) {
            await store.openSurvey(summary)
        }
        .onDisappear {
            store.closeDetail()
        }
        .confirmationDialog(
            language == .en ? "Submit survey?" : "Xác nhận gửi phiếu khảo sát?",
            isPresented: $showsSubmitConfirm,
            titleVisibility: .visible
        ) {
            Button(language == .en ? "Submit" : "Gửi khảo sát") {
                hapticTick += 1
                Task {
                    let result = await store.submitCurrentSurvey()
                    switch result {
                    case .success:
                        let msg = language == .en
                            ? "Survey submitted successfully"
                            : "Đã gửi phiếu khảo sát thành công"
                        onFinishedAction(msg, false)
                        dismiss()
                    case let .failure(error):
                        localToasts.show(error.localizedDescription, failure: true)
                    }
                }
            }
            Button(L10n.string("common.cancel", language: language), role: .cancel) {}
        } message: {
            Text(
                language == .en
                    ? "Your answers will be submitted to Vietnam Aerospace University."
                    : "Phiếu sẽ được gửi lên hệ thống khảo sát của Học viện Hàng không Việt Nam."
            )
        }
        .toastStack(localToasts)
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
    }

    private var loadingBody: some View {
        VStack(spacing: VAUSpacing.sm) {
            ForEach(0..<4, id: \.self) { _ in
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        VAUSkeletonBlock(width: 150, height: 14)
                        VAUSkeletonBlock(height: 18)
                        VAUSkeletonBlock(width: 220, height: 14)
                    }
                }
            }
        }
    }

    private func headerCard(_ detail: SurveyDetail) -> some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                HStack(spacing: VAUSpacing.xs) {
                    if detail.meta.mandatory {
                        StatusPill(language == .en ? "Required" : "Bắt buộc", tone: .danger, compact: true)
                    }
                    StatusPill(
                        "\(store.answeredChoiceCount)/\(store.totalChoiceCount) \(language == .en ? "answered" : "câu")",
                        tone: store.answeredChoiceCount == store.totalChoiceCount && store.totalChoiceCount > 0 ? .success : .blue,
                        compact: true
                    )
                    Spacer(minLength: 0)
                    if let deadline = detail.meta.formattedDeadline {
                        Text(deadline)
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                }

                Text(detail.meta.displayHeading)
                    .vauTextStyle(.title)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                if let courseLine = detail.meta.courseDisplayLine {
                    Text(courseLine)
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.accentBlue)
                }

                if let lecturer = detail.meta.lecturerName, !lecturer.isEmpty {
                    Label(
                        (language == .en ? "Lecturer: " : "Giảng viên: ") + lecturer,
                        systemImage: "person.fill"
                    )
                    .vauTextStyle(.subheadline)
                    .foregroundStyle(palette.secondaryInk)
                }

                if let intro = detail.plainHeader {
                    ObsidianDivider()
                        .padding(.vertical, 2)
                    Text(intro)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var quickActionBar: some View {
        HStack(spacing: VAUSpacing.xs) {
            Button {
                hapticTick += 1
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                    store.autoFillCurrentSurvey()
                }
                localToasts.show(
                    language == .en
                        ? "Auto-filled \"Hoàn toàn đồng ý\" + \"Không có\""
                        : "Đã tự động điền «Hoàn toàn đồng ý» & «Không có»"
                )
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 13, weight: .semibold))
                    Text(language == .en ? "Auto-Fill" : "Tự động điền")
                        .vauTextStyle(.subheadline)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(palette.onAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(
                    palette.accentBlue,
                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                )
            }
            .buttonStyle(.obsidianPressable)
            .disabled(store.isMutating)

            Button {
                hapticTick += 1
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                    store.clearCurrentSurveyAnswers()
                }
                localToasts.show(language == .en ? "Cleared selections" : "Đã xóa toàn bộ lựa chọn")
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "eraser")
                        .font(.system(size: 13, weight: .medium))
                    Text(language == .en ? "Clear" : "Xóa chọn")
                        .vauTextStyle(.subheadline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(palette.primaryInk)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    palette.elevatedSurface,
                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                }
            }
            .buttonStyle(.obsidianPressable)
            .disabled(store.isMutating)
        }
    }

    private func sectionCard(_ section: SurveySection) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(section.title)

            VStack(spacing: VAUSpacing.sm) {
                ForEach(section.questions) { question in
                    questionCard(question)
                        .id(question.id)
                }
            }
        }
    }

    private func questionCard(_ question: SurveyQuestion) -> some View {
        let isMissing = !question.isOpenText && store.missingQuestionIDs.contains(question.id)

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                Text(question.text)
                    .vauTextStyle(.subheadline)
                    .fontWeight(.medium)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                if isMissing {
                    Label(
                        language == .en ? "Please select an answer." : "Vui lòng chọn câu trả lời.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.danger)
                }

                if question.isOpenText {
                    let binding = Binding<String>(
                        get: { store.openTextComments[question.id] ?? "" },
                        set: { store.updateComment($0, forQuestionID: question.id) }
                    )
                    ZStack(alignment: .topLeading) {
                        if binding.wrappedValue.isEmpty {
                            Text(language == .en ? "Enter your comments..." : "Nhập góp ý của bạn...")
                                .vauTextStyle(.subheadline)
                                .foregroundStyle(palette.tertiaryInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 12)
                        }
                        TextEditor(text: binding)
                            .scrollContentBackground(.hidden)
                            .font(VAUType.subheadline)
                            .foregroundStyle(palette.primaryInk)
                            .frame(minHeight: 92)
                            .padding(6)
                            .disabled(!store.canEditActiveSurvey || store.isMutating)
                    }
                    .background(
                        palette.elevatedSurface,
                        in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                    }
                } else {
                    VStack(spacing: 6) {
                        ForEach(question.options) { option in
                            let selected = store.selectedAnswers[question.id] == option.id
                            Button {
                                guard store.canEditActiveSurvey, !store.isMutating else { return }
                                hapticTick += 1
                                withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) {
                                    store.selectOption(option.id, forQuestionID: question.id)
                                }
                            } label: {
                                HStack(alignment: .center, spacing: VAUSpacing.sm) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 18, weight: .medium))
                                        .foregroundStyle(selected ? palette.accentBlue : palette.tertiaryInk)
                                        .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))

                                    Text(option.text)
                                        .vauTextStyle(.subheadline)
                                        .foregroundStyle(selected ? palette.primaryInk : palette.secondaryInk)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)

                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(
                                    selected ? palette.accentBlue.opacity(0.14) : palette.elevatedSurface,
                                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                        .strokeBorder(
                                            selected ? palette.accentBlue.opacity(0.55) : palette.hairline,
                                            lineWidth: selected ? 1 : VAURadius.hairline
                                        )
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(!store.canEditActiveSurvey || store.isMutating)
                        }
                    }
                }
            }
        }
        .overlay {
            if isMissing {
                RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous)
                    .strokeBorder(palette.danger.opacity(0.75), lineWidth: 1.2)
            }
        }
    }

    private func bottomActionBar(scrollProxy: ScrollViewProxy) -> some View {
        let isCompleted = (store.activeDetail?.meta.status ?? summary.status) == .completed

        return HStack(spacing: VAUSpacing.sm) {
            if !isCompleted {
                Button {
                    hapticTick += 1
                    Task {
                        let result = await store.saveCurrentDraft()
                        switch result {
                        case .success:
                            localToasts.show(
                                language == .en ? "Draft saved" : "Đã lưu nháp phiếu khảo sát"
                            )
                        case let .failure(error):
                            localToasts.show(error.localizedDescription, failure: true)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        if store.isSavingDraft {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 14, weight: .medium))
                        }
                        Text(language == .en ? "Save Draft" : "Lưu nháp")
                            .vauTextStyle(.subheadline)
                            .fontWeight(.medium)
                    }
                    .foregroundStyle(palette.primaryInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay { Capsule().strokeBorder(palette.hairline, lineWidth: VAURadius.hairline) }
                }
                .buttonStyle(.obsidianPressable)
                .disabled(store.isMutating)
            }

            Button {
                if let firstMissing = store.validateCurrentSurvey() {
                    hapticTick += 1
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                        scrollProxy.scrollTo(firstMissing, anchor: .center)
                    }
                    localToasts.show(
                        language == .en
                            ? "Please answer all required questions"
                            : "Vui lòng trả lời đầy đủ tất cả câu hỏi bắt buộc",
                        failure: true
                    )
                } else {
                    showsSubmitConfirm = true
                }
            } label: {
                HStack(spacing: 6) {
                    if store.isSubmitting {
                        ProgressView().controlSize(.small).tint(palette.onAccent)
                    } else {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text(
                        isCompleted
                            ? (language == .en ? "Update" : "Cập nhật")
                            : (language == .en ? "Submit" : "Gửi khảo sát")
                    )
                    .vauTextStyle(.subheadline)
                    .fontWeight(.semibold)
                }
                .foregroundStyle(palette.onAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(palette.accentBlue, in: Capsule())
            }
            .buttonStyle(.obsidianPressable)
            .disabled(store.isMutating)
        }
        .padding(.horizontal, VAUSpacing.screenHorizontal)
        .padding(.top, VAUSpacing.xs)
        .padding(.bottom, VAUSpacing.sm)
        .background(
            LinearGradient(
                colors: [palette.canvas.opacity(0), palette.canvas.opacity(0.94), palette.canvas],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
    }
}
