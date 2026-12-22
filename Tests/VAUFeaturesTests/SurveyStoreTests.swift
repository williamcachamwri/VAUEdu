import Foundation
import Testing
import VAUCore
@testable import VAUFeatures

private actor MockSurveyRepository: StudentDataRepository {
    private let base = StubStudentRepository()
    private var pending: [SurveySummary]
    private var completed: [SurveySummary]
    private var details: [Int: SurveyDetail]
    private(set) var submittedPayloads: [Int: [SurveyAnswerInput]] = [:]
    private(set) var savedDraftPayloads: [Int: [SurveyAnswerInput]] = [:]

    init() {
        let s1 = SurveySummary(
            id: 27562,
            title: "2015_PHIẾU LẤY Ý KIẾN VỀ GIẢNG DẠY MÔN HỌC",
            courseCode: "010110000103",
            courseName: "Triết học Mác - Lênin",
            mandatory: true,
            lecturerName: "Nguyễn Xuân Thể",
            status: .pending,
            endAt: "2026-12-31T00:00:00",
            canUpdate: true,
            isDraft: false,
            scopeID: 27562
        )
        let s2 = SurveySummary(
            id: -88,
            title: "KHẢO SÁT DỊCH VỤ SINH VIÊN",
            mandatory: false,
            status: .pending,
            endAt: "2026-12-31T00:00:00",
            canUpdate: false,
            isDraft: false,
            scopeID: nil
        )
        self.pending = [s1, s2]
        self.completed = []
        let makeDetail: (SurveySummary) -> SurveyDetail = { meta in
            SurveyDetail(
                meta: meta,
                header: "Khảo sát môn học",
                footer: "Phòng Khảo thí",
                canSubmit: true,
                sections: [
                    SurveySection(
                        id: 25,
                        title: "1. NỘI DUNG",
                        sortOrder: 1,
                        questions: [
                            SurveyQuestion(
                                id: 98,
                                text: "1. Bám sát mục tiêu môn học",
                                sortOrder: 1,
                                isOpenText: false,
                                options: [
                                    SurveyOption(id: 351, text: "A. Hoàn toàn không đồng ý", sortOrder: 1),
                                    SurveyOption(id: 352, text: "B. Không đồng ý", sortOrder: 2),
                                    SurveyOption(id: 353, text: "C. Đồng ý", sortOrder: 3),
                                    SurveyOption(id: 354, text: "D. Hoàn toàn đồng ý", sortOrder: 4),
                                ]
                            ),
                        ]
                    ),
                    SurveySection(
                        id: 30,
                        title: "* Các ý kiến khác",
                        sortOrder: 2,
                        questions: [
                            SurveyQuestion(
                                id: 99,
                                text: "Ý kiến khác",
                                sortOrder: 1,
                                isOpenText: true
                            ),
                        ]
                    ),
                ]
            )
        }
        self.details = [27562: makeDetail(s1), -88: makeDetail(s2)]
    }

    func fetchSurveys(status: SurveyListStatus) async throws -> [SurveySummary] {
        status == .pending ? pending : completed
    }

    func fetchSurveyDetail(id: Int, scopeID: Int?) async throws -> SurveyDetail {
        guard let detail = details[id] else { throw AuthError.sessionExpired("Not found") }
        return detail
    }

    func saveSurveyDraft(id: Int, scopeID: Int?, answers: [SurveyAnswerInput]) async throws {
        savedDraftPayloads[id] = answers
    }

    func submitSurvey(id: Int, scopeID: Int?, answers: [SurveyAnswerInput]) async throws {
        submittedPayloads[id] = answers
        if let idx = pending.firstIndex(where: { $0.id == id }) {
            let item = pending.remove(at: idx)
            let done = SurveySummary(
                id: item.id,
                title: item.title,
                courseCode: item.courseCode,
                courseName: item.courseName,
                mandatory: item.mandatory,
                lecturerName: item.lecturerName,
                status: .completed,
                endAt: item.endAt,
                canUpdate: item.canUpdate,
                isDraft: false,
                scopeID: item.scopeID
            )
            completed.append(done)
        }
    }

    func fetchSummaryProfile() async throws -> CacheEnvelope<StudentSummaryProfile> { try await base.fetchSummaryProfile() }
    func fetchFullProfile() async throws -> CacheEnvelope<StudentFullProfile> { try await base.fetchFullProfile() }
    func fetchAvatarData() async throws -> Data? { try await base.fetchAvatarData() }
    func fetchProfileConfirmationStatus() async throws -> ProfileConfirmationStatus { try await base.fetchProfileConfirmationStatus() }
    func fetchSemesters() async throws -> CacheEnvelope<[SemesterInfo]> { try await base.fetchSemesters() }
    func fetchWeeklySchedule(date: Date, isMonthly: Bool, language: AppLanguage) async throws -> CacheEnvelope<[ScheduleEntry]> { try await base.fetchWeeklySchedule(date: date, isMonthly: isMonthly, language: language) }
    func fetchSemesterSchedule(semesterID: Int) async throws -> CacheEnvelope<[ScheduleEntry]> { try await base.fetchSemesterSchedule(semesterID: semesterID) }
    func fetchExamSchedule() async throws -> CacheEnvelope<[ScheduleEntry]> { try await base.fetchExamSchedule() }
    func fetchAcademicTranscript() async throws -> CacheEnvelope<AcademicTranscript> { try await base.fetchAcademicTranscript() }
    func fetchAttendanceHistory() async throws -> CacheEnvelope<AttendanceHistory> { try await base.fetchAttendanceHistory() }
    func fetchAttendanceAuditLog(recordID: String) async throws -> [AttendanceAuditEntry] { try await base.fetchAttendanceAuditLog(recordID: recordID) }
    func submitAttendanceComplaint(recordID: String, content: String) async throws -> AttendanceComplaint { try await base.submitAttendanceComplaint(recordID: recordID, content: content) }
    func fetchTuitionOverview(studentCode: String, semesterID: Int) async throws -> CacheEnvelope<TuitionOverview> { try await base.fetchTuitionOverview(studentCode: studentCode, semesterID: semesterID) }
    func updateTuitionExtensions(studentCode: String, items: [TuitionExtensionUpdateItem]) async throws -> TuitionExtensionUpdateResult { try await base.updateTuitionExtensions(studentCode: studentCode, items: items) }
    func fetchNewsCategories() async throws -> [NewsCategory] { try await base.fetchNewsCategories() }
    func fetchNewsPage(pageNumber: Int, pageSize: Int, categoryID: String?, search: String?) async throws -> CacheEnvelope<NewsPage> { try await base.fetchNewsPage(pageNumber: pageNumber, pageSize: pageSize, categoryID: categoryID, search: search) }
    func fetchNewsDetail(articleID: String) async throws -> CacheEnvelope<NewsArticleDetail> { try await base.fetchNewsDetail(articleID: articleID) }
    func fetchLibraryBooks(page: Int, pageSize: Int, search: String?) async throws -> CacheEnvelope<LibraryPage> { try await base.fetchLibraryBooks(page: page, pageSize: pageSize, search: search) }
    func fetchLibraryTOC(bookID: String) async throws -> (source: LibraryTOCSource, items: [LibraryTOCItem]) { try await base.fetchLibraryTOC(bookID: bookID) }
    func startLibraryReadSession(bookID: String) async throws -> LibraryReadSession { try await base.startLibraryReadSession(bookID: bookID) }
    func fetchLibraryPDFData(bookID: String, session: LibraryReadSession) async throws -> Data { try await base.fetchLibraryPDFData(bookID: bookID, session: session) }
    func endLibraryReadSession(bookID: String, sessionID: String, durationSeconds: Int) async throws -> Bool { try await base.endLibraryReadSession(bookID: bookID, sessionID: sessionID, durationSeconds: durationSeconds) }
    func verifyAdmissionEligibility(encryptedStudentCode: String) async throws -> Bool { try await base.verifyAdmissionEligibility(encryptedStudentCode: encryptedStudentCode) }
}

