import Foundation
import Observation
import os
import VAUCore

@Observable
public final class SurveyStore {
    public enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    public struct BatchProgress: Equatable {
        public let completed: Int
        public let total: Int
        public let currentTitle: String
    }

    public struct BatchResult: Equatable {
        public let submittedCount: Int
        public let failedCount: Int
    }

    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "SurveyStore"
    )

    private let repository: any StudentDataRepository

    public private(set) var loadState: LoadState = .idle
    public private(set) var pendingSurveys: [SurveySummary] = []
    public private(set) var completedSurveys: [SurveySummary] = []
    public var selectedTab: SurveyListStatus = .pending

    public private(set) var isLoadingDetail: Bool = false
    public private(set) var detailErrorMessage: String?
    public private(set) var activeDetail: SurveyDetail?

    public var selectedAnswers: [Int: Int] = [:]
    public var openTextComments: [Int: String] = [:]
    public private(set) var missingQuestionIDs: Set<Int> = []

    public private(set) var isSavingDraft: Bool = false
    public private(set) var isSubmitting: Bool = false
    public private(set) var batchProgress: BatchProgress?

    public init(repository: any StudentDataRepository) {
        self.repository = repository
    }

    public var isMutating: Bool {
        isSavingDraft || isSubmitting || batchProgress != nil
    }

    public var displayedSurveys: [SurveySummary] {
        selectedTab == .pending ? pendingSurveys : completedSurveys
    }

    public var mandatoryPendingCount: Int {
        pendingSurveys.filter(\.mandatory).count
    }

    public var canEditActiveSurvey: Bool {
        guard let detail = activeDetail else { return false }
        return detail.canSubmit || detail.meta.status == .pending || detail.meta.canUpdate
    }

    public var answeredChoiceCount: Int {
        guard let detail = activeDetail else { return 0 }
        return detail.choiceQuestions.filter { selectedAnswers[$0.id] != nil }.count
    }

    public var totalChoiceCount: Int {
        activeDetail?.choiceQuestions.count ?? 0
    }

    public func loadLists(force: Bool = false) async {
        if !force, case .loaded = loadState { return }
        if case .idle = loadState {
            loadState = .loading
        }

        do {
            async let pendingTask = repository.fetchSurveys(status: .pending)
            async let completedTask = repository.fetchSurveys(status: .completed)

            let (pending, completed) = try await (pendingTask, completedTask)
            pendingSurveys = pending
            completedSurveys = completed
            if !force, pending.isEmpty, !completed.isEmpty {
                selectedTab = .completed
            }
            loadState = .loaded
        } catch {
            Self.logger.error("Failed to load surveys: \(error.localizedDescription, privacy: .public)")
            if pendingSurveys.isEmpty && completedSurveys.isEmpty {
                loadState = .failed(error.localizedDescription)
            }
        }
    }

    public func openSurvey(_ summary: SurveySummary) async {
        isLoadingDetail = true
        detailErrorMessage = nil
        missingQuestionIDs = []
        activeDetail = nil
        selectedAnswers = [:]
        openTextComments = [:]
        defer { isLoadingDetail = false }

        do {
            let detail = try await repository.fetchSurveyDetail(id: summary.id, scopeID: summary.scopeID)
            applyLoadedDetail(detail)
        } catch {
            Self.logger.error("Failed to load survey \(summary.id): \(error.localizedDescription, privacy: .public)")
            detailErrorMessage = error.localizedDescription
        }
    }

    public func closeDetail() {
        activeDetail = nil
        detailErrorMessage = nil
        selectedAnswers = [:]
        openTextComments = [:]
        missingQuestionIDs = []
    }

    public func selectOption(_ optionID: Int, forQuestionID questionID: Int) {
        selectedAnswers[questionID] = optionID
        missingQuestionIDs.remove(questionID)
    }

    public func updateComment(_ comment: String, forQuestionID questionID: Int) {
        openTextComments[questionID] = comment
        missingQuestionIDs.remove(questionID)
    }

    /// Auto-fills every choice question with "Hoàn toàn đồng ý" and every open-text input with "Không có".
    public func autoFillCurrentSurvey(openTextComment: String = SurveyAutoFiller.defaultOpenTextComment) {
        guard let detail = activeDetail, canEditActiveSurvey else { return }
        let filled = SurveyAutoFiller.autoFill(detail: detail, openTextComment: openTextComment)
        selectedAnswers = filled.answers
        openTextComments = filled.comments
        missingQuestionIDs = []
    }

    /// Clears all selected choices and open-text inputs locally so the user can start fresh or re-test.
    public func clearCurrentSurveyAnswers() {
        guard activeDetail != nil, canEditActiveSurvey else { return }
        selectedAnswers = [:]
        openTextComments = [:]
        missingQuestionIDs = []
    }

    /// Validates all required non-open-text questions. Returns the first missing question ID, if any.
    public func validateCurrentSurvey() -> Int? {
        guard let detail = activeDetail else { return nil }
        let missing = detail.choiceQuestions
            .filter { selectedAnswers[$0.id] == nil }
            .map(\.id)
        missingQuestionIDs = Set(missing)
        return missing.first
    }

    public func saveCurrentDraft() async -> Result<Void, Error> {
        guard let detail = activeDetail, canEditActiveSurvey, !isMutating else {
            return .success(())
        }
        isSavingDraft = true
        defer { isSavingDraft = false }

        let payload = SurveyAutoFiller.buildPayload(
            for: detail,
            selectedAnswers: selectedAnswers,
            comments: openTextComments
        )
        do {
            try await repository.saveSurveyDraft(
                id: detail.meta.id,
                scopeID: detail.meta.scopeID,
                answers: payload
            )
            await loadLists(force: true)
            if let refreshed = try? await repository.fetchSurveyDetail(
                id: detail.meta.id,
                scopeID: detail.meta.scopeID
            ) {
                applyLoadedDetail(refreshed)
            }
            return .success(())
        } catch {
            Self.logger.error("Failed to save draft for survey \(detail.meta.id): \(error.localizedDescription, privacy: .public)")
            return .failure(error)
        }
    }

    public func submitCurrentSurvey() async -> Result<Void, Error> {
        guard let detail = activeDetail, canEditActiveSurvey, !isMutating else {
            return .success(())
        }
        if validateCurrentSurvey() != nil {
            return .failure(SurveyValidationError.missingRequiredAnswers)
        }

        isSubmitting = true
        defer { isSubmitting = false }

        let payload = SurveyAutoFiller.buildPayload(
            for: detail,
            selectedAnswers: selectedAnswers,
            comments: openTextComments
        )
        do {
            try await repository.submitSurvey(
                id: detail.meta.id,
                scopeID: detail.meta.scopeID,
                answers: payload
            )
            selectedTab = .completed
            await loadLists(force: true)
            if let refreshed = try? await repository.fetchSurveyDetail(
                id: detail.meta.id,
                scopeID: detail.meta.scopeID
            ) {
                applyLoadedDetail(refreshed)
            }
            return .success(())
        } catch {
            Self.logger.error("Failed to submit survey \(detail.meta.id): \(error.localizedDescription, privacy: .public)")
            return .failure(error)
        }
    }

    /// Auto-fills ("Hoàn toàn đồng ý" + "Không có") and submits all pending surveys sequentially.
    public func autoCompleteAllPending(
        openTextComment: String = SurveyAutoFiller.defaultOpenTextComment
    ) async -> BatchResult {
        let targets = pendingSurveys
        guard !targets.isEmpty, !isMutating else {
            return BatchResult(submittedCount: 0, failedCount: 0)
        }

        var succeeded = 0
        var failed = 0
        defer { batchProgress = nil }

        for (index, item) in targets.enumerated() {
            batchProgress = BatchProgress(
                completed: index,
                total: targets.count,
                currentTitle: item.displayHeading
            )
            do {
                let detail = try await repository.fetchSurveyDetail(id: item.id, scopeID: item.scopeID)
                let filled = SurveyAutoFiller.autoFill(detail: detail, openTextComment: openTextComment)
                let payload = SurveyAutoFiller.buildPayload(
                    for: detail,
                    selectedAnswers: filled.answers,
                    comments: filled.comments
                )
                try await repository.submitSurvey(
                    id: item.id,
                    scopeID: detail.meta.scopeID ?? item.scopeID,
                    answers: payload
                )
                succeeded += 1
            } catch {
                Self.logger.error("Batch auto-submit failed for survey \(item.id): \(error.localizedDescription, privacy: .public)")
                failed += 1
            }
        }

        batchProgress = BatchProgress(completed: targets.count, total: targets.count, currentTitle: "")
        await loadLists(force: true)
        if pendingSurveys.isEmpty && !completedSurveys.isEmpty {
            selectedTab = .completed
        }
        return BatchResult(submittedCount: succeeded, failedCount: failed)
    }

    private func applyLoadedDetail(_ detail: SurveyDetail) {
        activeDetail = detail
        var answers: [Int: Int] = [:]
        var comments: [Int: String] = [:]
        for section in detail.sections {
            for question in section.questions {
                if let selectedID = question.selectedAnswerID {
                    answers[question.id] = selectedID
                }
                if let comment = question.comment, !comment.isEmpty {
                    comments[question.id] = comment
                }
            }
        }
        selectedAnswers = answers
        openTextComments = comments
        missingQuestionIDs = []
    }
}

public enum SurveyValidationError: Error, LocalizedError, Equatable, Sendable {
    case missingRequiredAnswers

    public var errorDescription: String? {
        "Vui lòng trả lời đầy đủ tất cả câu hỏi bắt buộc trước khi gửi."
    }
}
