import Foundation
import Observation
import os
import VAUCore
import VAUNetworking

@Observable
public final class TuitionStore {
    enum Stage: String {
        case semesters, profile, overview
    }

    // Log only controlled labels and status codes, never a student identifier, URL or server body.
    static func diagnostic(_ error: Error) -> String {
        switch error {
        case BillingError.invalidAccount: "mismatch"
        case HTTPError.httpStatus(let code, _, _): "HTTP \(code)"
        case HTTPError.redirectBlocked(let code, _): "redirect \(code)"
        case HTTPError.transportError, is URLError, AuthError.networkError: "transport"
        case BFFDecodeError.serverRejected(let code, _): "server \(code.map(String.init) ?? "rejected")"
        case BFFDecodeError.emptyPayload: "empty-payload"
        case BFFDecodeError.missingDataField: "missing-data"
        case is BFFDecodeError, is DecodingError: "decode"
        case is AuthError: "sign-in"
        case TuitionEndpointError.emptyStudentCode: "missing-student-code"
        case is CancellationError: "cancelled"
        default: "other"
        }
    }

    private(set) var failureStage = Stage.semesters

    func failureTitle(language: AppLanguage) -> String {
        let vi = language == .vi
        switch failureStage {
        case .semesters: return vi ? "Chưa tải được danh sách học kỳ" : "Couldn't load semesters"
        case .profile: return vi ? "Chưa xác định được hồ sơ sinh viên" : "Couldn't identify your student profile"
        case .overview: return vi ? "Chưa tải được học phí" : "Couldn't load tuition"
        }
    }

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

    @ObservationIgnored private var loadGeneration = 0
    @ObservationIgnored private var inFlight: (generation: Int, semester: Int?)?
    @ObservationIgnored private var verifiedProfile = false
    private(set) var accessDenied = false
    // A payment plan describes due dates only. It never authorizes editing
    // or counts as an approved extension.
    private(set) var paymentPlan: TuitionBilling.Plan?
    public private(set) var refreshFailed = false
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
        if !forceRefresh, overview != nil || accessDenied { return }
        if let inFlight, inFlight.semester == selectedSemesterID { return }
        loadGeneration += 1
        let generation = loadGeneration
        inFlight = (generation, selectedSemesterID)
        defer {
            if inFlight?.generation == generation { inFlight = nil }
        }
        paymentPlan = nil
        var stage = Stage.semesters
        let requested = selectedSemesterID
        if overview == nil { loadState = .loading }
        refreshFailed = false

