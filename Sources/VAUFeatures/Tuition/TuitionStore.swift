import Foundation
import Observation
import os
import VAUCore

@Observable
public final class TuitionStore {
    public enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    public enum UpdateState: Equatable {
        case idle
        case submitting
        case succeeded(TuitionExtensionUpdateResult)
        case failed(String)
    }

    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "TuitionStore"
    )

    private static let vietnamTimeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt

    private let repository: any StudentDataRepository
    private let nowProvider: () -> Date

    public private(set) var loadState: LoadState = .idle
    public private(set) var semesters: [SemesterInfo] = []
    public private(set) var selectedSemesterID: Int?
    public private(set) var overviewEnvelope: CacheEnvelope<TuitionOverview>?
    public private(set) var updateState: UpdateState = .idle
    public private(set) var resolvedStudentCode: String

    public init(
        repository: any StudentDataRepository,
        studentCode: String? = nil,
        nowProvider: @escaping () -> Date = Date.init
    ) {
        self.repository = repository
        self.resolvedStudentCode = studentCode?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.nowProvider = nowProvider
    }

    public var overview: TuitionOverview? {
        overviewEnvelope?.value
    }

    public var isStale: Bool {
        overviewEnvelope?.isStale ?? false
    }

    public var cachedAt: Date? {
        overviewEnvelope?.cachedAt
    }

    public var selectedSemester: SemesterInfo? {
        guard let selectedSemesterID else { return semesters.first }
        return semesters.first { $0.id == selectedSemesterID }
    }

    public var sections: [TuitionSectionItem] {
        overview?.courseSections ?? []
    }

    public var totalCount: Int {
        overview?.totalCourseSections ?? sections.count
    }

    public var paidCount: Int {
        overview?.paidCourseSectionCount ?? sections.filter(\.isPaid).count
    }

    public var unpaidCount: Int {
        max(0, totalCount - paidCount)
    }

    public var extendedCount: Int {
        overview?.extendedCourseSectionCount ?? sections.filter(\.hasTuitionExtension).count
    }

    public static func formatExtensionDateISO8601(_ date: Date) -> String {
        TuitionExtensionUpdateItem(
            courseSectionCode: "",
            tuitionExtensionDate: date
        ).formattedSchoolISO8601Date()
    }

    public func load(forceRefresh: Bool = false) async {
        if !forceRefresh, overview != nil {
            return
        }
        if overview == nil {
            loadState = .loading
        }

        do {
            if semesters.isEmpty || forceRefresh {
                let semesterEnvelope = try await repository.fetchSemesters()
                semesters = semesterEnvelope.value
            }

            let targetSemesterID = selectedSemesterID
                ?? semesters.first(where: \.isActive)?.id
                ?? semesters.first?.id
                ?? 0
            selectedSemesterID = targetSemesterID

            if resolvedStudentCode.isEmpty {
                let profileEnvelope = try await repository.fetchSummaryProfile()
                resolvedStudentCode = profileEnvelope.value.studentCode
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }

            let tuitionEnvelope = try await repository.fetchTuitionOverview(
                studentCode: resolvedStudentCode,
                semesterID: targetSemesterID
            )
            overviewEnvelope = tuitionEnvelope
            loadState = .loaded
        } catch {
            Self.logger.error(
                "Failed to load tuition overview: \(error.localizedDescription, privacy: .public)"
            )
            if overview == nil {
                loadState = .failed(error.localizedDescription)
            }
        }
    }

    public func selectSemester(_ semesterID: Int) async {
        selectedSemesterID = semesterID
        await load(forceRefresh: true)
    }

    @discardableResult
    public func submitExtension(
        for section: TuitionSectionItem,
        extensionDate: Date,
        reason: String?,
        language: AppLanguage = .vi
    ) async -> Bool {
        let now = nowProvider()
        guard section.canEditExtension(asOf: now) else {
            let message = language == .en
                ? "This course section is no longer eligible for a tuition extension."
                : "Học phần này không còn đủ điều kiện gia hạn học phí."
            updateState = .failed(message)
            return false
        }

        let effectiveDate = Self.clampToDeadline(extensionDate, deadline: section.tuitionExtensionDeadline)
        if let deadline = section.tuitionExtensionDeadline, effectiveDate > deadline {
            let message = language == .en
                ? "Selected date exceeds the allowed extension cutoff."
                : "Ngày gia hạn vượt quá hạn đăng ký cho phép."
            updateState = .failed(message)
            return false
        }

        let trimmedReason = reason?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedReason = (trimmedReason?.isEmpty == false) ? trimmedReason : nil
        let updateItem = TuitionExtensionUpdateItem(
            courseSectionCode: section.courseSectionCode,
            tuitionExtensionDate: effectiveDate,
            reasonText: normalizedReason
        )

        let code = resolvedStudentCode.isEmpty ? (overview?.studentCode ?? "") : resolvedStudentCode
        updateState = .submitting

        do {
            let result = try await repository.updateTuitionExtensions(
                studentCode: code,
                items: [updateItem]
            )
            guard result.isSuccess else {
                let failureMessage = result.errors.first
                    ?? (result.message.isEmpty ? L10n.string("tuition.update_failed", language: language) : result.message)
                updateState = .failed(failureMessage)
                return false
            }

            applyOptimisticExtension(
                courseSectionCode: section.courseSectionCode,
                extensionDate: effectiveDate,
                reasonText: normalizedReason
            )

            if let semesterID = selectedSemesterID ?? overview?.externalTermID {
                if let refreshed = try? await repository.fetchTuitionOverview(
                    studentCode: code,
                    semesterID: semesterID
                ) {
                    overviewEnvelope = refreshed
                }
            }

            updateState = .succeeded(result)
            return true
        } catch {
            Self.logger.error(
                "Failed to update tuition extension for \(section.courseSectionCode, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
            updateState = .failed(error.localizedDescription)
            return false
        }
    }

    public func resetUpdateState() {
        updateState = .idle
    }

    private func applyOptimisticExtension(
        courseSectionCode: String,
        extensionDate: Date,
        reasonText: String?
    ) {
        guard let envelope = overviewEnvelope else { return }
        let current = envelope.value
        let updatedSections = current.courseSections.map { item -> TuitionSectionItem in
            guard item.courseSectionCode == courseSectionCode, !item.isPaid else {
                return item
            }
            return TuitionSectionItem(
                id: item.id,
                courseSectionCode: item.courseSectionCode,
                subjectCode: item.subjectCode,
                subjectName: item.subjectName,
                isPaid: item.isPaid,
                hasTuitionExtension: true,
                tuitionExtensionDate: extensionDate,
                tuitionExtensionDeadline: item.tuitionExtensionDeadline,
                tuitionPaymentDeadline: item.tuitionPaymentDeadline,
                reasonText: reasonText ?? item.reasonText
            )
        }
        let extended = updatedSections.filter(\.hasTuitionExtension).count
        let paid = updatedSections.filter(\.isPaid).count
        let updatedOverview = TuitionOverview(
            studentCode: current.studentCode,
            externalTermID: current.externalTermID,
            semesterID: current.semesterID,
            semesterName: current.semesterName,
            hasTuitionExtension: extended > 0,
            totalCourseSections: updatedSections.count,
            extendedCourseSectionCount: extended,
            hasPaidAllTuition: paid == updatedSections.count,
            paidCourseSectionCount: paid,
            courseSections: updatedSections
        )
        overviewEnvelope = CacheEnvelope(
            value: updatedOverview,
            cachedAt: envelope.cachedAt,
            isStale: envelope.isStale,
            sourceNote: envelope.sourceNote
        )
    }

    private static func clampToDeadline(_ selected: Date, deadline: Date?) -> Date {
        guard let deadline else { return selected }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = vietnamTimeZone
        if calendar.isDate(selected, inSameDayAs: deadline), selected > deadline {
            return deadline
        }
        return selected
    }
}
