import Foundation
import VAUCore
import VAUNetworking

actor StubStudentRepository: StudentDataRepository {
    nonisolated let tuitionBilling: (any TuitionBillingService)?
    private let referenceDate: Date
    private let calendar: Calendar
    private var attendanceState: AttendanceHistory
    private var tuitionState: TuitionOverview
    private var activeReadSessions: [String: LibraryReadSession] = [:]
    private let newsDetails: [NewsArticleDetail]
    private let profileConfirmed: Bool

    init(
        referenceDate: Date = Date(),
        calendar: Calendar = .current,
        profileConfirmed: Bool = true,
        tuitionBilling: (any TuitionBillingService)? = nil
    ) {
        self.tuitionBilling = tuitionBilling
        self.referenceDate = referenceDate
        self.calendar = calendar
        self.attendanceState = TestStudentFixtures.attendanceHistory(around: referenceDate, calendar: calendar)
        self.tuitionState = TestStudentFixtures.tuitionOverview(around: referenceDate)
        self.newsDetails = TestStudentFixtures.newsArticles(around: referenceDate)
        self.profileConfirmed = profileConfirmed
    }

    func fetchSummaryProfile() async throws -> CacheEnvelope<StudentSummaryProfile> {
        .fresh(TestStudentFixtures.summaryProfile, at: referenceDate)
    }

    func fetchFullProfile() async throws -> CacheEnvelope<StudentFullProfile> {
        .fresh(TestStudentFixtures.fullProfile, at: referenceDate)
    }

    func fetchAvatarData() async throws -> Data? {
        nil
    }

    func fetchProfileConfirmationStatus() async throws -> ProfileConfirmationStatus {
        ProfileConfirmationStatus(
            isConfirmed: profileConfirmed,
            confirmationURL: AppEnvironment.production.personalProfileWebURL
        )
    }

    private var semesterList = TestStudentFixtures.semesters
    func setSemesters(_ semesters: [SemesterInfo]) { semesterList = semesters }

    func fetchSemesters() async throws -> CacheEnvelope<[SemesterInfo]> {
        .fresh(semesterList, at: referenceDate)
    }

    func fetchWeeklySchedule(
        date: Date,
        isMonthly: Bool,
        language: AppLanguage
    ) async throws -> CacheEnvelope<[ScheduleEntry]> {
        let lessons = TestStudentFixtures.scheduleEntries(around: referenceDate, calendar: calendar)
            .filter { !$0.kind.isExam }
        return .fresh(lessons, at: referenceDate)
    }

    func fetchSemesterSchedule(semesterID: Int) async throws -> CacheEnvelope<[ScheduleEntry]> {
        let lessons = TestStudentFixtures.scheduleEntries(around: referenceDate, calendar: calendar)
            .filter { !$0.kind.isExam }
        return .fresh(lessons, at: referenceDate)
    }

    func fetchExamSchedule() async throws -> CacheEnvelope<[ScheduleEntry]> {
        .fresh(TestStudentFixtures.examEntries(around: referenceDate, calendar: calendar), at: referenceDate)
    }

    func fetchAcademicTranscript() async throws -> CacheEnvelope<AcademicTranscript> {
        .fresh(TestStudentFixtures.transcript, at: referenceDate)
    }

    func fetchAttendanceHistory() async throws -> CacheEnvelope<AttendanceHistory> {
        .fresh(attendanceState, at: referenceDate)
    }

    func fetchAttendanceAuditLog(recordID: String) async throws -> [AttendanceAuditEntry] {
        attendanceState.records.first { $0.id == recordID }?.auditLog ?? []
    }

    func submitAttendanceComplaint(
        recordID: String,
        content: String
    ) async throws -> AttendanceComplaint {
        let trimmedID = recordID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            throw AttendanceEndpointError.emptyRecordID
        }
        guard let validated = AttendanceComplaint.validatedContent(content) else {
            throw AttendanceEndpointError.invalidComplaintContent
        }

        let complaint = AttendanceComplaint(
            id: "stub-cmp-\(UUID().uuidString.prefix(8))",
            recordID: trimmedID,
            content: validated,
            status: .pending,
            submittedAt: Date()
        )

        let updatedRecords = attendanceState.records.map { record -> AttendanceSessionRecord in
            guard record.id == trimmedID else { return record }
            return AttendanceSessionRecord(
                id: record.id,
                courseSectionCode: record.courseSectionCode,
                subjectName: record.subjectName,
                sessionDate: record.sessionDate,
                startPeriod: record.startPeriod,
                endPeriod: record.endPeriod,
                roomCode: record.roomCode,
                lecturerName: record.lecturerName,
                status: record.status,
                note: record.note,
                auditLog: record.auditLog,
                complaint: complaint
            )
        }
        attendanceState = AttendanceHistory(stats: attendanceState.stats, records: updatedRecords)
        return complaint
    }

    typealias TuitionLoader = @Sendable (Int) async throws -> CacheEnvelope<TuitionOverview>
    private var tuitionLoader: TuitionLoader?

    func setTuitionLoader(_ loader: TuitionLoader?) {
        tuitionLoader = loader
    }

    func fetchTuitionOverview(
        studentCode: String,
        semesterID: Int
    ) async throws -> CacheEnvelope<TuitionOverview> {
        if let tuitionLoader { return try await tuitionLoader(semesterID) }
        return .fresh(tuitionState, at: referenceDate)
    }

    func updateTuitionExtensions(
        studentCode: String,
        items: [TuitionExtensionUpdateItem]
    ) async throws -> TuitionExtensionUpdateResult {
        guard !items.isEmpty else {
            throw TuitionEndpointError.emptyItems
        }

        let updatesByCode = Dictionary(
            items.map { ($0.courseSectionCode.trimmingCharacters(in: .whitespacesAndNewlines), $0) },
            uniquingKeysWith: { _, latest in latest }
        )

        var updatedCount = 0
        let updatedSections = tuitionState.courseSections.map { section -> TuitionSectionItem in
            guard let update = updatesByCode[section.courseSectionCode], !section.isPaid else {
                return section
            }
            updatedCount += 1
            return TuitionSectionItem(
                id: section.id,
                courseSectionCode: section.courseSectionCode,
                subjectCode: section.subjectCode,
                subjectName: section.subjectName,
                isPaid: section.isPaid,
                hasTuitionExtension: true,
                tuitionExtensionDate: update.tuitionExtensionDate,
                tuitionExtensionDeadline: section.tuitionExtensionDeadline,
                tuitionPaymentDeadline: section.tuitionPaymentDeadline,
                reasonText: update.reasonText ?? section.reasonText
            )
        }

        let extendedCount = updatedSections.filter(\.hasTuitionExtension).count
        let paidCount = updatedSections.filter(\.isPaid).count
        tuitionState = TuitionOverview(
            studentCode: tuitionState.studentCode,
            externalTermID: tuitionState.externalTermID,
            semesterID: tuitionState.semesterID,
            semesterName: tuitionState.semesterName,
            hasTuitionExtension: extendedCount > 0,
            totalCourseSections: updatedSections.count,
            extendedCourseSectionCount: extendedCount,
            hasPaidAllTuition: paidCount == updatedSections.count,
            paidCourseSectionCount: paidCount,
            courseSections: updatedSections
        )

        return TuitionExtensionUpdateResult(
            totalItems: items.count,
            updatedCount: updatedCount,
            message: updatedCount > 0
                ? "Cập nhật gia hạn học phí thành công"
                : "Không tìm thấy học phần hợp lệ để gia hạn",
            errors: []
        )
    }

    func fetchNewsCategories() async throws -> [NewsCategory] {
        TestStudentFixtures.newsCategories
    }

    func fetchNewsPage(
        pageNumber: Int,
        pageSize: Int,
        categoryID: String?,
        search: String?
    ) async throws -> CacheEnvelope<NewsPage> {
        let summaries = TestStudentFixtures.newsSummaries(around: referenceDate)
        let filtered = summaries.filter { article in
            if let categoryID, !categoryID.isEmpty, article.categoryID != categoryID {
                return false
            }
            if let query = search?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
                let needle = RoomCodeNormalizer.foldVietnameseDiacritics(query).lowercased()
                let haystack = RoomCodeNormalizer.foldVietnameseDiacritics(
                    "\(article.title) \(article.excerpt ?? "")"
                ).lowercased()
                return haystack.contains(needle)
            }
            return true
        }

        let safePage = max(1, pageNumber)
        let safeSize = max(1, pageSize)
        let start = (safePage - 1) * safeSize
        let slice = start < filtered.count
            ? Array(filtered[start..<min(start + safeSize, filtered.count)])
            : []
        let totalPages = filtered.isEmpty ? 0 : Int(ceil(Double(filtered.count) / Double(safeSize)))

        let page = NewsPage(
            items: slice,
            pageNumber: safePage,
            pageSize: safeSize,
            totalItems: filtered.count,
            totalPages: totalPages
        )
        return .fresh(page, at: referenceDate)
    }

    func fetchNewsDetail(articleID: String) async throws -> CacheEnvelope<NewsArticleDetail> {
        guard let detail = newsDetails.first(where: { $0.id == articleID }) else {
            throw HTTPError.httpStatus(code: 404, message: "Article not found", body: Data())
        }
        return .fresh(detail, at: referenceDate)
    }

    func fetchLibraryBooks(
        page: Int,
        pageSize: Int,
        search: String?
    ) async throws -> CacheEnvelope<LibraryPage> {
        let filtered = TestStudentFixtures.libraryBooks.filter { book in
            guard let query = search?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty else {
                return true
            }
            let needle = RoomCodeNormalizer.foldVietnameseDiacritics(query).lowercased()
            let haystack = RoomCodeNormalizer.foldVietnameseDiacritics(
                "\(book.title) \(book.author ?? "") \(book.isbn ?? "")"
            ).lowercased()
            return haystack.contains(needle)
        }

        let safePage = max(1, page)
        let safeSize = max(1, pageSize)
        let start = (safePage - 1) * safeSize
        let slice = start < filtered.count
            ? Array(filtered[start..<min(start + safeSize, filtered.count)])
            : []
        let totalPages = filtered.isEmpty ? 0 : Int(ceil(Double(filtered.count) / Double(safeSize)))

        let result = LibraryPage(
            items: slice,
            page: safePage,
            pageSize: safeSize,
            totalCount: filtered.count,
            totalPages: totalPages
        )
        return .fresh(result, at: referenceDate)
    }

    func fetchLibraryTOC(
        bookID: String
    ) async throws -> (source: LibraryTOCSource, items: [LibraryTOCItem]) {
        (.manual, TestStudentFixtures.libraryTOC(for: bookID))
    }

    func startLibraryReadSession(bookID: String) async throws -> LibraryReadSession {
        let session = LibraryReadSession(
            bookID: bookID,
            sessionID: "stub-read-\(UUID().uuidString.prefix(8))",
            viewMode: "native",
            filePath: LibraryReadSession.expectedFilePath(forBookID: bookID),
            startedAt: Date()
        )
        activeReadSessions[session.sessionID] = session
        return session
    }

    func fetchLibraryPDFData(
        bookID: String,
        session: LibraryReadSession
    ) async throws -> Data {
        guard session.isValidNativeSession else {
            throw LibraryEndpointError.invalidReadSession
        }
        let title = TestStudentFixtures.libraryBooks.first(where: { $0.id == bookID })?.title ?? "VAU Digital Library"
        return Self.makeMinimalTestPDF(title: title)
    }

    func endLibraryReadSession(
        bookID: String,
        sessionID: String,
        durationSeconds: Int
    ) async throws -> Bool {
        guard (0...LibraryReadSession.maxDurationSeconds).contains(durationSeconds) else {
            throw LibraryEndpointError.invalidDuration(durationSeconds)
        }
        activeReadSessions.removeValue(forKey: sessionID)
        return true
    }

    func verifyAdmissionEligibility(encryptedStudentCode: String) async throws -> Bool {
        !encryptedStudentCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Generates a compact, valid single-page PDF-1.4 payload for unit tests.
    private static func makeMinimalTestPDF(title: String) -> Data {
        let asciiTitle = RoomCodeNormalizer.foldVietnameseDiacritics(title)
            .replacingOccurrences(of: "(", with: "[")
            .replacingOccurrences(of: ")", with: "]")
        let stream = "BT /F1 18 Tf 56 720 Td (VAU Edu Digital Library - \(asciiTitle)) Tj ET"
        let objects = [
            "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n",
            "2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n",
            "3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>\nendobj\n",
            "4 0 obj\n<< /Length \(stream.utf8.count) >>\nstream\n\(stream)\nendstream\nendobj\n",
            "5 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n",
        ]

        var pdf = "%PDF-1.4\n"
        var offsets: [Int] = []
        for obj in objects {
            offsets.append(pdf.utf8.count)
            pdf.append(obj)
        }
        let xrefOffset = pdf.utf8.count
        pdf.append("xref\n0 \(objects.count + 1)\n")
        pdf.append("0000000000 65535 f \n")
        for offset in offsets {
            pdf.append(String(format: "%010d 00000 n \n", offset))
        }
        pdf.append("trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xrefOffset)\n%%EOF\n")
        return Data(pdf.utf8)
    }
}
