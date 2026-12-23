import Foundation
import os
import VAUCore
import VAUStorage

public struct LiveStudentRepository: StudentDataRepository, Sendable {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "LiveStudentRepository"
    )

    public let environment: AppEnvironment
    public let cacheStore: LocalCacheStore
    public let pdfDiskCache: LibraryPDFDiskCache
    public let profileEndpoints: ProfileEndpoints
    public let scheduleEndpoints: ScheduleEndpoints
    public let gradeEndpoints: GradeEndpoints
    public let attendanceEndpoints: AttendanceEndpoints
    public let tuitionEndpoints: TuitionEndpoints
    public let newsEndpoints: NewsEndpoints
    public let libraryEndpoints: LibraryEndpoints
    public let admissionEndpoints: AdmissionEndpoints
    public let surveyEndpoints: SurveyEndpoints

    public init(
        environment: AppEnvironment = .production,
        authenticatedClient: AuthenticatedHTTPClient,
        publicClient: HTTPClient = HTTPClient(),
        cacheStore: LocalCacheStore = LocalCacheStore(),
        pdfDiskCache: LibraryPDFDiskCache = LibraryPDFDiskCache(),
        portalWeb: PortalWebClient? = nil,
        libraryCookieProvider: LibraryEndpoints.LibraryCookieProvider? = nil
    ) {
        self.environment = environment
        self.cacheStore = cacheStore
        self.pdfDiskCache = pdfDiskCache
        self.profileEndpoints = ProfileEndpoints(environment: environment, client: authenticatedClient)
        self.scheduleEndpoints = ScheduleEndpoints(environment: environment, client: authenticatedClient)
        self.gradeEndpoints = GradeEndpoints(environment: environment, client: authenticatedClient)
        self.attendanceEndpoints = AttendanceEndpoints(environment: environment, client: authenticatedClient)
        self.tuitionEndpoints = TuitionEndpoints(environment: environment, client: authenticatedClient, portalWeb: portalWeb)
        self.newsEndpoints = NewsEndpoints(
            environment: environment,
            client: authenticatedClient,
            publicClient: publicClient
        )
        self.libraryEndpoints = LibraryEndpoints(
            environment: environment,
            publicClient: publicClient,
            mobileClient: authenticatedClient,
            libraryCookieProvider: libraryCookieProvider
        )
        self.admissionEndpoints = AdmissionEndpoints(environment: environment, client: authenticatedClient)
        self.surveyEndpoints = SurveyEndpoints(environment: environment, client: authenticatedClient)
    }

    public func fetchSummaryProfile() async throws -> CacheEnvelope<StudentSummaryProfile> {
        try await fetchWithCacheFallback(cacheKey: "profile.summary") {
            try await profileEndpoints.fetchSummaryProfile()
        }
    }

    public func fetchFullProfile() async throws -> CacheEnvelope<StudentFullProfile> {
        try await fetchWithCacheFallback(cacheKey: "profile.full") {
            try await profileEndpoints.fetchFullProfile()
        }
    }

    public func fetchAvatarData() async throws -> Data? {
        let cacheKey = "profile.avatar"
        do {
            if let fresh = try await profileEndpoints.fetchAvatarData(), !fresh.isEmpty {
                try? await cacheStore.save(fresh.base64EncodedString(), forKey: cacheKey)
                return fresh
            }
        } catch let authError as AuthError {
            throw authError
        } catch {
            Self.logger.notice("Falling back to cached avatar after network error: \(error.localizedDescription, privacy: .public)")
        }

        if let cached = await cacheStore.load(String.self, forKey: cacheKey),
           let decoded = Data(base64Encoded: cached.value),
           !decoded.isEmpty
        {
            return decoded
        }
        return nil
    }

    public func fetchProfileConfirmationStatus() async throws -> ProfileConfirmationStatus {
        try await profileEndpoints.fetchProfileConfirmationStatus()
    }

    public func fetchSemesters() async throws -> CacheEnvelope<[SemesterInfo]> {
        try await fetchWithCacheFallback(cacheKey: "schedule.semesters") {
            try await scheduleEndpoints.fetchSemesters()
        }
    }

    public func fetchWeeklySchedule(
        date: Date,
        isMonthly: Bool,
        language: AppLanguage
    ) async throws -> CacheEnvelope<[ScheduleEntry]> {
        let dateKey = ScheduleEndpoints.formatYYYYMMDD(date)
        let mode = isMonthly ? "monthly" : "weekly"
        let cacheKey = "schedule.\(mode).\(dateKey).\(language.rawValue)"
        return try await fetchWithCacheFallback(cacheKey: cacheKey) {
            try await scheduleEndpoints.fetchWeeklySchedule(
                date: date,
                isMonthly: isMonthly,
                language: language
            )
        }
    }

    public func fetchSemesterSchedule(semesterID: Int) async throws -> CacheEnvelope<[ScheduleEntry]> {
        try await fetchWithCacheFallback(cacheKey: "schedule.semester.\(semesterID)") {
            try await scheduleEndpoints.fetchSemesterSchedule(semesterID: semesterID)
        }
    }

    public func fetchExamSchedule() async throws -> CacheEnvelope<[ScheduleEntry]> {
        try await fetchWithCacheFallback(cacheKey: "schedule.exams") {
            try await scheduleEndpoints.fetchExamSchedule()
        }
    }

    public func fetchAcademicTranscript() async throws -> CacheEnvelope<AcademicTranscript> {
        try await fetchWithCacheFallback(cacheKey: "grades.transcript") {
            try await gradeEndpoints.fetchAcademicTranscript()
        }
    }

    public func fetchAttendanceHistory() async throws -> CacheEnvelope<AttendanceHistory> {
        try await fetchWithCacheFallback(cacheKey: "attendance.history") {
            try await attendanceEndpoints.fetchStudentHistory()
        }
    }

    public func fetchAttendanceAuditLog(recordID: String) async throws -> [AttendanceAuditEntry] {
        try await attendanceEndpoints.fetchRecordAuditLog(recordID: recordID)
    }

    public func submitAttendanceComplaint(
        recordID: String,
        content: String
    ) async throws -> AttendanceComplaint {
        try await attendanceEndpoints.submitComplaint(recordID: recordID, content: content)
    }

    public func fetchTuitionOverview(
        studentCode: String,
        semesterID: Int
    ) async throws -> CacheEnvelope<TuitionOverview> {
        let code = studentCode.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await fetchWithCacheFallback(
            cacheKey: "tuition.\(code).\(semesterID)",
            allowCachedValue: { !tuitionEndpoints.isOverviewRejected && !TuitionEndpoints.isAccessDenial($0) }
        ) {
            try await tuitionEndpoints.fetchOverview(studentCode: code, semesterID: semesterID)
        }
    }

    public func updateTuitionExtensions(
        studentCode: String,
        items: [TuitionExtensionUpdateItem]
    ) async throws -> TuitionExtensionUpdateResult {
        try await tuitionEndpoints.updateExtensions(studentCode: studentCode, items: items)
    }

    public func fetchNewsCategories() async throws -> [NewsCategory] {
        try await newsEndpoints.fetchCategories()
    }

    public func fetchNewsPage(
        pageNumber: Int,
        pageSize: Int,
        categoryID: String?,
        search: String?
    ) async throws -> CacheEnvelope<NewsPage> {
        let cacheKey = "news.page.\(pageNumber).\(pageSize).\(categoryID ?? "all").\(search ?? "")"
        return try await fetchWithCacheFallback(cacheKey: cacheKey) {
            try await newsEndpoints.fetchNewsPage(
                pageNumber: pageNumber,
                pageSize: pageSize,
                categoryID: categoryID,
                search: search
            )
        }
    }

    public func fetchNewsDetail(articleID: String) async throws -> CacheEnvelope<NewsArticleDetail> {
        try await fetchWithCacheFallback(cacheKey: "news.detail.\(articleID)") {
            try await newsEndpoints.fetchNewsDetail(articleID: articleID)
        }
    }

    public func fetchLibraryBooks(
        page: Int,
        pageSize: Int,
        search: String?
    ) async throws -> CacheEnvelope<LibraryPage> {
        let cacheKey = "library.books.\(page).\(pageSize).\(search ?? "")"
        return try await fetchWithCacheFallback(cacheKey: cacheKey) {
            try await libraryEndpoints.fetchBooks(page: page, pageSize: pageSize, search: search)
        }
    }

    public func fetchLibraryTOC(
        bookID: String
    ) async throws -> (source: LibraryTOCSource, items: [LibraryTOCItem]) {
        try await libraryEndpoints.fetchTableOfContents(bookID: bookID)
    }

    public func startLibraryReadSession(bookID: String) async throws -> LibraryReadSession {
        try await libraryEndpoints.startReadSession(bookID: bookID)
    }

    public func warmLibrarySession() async {
        await libraryEndpoints.warmProductionWebSession()
    }

    public func cachedLibraryPDFURL(bookID: String) async -> URL? {
        await pdfDiskCache.cachedFileURL(forBookID: bookID)
    }

    public func fetchLibraryPDFData(
        bookID: String,
        session: LibraryReadSession
    ) async throws -> Data {
        if let cachedURL = await pdfDiskCache.cachedFileURL(forBookID: bookID),
           let data = try? Data(contentsOf: cachedURL, options: .mappedIfSafe),
           !data.isEmpty
        {
            return data
        }
        let downloaded = try await libraryEndpoints.fetchPDFData(bookID: bookID, session: session)
        _ = try? await pdfDiskCache.storeData(downloaded, forBookID: bookID)
        return downloaded
    }

    public func fetchLibraryPDFFile(
        bookID: String,
        session: LibraryReadSession,
        onProgress: (@Sendable (LibraryDownloadProgress) -> Void)?
    ) async throws -> URL {
        if let cachedURL = await pdfDiskCache.cachedFileURL(forBookID: bookID) {
            let size = Int64((try? cachedURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            onProgress?(LibraryDownloadProgress(bytesReceived: size, expectedBytes: size > 0 ? size : nil))
            return cachedURL
        }

        let stagedURL = try await pdfDiskCache.makeStagingURL(forBookID: bookID)
        do {
            try await libraryEndpoints.fetchPDFFile(
                bookID: bookID,
                session: session,
                destinationURL: stagedURL,
                onProgress: onProgress
            )
            return try await pdfDiskCache.commitStagedFile(from: stagedURL, forBookID: bookID)
        } catch {
            await pdfDiskCache.removeStagingFile(at: stagedURL)
            throw error
        }
    }

    public func endLibraryReadSession(
        bookID: String,
        sessionID: String,
        durationSeconds: Int
    ) async throws -> Bool {
        try await libraryEndpoints.endReadSession(
            bookID: bookID,
            sessionID: sessionID,
            durationSeconds: durationSeconds
        )
    }

    public func verifyAdmissionEligibility(encryptedStudentCode: String) async throws -> Bool {
        try await admissionEndpoints.verifyEligibility(encryptedStudentCode: encryptedStudentCode)
    }

    public func fetchSurveys(status: SurveyListStatus) async throws -> [SurveySummary] {
        try await surveyEndpoints.fetchSurveys(status: status)
    }

    public func fetchSurveyDetail(id: Int, scopeID: Int?) async throws -> SurveyDetail {
        try await surveyEndpoints.fetchSurveyDetail(id: id, scopeID: scopeID)
    }

    public func saveSurveyDraft(id: Int, scopeID: Int?, answers: [SurveyAnswerInput]) async throws {
        try await surveyEndpoints.saveDraft(id: id, scopeID: scopeID, answers: answers)
    }

    public func submitSurvey(id: Int, scopeID: Int?, answers: [SurveyAnswerInput]) async throws {
        try await surveyEndpoints.submitSurvey(id: id, scopeID: scopeID, answers: answers)
    }

    public func clearCache() async throws {
        try await cacheStore.clearAll()
        try? await pdfDiskCache.clearAll()
    }

    private func fetchWithCacheFallback<Value: Codable & Sendable>(
        cacheKey: String,
        allowCachedValue: (Error) -> Bool = { _ in true },
        fetch: () async throws -> Value
    ) async throws -> CacheEnvelope<Value> {
        do {
            let freshValue = try await fetch()
            let now = Date()
            do {
                try await cacheStore.save(freshValue, forKey: cacheKey, at: now)
            } catch {
                Self.logger.warning("Cache write skipped for \(cacheKey, privacy: .private): \(error.localizedDescription, privacy: .public)")
            }
            return .fresh(freshValue, at: now)
        } catch let authError as AuthError {
            // Never mask expired sessions with stale cached data.
            throw authError
        } catch {
            if allowCachedValue(error), let cached = await cacheStore.load(Value.self, forKey: cacheKey) {
                Self.logger.notice("Serving cached snapshot for \(cacheKey, privacy: .private) after network error")
                return .cached(
                    cached.value,
                    cachedAt: cached.cachedAt,
                    note: error.localizedDescription
                )
            }
            throw error
        }
    }
}