        do {
            let retryOverview = accessDenied && failureStage == .overview
            if semesters.isEmpty || (forceRefresh && !retryOverview) {
                let semesterEnvelope = try await repository.fetchSemesters()
                guard generation == loadGeneration else { return }
                guard !semesterEnvelope.value.isEmpty else {
                    throw BFFDecodeError.missingDataField
                }
                semesters = semesterEnvelope.value
            }

            let selected = requested.flatMap { id in semesters.first { $0.id == id } }
            guard let targetSemesterID = (selected ?? semesters.first(where: \.isActive) ?? semesters.first)?.id else {
                throw BFFDecodeError.missingDataField
            }
            inFlight = (generation, targetSemesterID)
            if selectedSemesterID != targetSemesterID {
                overviewEnvelope = nil
                selectedSemesterID = targetSemesterID
                loadState = .loading
            }
            stage = .profile
            // The OIDC username may be an account ID. Only a current profile can
            // replace that hint. An offline profile must match the signed-in account.
            if !verifiedProfile {
                let profile = try await repository.fetchSummaryProfile()
                guard generation == loadGeneration else { return }
                let code = profile.value.studentCode.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !code.isEmpty, code != "--", !profile.isStale || code == resolvedStudentCode else {
                    throw TuitionEndpointError.emptyStudentCode
                }
                if !resolvedStudentCode.isEmpty, code != resolvedStudentCode {
                    Self.logger.notice("Tuition using current profile student code instead of account identifier")
                }
                resolvedStudentCode = code
                verifiedProfile = !profile.isStale
            }
            stage = .overview
            let tuitionEnvelope = try await repository.fetchTuitionOverview(
                studentCode: resolvedStudentCode,
                semesterID: targetSemesterID
            )
            guard generation == loadGeneration else { return }
            accessDenied = false
            overviewEnvelope = tuitionEnvelope
            loadState = .loaded
        } catch {
            guard generation == loadGeneration else { return }
            Self.logger.error("Tuition stage=\(stage.rawValue, privacy: .public) error=\(Self.diagnostic(error), privacy: .public)")
            if TuitionEndpoints.isAccessDenial(error) {
                rejectAccess(error, stage: stage)
                if stage == .overview, verifiedProfile, let billing = repository.tuitionBilling,
                   let semester = selectedSemesterID, !Task.isCancelled {
                    let code = resolvedStudentCode
                    let data = try? await billing.schedule(for: code)
                    guard generation == loadGeneration, !Task.isCancelled,
                          data?.student.studentCode == code, let plan = data?.plan,
                          plan.eduSemesterId == semester, selectedSemesterID == semester else { return }
                    paymentPlan = plan
                }
                return
            }
            if overview == nil {
                failureStage = stage
                loadState = .failed(Self.diagnostic(error))
            } else {
                refreshFailed = true
            }
        }
    }

    private func rejectAccess(_ error: Error, stage: Stage) {
        overviewEnvelope = nil
        refreshFailed = false
        accessDenied = true
        failureStage = stage
        loadState = .failed(Self.diagnostic(error))
    }

    func returnedFromPortal() async {
        // Safari has a separate sign-in. Dismissing it is not an authentication event.
        guard !accessDenied else { return }
        await load(forceRefresh: true)
    }

    public func selectSemester(_ semesterID: Int) async {
        guard semesterID != selectedSemesterID || overview == nil else { return }
        selectedSemesterID = semesterID
        paymentPlan = nil
        overviewEnvelope = nil
        await load(forceRefresh: accessDenied)
    }

    @discardableResult
    public func submitExtension(
        for section: TuitionSectionItem,
        extensionDate: Date,
        reason: String?,
        language: AppLanguage = .vi
    ) async -> Bool {
        guard updateState != .submitting, !accessDenied else { return false }
        let submittedTerm = selectedSemesterID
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

            guard selectedSemesterID == submittedTerm else {
                updateState = .succeeded(result)
                return true
            }
            loadGeneration += 1
            let generation = loadGeneration
            applyOptimisticExtension(
                courseSectionCode: section.courseSectionCode,
                extensionDate: effectiveDate,
                reasonText: normalizedReason
            )

            if let semesterID = selectedSemesterID ?? overview?.externalTermID {
                do {
                    let refreshed = try await repository.fetchTuitionOverview(
                        studentCode: code,
                        semesterID: semesterID
                    )
                    if generation == loadGeneration, !refreshed.isStale {
                        overviewEnvelope = refreshed
                        refreshFailed = false
                    } else if generation == loadGeneration {
                        refreshFailed = true
                    }
                } catch {
                    Self.logger.error("Tuition stage=reconciliation error=\(Self.diagnostic(error), privacy: .public)")
                    if generation == loadGeneration {
                        if TuitionEndpoints.isAccessDenial(error) {
                            rejectAccess(error, stage: .overview)
                        } else {
                            refreshFailed = true
                        }
                    }
                }
            }

            updateState = .succeeded(result)
            return true
        } catch {
            Self.logger.error("Tuition stage=update error=\(Self.diagnostic(error), privacy: .public)")
            if TuitionEndpoints.isAccessDenial(error) {
                if selectedSemesterID == submittedTerm {
                    loadGeneration += 1
                    inFlight = nil
                    rejectAccess(error, stage: .overview)
                }
                updateState = .failed(language == .vi
                    ? "VAU chưa xác nhận yêu cầu gia hạn. Hãy tải lại trước khi gửi lại."
                    : "VAU did not confirm the extension. Reload before submitting again.")
            } else {
                updateState = .failed(error.localizedDescription)
            }
            return false
        }
    }

    public func resetUpdateState() {
        guard updateState != .submitting else { return }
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