@MainActor
@Suite("SurveyStore")
struct SurveyStoreTests {
    @Test func autoFillsStronglyAgreeAndKhongCoValidatesAndSubmits() async throws {
        let repo = MockSurveyRepository()
        let store = SurveyStore(repository: repo)

        await store.loadLists()
        #expect(store.pendingSurveys.count == 2)
        #expect(store.completedSurveys.isEmpty)

        let target = try #require(store.pendingSurveys.first)
        await store.openSurvey(target)
        #expect(store.validateCurrentSurvey() == 98)

        store.autoFillCurrentSurvey()
        #expect(store.selectedAnswers[98] == 354)
        #expect(store.openTextComments[99] == "Không có")
        #expect(store.validateCurrentSurvey() == nil)

        store.clearCurrentSurveyAnswers()
        #expect(store.selectedAnswers.isEmpty)
        #expect(store.openTextComments.isEmpty)

        let result = await store.autoCompleteAllPending()
        #expect(result == SurveyStore.BatchResult(submittedCount: 2, failedCount: 0))
        #expect(store.pendingSurveys.isEmpty)
        #expect(store.completedSurveys.count == 2)

        for id in [27562, -88] {
            let submitted = try #require(await repo.submittedPayloads[id])
            #expect(submitted == [
                SurveyAnswerInput(questionId: 98, answerId: 354, comment: nil),
                SurveyAnswerInput(questionId: 99, answerId: nil, comment: "Không có"),
            ])
        }
    }
}
