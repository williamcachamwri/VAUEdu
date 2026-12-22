import Foundation
import VAUCore

/// Sentinel repository held by `AppSessionStore` whenever no authenticated student
/// session is active. Every call fails explicitly with `AuthError.sessionExpired`
/// so unauthenticated states can never surface synthetic or demo student data.
public struct UnauthenticatedStudentRepository: StudentDataRepository, Sendable {
    public init() {}

    private func unauthenticatedError() -> AuthError {
        .sessionExpired("No active student session")
    }

    public func fetchSummaryProfile() async throws -> CacheEnvelope<StudentSummaryProfile> {
        throw unauthenticatedError()
    }

    public func fetchFullProfile() async throws -> CacheEnvelope<StudentFullProfile> {
        throw unauthenticatedError()
    }

    public func fetchAvatarData() async throws -> Data? {
        throw unauthenticatedError()
    }

    public func fetchProfileConfirmationStatus() async throws -> ProfileConfirmationStatus {
        throw unauthenticatedError()
    }

    public func fetchSemesters() async throws -> CacheEnvelope<[SemesterInfo]> {
        throw unauthenticatedError()
    }

    public func fetchWeeklySchedule(
        date: Date,
        isMonthly: Bool,
        language: AppLanguage
    ) async throws -> CacheEnvelope<[ScheduleEntry]> {
        throw unauthenticatedError()
    }

    public func fetchSemesterSchedule(semesterID: Int) async throws -> CacheEnvelope<[ScheduleEntry]> {
        throw unauthenticatedError()
    }

    public func fetchExamSchedule() async throws -> CacheEnvelope<[ScheduleEntry]> {
        throw unauthenticatedError()
    }

    public func fetchAcademicTranscript() async throws -> CacheEnvelope<AcademicTranscript> {
        throw unauthenticatedError()
    }

    public func fetchAttendanceHistory() async throws -> CacheEnvelope<AttendanceHistory> {
        throw unauthenticatedError()
    }

    public func fetchAttendanceAuditLog(recordID: String) async throws -> [AttendanceAuditEntry] {
        throw unauthenticatedError()
    }

    public func submitAttendanceComplaint(
        recordID: String,
        content: String
    ) async throws -> AttendanceComplaint {
        throw unauthenticatedError()
    }

    public func fetchTuitionOverview(
        studentCode: String,
        semesterID: Int
    ) async throws -> CacheEnvelope<TuitionOverview> {
        throw unauthenticatedError()
    }

    public func updateTuitionExtensions(
        studentCode: String,
        items: [TuitionExtensionUpdateItem]
    ) async throws -> TuitionExtensionUpdateResult {
        throw unauthenticatedError()
    }

    public func fetchNewsCategories() async throws -> [NewsCategory] {
        throw unauthenticatedError()
    }

    public func fetchNewsPage(
        pageNumber: Int,
        pageSize: Int,
        categoryID: String?,
        search: String?
    ) async throws -> CacheEnvelope<NewsPage> {
        throw unauthenticatedError()
    }

    public func fetchNewsDetail(articleID: String) async throws -> CacheEnvelope<NewsArticleDetail> {
        throw unauthenticatedError()
    }

    public func fetchLibraryBooks(
        page: Int,
        pageSize: Int,
        search: String?
    ) async throws -> CacheEnvelope<LibraryPage> {
        throw unauthenticatedError()
    }

    public func fetchLibraryTOC(
        bookID: String
    ) async throws -> (source: LibraryTOCSource, items: [LibraryTOCItem]) {
        throw unauthenticatedError()
    }

    public func startLibraryReadSession(bookID: String) async throws -> LibraryReadSession {
        throw unauthenticatedError()
    }

    public func fetchLibraryPDFData(bookID: String, session: LibraryReadSession) async throws -> Data {
        throw unauthenticatedError()
    }

    public func endLibraryReadSession(
        bookID: String,
        sessionID: String,
        durationSeconds: Int
    ) async throws -> Bool {
        throw unauthenticatedError()
    }

    public func verifyAdmissionEligibility(encryptedStudentCode: String) async throws -> Bool {
        throw unauthenticatedError()
    }
}
