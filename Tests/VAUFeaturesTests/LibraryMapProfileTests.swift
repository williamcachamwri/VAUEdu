import Foundation
import Testing
import VAUCore
import VAUCrypto
import VAUDesignSystem
@testable import VAUFeatures
import VAUMapEngine
import VAUNetworking
import VAUStorage

private actor LibraryTelemetrySpyRepository: StudentDataRepository {
    private let base: StubStudentRepository
    private(set) var startedBookIDs: [String] = []
    private(set) var endedSessions: [(bookID: String, sessionID: String, durationSeconds: Int)] = []

    init(base: StubStudentRepository = StubStudentRepository()) {
        self.base = base
    }

    func fetchSummaryProfile() async throws -> CacheEnvelope<StudentSummaryProfile> {
        try await base.fetchSummaryProfile()
    }

    func fetchFullProfile() async throws -> CacheEnvelope<StudentFullProfile> {
        try await base.fetchFullProfile()
    }

    func fetchAvatarData() async throws -> Data? {
        try await base.fetchAvatarData()
    }

    func fetchProfileConfirmationStatus() async throws -> ProfileConfirmationStatus {
        try await base.fetchProfileConfirmationStatus()
    }

    func fetchSemesters() async throws -> CacheEnvelope<[SemesterInfo]> {
        try await base.fetchSemesters()
    }

    func fetchWeeklySchedule(
        date: Date,
        isMonthly: Bool,
        language: AppLanguage
    ) async throws -> CacheEnvelope<[ScheduleEntry]> {
        try await base.fetchWeeklySchedule(date: date, isMonthly: isMonthly, language: language)
    }

    func fetchSemesterSchedule(semesterID: Int) async throws -> CacheEnvelope<[ScheduleEntry]> {
        try await base.fetchSemesterSchedule(semesterID: semesterID)
    }

    func fetchExamSchedule() async throws -> CacheEnvelope<[ScheduleEntry]> {
        try await base.fetchExamSchedule()
    }

    func fetchAcademicTranscript() async throws -> CacheEnvelope<AcademicTranscript> {
        try await base.fetchAcademicTranscript()
    }

    func fetchAttendanceHistory() async throws -> CacheEnvelope<AttendanceHistory> {
        try await base.fetchAttendanceHistory()
    }

    func fetchAttendanceAuditLog(recordID: String) async throws -> [AttendanceAuditEntry] {
        try await base.fetchAttendanceAuditLog(recordID: recordID)
    }

    func submitAttendanceComplaint(
        recordID: String,
        content: String
    ) async throws -> AttendanceComplaint {
        try await base.submitAttendanceComplaint(recordID: recordID, content: content)
    }

    func fetchTuitionOverview(
        studentCode: String,
        semesterID: Int
    ) async throws -> CacheEnvelope<TuitionOverview> {
        try await base.fetchTuitionOverview(studentCode: studentCode, semesterID: semesterID)
    }

    func updateTuitionExtensions(
        studentCode: String,
        items: [TuitionExtensionUpdateItem]
    ) async throws -> TuitionExtensionUpdateResult {
        try await base.updateTuitionExtensions(studentCode: studentCode, items: items)
    }

    func fetchNewsCategories() async throws -> [NewsCategory] {
        try await base.fetchNewsCategories()
    }

    func fetchNewsPage(
        pageNumber: Int,
        pageSize: Int,
        categoryID: String?,
        search: String?
    ) async throws -> CacheEnvelope<NewsPage> {
        try await base.fetchNewsPage(
            pageNumber: pageNumber,
            pageSize: pageSize,
            categoryID: categoryID,
            search: search
        )
    }

    func fetchNewsDetail(articleID: String) async throws -> CacheEnvelope<NewsArticleDetail> {
        try await base.fetchNewsDetail(articleID: articleID)
    }

    func fetchLibraryBooks(
        page: Int,
        pageSize: Int,
        search: String?
    ) async throws -> CacheEnvelope<LibraryPage> {
        try await base.fetchLibraryBooks(page: page, pageSize: pageSize, search: search)
    }

    func fetchLibraryTOC(
        bookID: String
    ) async throws -> (source: LibraryTOCSource, items: [LibraryTOCItem]) {
        try await base.fetchLibraryTOC(bookID: bookID)
    }

    func startLibraryReadSession(bookID: String) async throws -> LibraryReadSession {
        startedBookIDs.append(bookID)
        return try await base.startLibraryReadSession(bookID: bookID)
    }

    func fetchLibraryPDFData(bookID: String, session: LibraryReadSession) async throws -> Data {
        try await base.fetchLibraryPDFData(bookID: bookID, session: session)
    }

    func endLibraryReadSession(
        bookID: String,
        sessionID: String,
        durationSeconds: Int
    ) async throws -> Bool {
        endedSessions.append((bookID, sessionID, durationSeconds))
        return try await base.endLibraryReadSession(
            bookID: bookID,
            sessionID: sessionID,
            durationSeconds: durationSeconds
        )
    }

    func verifyAdmissionEligibility(encryptedStudentCode: String) async throws -> Bool {
        try await base.verifyAdmissionEligibility(encryptedStudentCode: encryptedStudentCode)
    }
}

private actor TestPlatformBridge: PlatformBridge {
    nonisolated let appVersionString: String
    nonisolated let appBuildNumber: String
    private var biometricAvailable: Bool
    private var storedAdmissionKey: String?
    private(set) var copiedTexts: [String] = []
    private(set) var cancelledRemindersCount: Int = 0
    private(set) var openedURLs: [URL] = []

    init(
        appVersionString: String = "1.0.9",
        appBuildNumber: String = "31",
        biometricAvailable: Bool = true,
        storedAdmissionKey: String? = nil
    ) {
        self.appVersionString = appVersionString
        self.appBuildNumber = appBuildNumber
        self.biometricAvailable = biometricAvailable
        self.storedAdmissionKey = storedAdmissionKey
    }

    func performSilentOIDCLogin(
        transaction: OIDCAuthorizationTransaction,
        username: String,
        password: String
    ) async throws -> SilentOIDCLoginResult {
        SilentOIDCLoginResult(authorizationCode: "test-code", state: transaction.state)
    }

    func isBiometricAuthenticationAvailable() async -> Bool {
        biometricAvailable
    }

    func authenticateBiometrically(reason: String) async throws -> Bool {
        biometricAvailable
    }

    func generateQRCodePNGData(payload: String, pixelSize: Int) async -> Data? {
        nil
    }

    func syncStudyReminders(_ reminders: [LocalStudyReminder]) async throws {}

    func listScheduledStudyReminders() async -> [LocalStudyReminder] {
        []
    }

    func cancelAllStudyReminders() async {
        cancelledRemindersCount += 1
    }

    func openExternalURL(_ url: URL) async -> Bool {
        openedURLs.append(url)
        return false
    }

    func openAppleMapsDirections(
        destinationName: String,
        address: String,
        latitude: Double,
        longitude: Double
    ) async -> Bool {
        true
    }

    func inspectDeviceSecurity(strictMode: Bool) async -> DeviceSecurityReport {
        DeviceSecurityReport()
    }

    func loadAdmissionEncryptionKey() async -> String? {
        storedAdmissionKey
    }

    func saveAdmissionEncryptionKey(_ base64Key: String) async throws {
        storedAdmissionKey = base64Key
    }

    func copyToClipboard(_ text: String) async {
        copiedTexts.append(text)
    }

    func triggerHaptic(_ style: HapticFeedbackStyle) async {}

    func setScreenBrightnessBoost(enabled: Bool) async {}
}

private final class MutableTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) {
        self.current = start
    }

    func now() -> Date {
        lock.withLock { current }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock {
            current = current.addingTimeInterval(seconds)
        }
    }
}

@MainActor
@Suite("Library, CampusMap, Profile, Admissions & Portals")
struct LibraryMapProfileTests {
    @Test func libraryStoreLoadsPaginatedCatalogAndSearchesByTitleAuthorISBN() async throws {
        let suiteName = "vau.test.library.catalog.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let repo = StubStudentRepository()
        let progressStore = ReadingProgressStore(suiteName: suiteName)
        let store = LibraryStore(
            repository: repo,
            progressStore: progressStore,
            accountID: TestStudentFixtures.identity.accountID,
            pageSize: 4
        )

        await store.loadInitial()
        #expect(store.catalogState == .loaded)
        #expect(store.books.count == 4)
        #expect(store.totalCount == TestStudentFixtures.libraryBooks.count)
        #expect(store.hasNextPage)

        await store.loadNextPage()
        #expect(store.books.count == TestStudentFixtures.libraryBooks.count)
        #expect(!store.hasNextPage)

        await store.search("Swift")
        #expect(store.books.count == 1)
        #expect(store.books.first?.id == "lib-book-4")

        await store.search("978-604-73-9102-8")
        #expect(store.books.count == 1)
        #expect(store.books.first?.id == "lib-book-2")

        await store.search("Le Hoang Nam")
        #expect(store.books.count == 1)
        #expect(store.books.first?.id == "lib-book-2")
    }

    @Test func libraryStorePersistsBookmarksReaderThemeAndReadingSessionTelemetry() async throws {
        let suiteName = "vau.test.library.session.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let spyRepo = LibraryTelemetrySpyRepository()
        let progressStore = ReadingProgressStore(suiteName: suiteName)
        let clock = MutableTestClock(Date(timeIntervalSince1970: 1_780_000_000))
        let accountID = TestStudentFixtures.identity.accountID

        let store = LibraryStore(
            repository: spyRepo,
            progressStore: progressStore,
            accountID: accountID,
            clock: { clock.now() }
        )

        let targetBook = try #require(TestStudentFixtures.libraryBooks.first)
        await store.toggleSave(targetBook)
        #expect(store.isBookSaved(targetBook.id))
        #expect(store.savedBooks.map(\.id) == [targetBook.id])

        await store.setReaderTheme(.paper)
        #expect(store.readerTheme == .paper)

        let opened = await store.openReader(for: targetBook)
        #expect(opened)
        let active = try #require(store.activeReader)
        #expect(active.hasValidPDFHeader)
        #expect(!active.tocItems.isEmpty)
        #expect(active.currentPage == 1)

        await store.recordPageChange(5, totalPages: 12)
        #expect(store.activeReader?.currentPage == 5)

        clock.advance(by: 185)
        await store.closeReader()
        #expect(store.activeReader == nil)

        let ended = await spyRepo.endedSessions
        #expect(ended.count == 1)
        #expect(ended.first?.bookID == targetBook.id)
        #expect(ended.first?.sessionID == active.session.sessionID)
        #expect(ended.first?.durationSeconds == 185)

        let reloadedStore = LibraryStore(
            repository: spyRepo,
            progressStore: ReadingProgressStore(suiteName: suiteName),
            accountID: accountID
        )
        await reloadedStore.syncReadingShelf()
        #expect(reloadedStore.isBookSaved(targetBook.id))
        #expect(reloadedStore.readerTheme == .paper)
        #expect(reloadedStore.progress(for: targetBook.id)?.currentPage == 5)
    }

    @Test func libraryStoreRejectsPrintOnlyBookWithoutStartingSession() async {
        let suiteName = "vau.test.library.printonly.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let spyRepo = LibraryTelemetrySpyRepository()
        let store = LibraryStore(
            repository: spyRepo,
            progressStore: ReadingProgressStore(suiteName: suiteName),
            accountID: "student-print-test"
        )
        let printBook = LibraryBook(id: "print-1", title: "Print Reference", hasPDF: false)

        let opened = await store.openReader(for: printBook)
        #expect(!opened)
        #expect(store.activeReader == nil)
        #expect(store.readerErrorMessage == "library.no_pdf")
        #expect(await spyRepo.startedBookIDs.isEmpty)
    }

    @Test func campusMapControllerFocusesF100AndSupportsManualFloorScrubberAndGateSwitch() throws {
        let controller = CampusMapController(initialCampus: .cs1, initialRenderMode: .threeD)

        let focusResult = controller.focusRoom("F100")
        guard case let .focused(room, building, route) = focusResult else {
            Issue.record("Expected F100 to resolve to toaH on CS2")
            return
        }

        #expect(controller.selectedCampus == .cs2)
        #expect(room.code == "F100")
        #expect(building.id == "toaH")
        #expect(controller.activeFloorLevel == 0)
        #expect(controller.availableFloorScrubberLevels == [0, 1])
        #expect(route?.targetStairID == "16")

        controller.setManualFloor(1)
        #expect(controller.activeFloorLevel == 1)
        let floor1Visibility = controller.visibleFloors(for: building)
        #expect(floor1Visibility.highlightedFloor == 1)
        #expect(floor1Visibility.visibleFloors == [0, 1])

        controller.setManualFloor(nil)
        #expect(controller.activeFloorLevel == 0)

        let cs1Result = controller.focusRoom("A303")
        guard case .focused = cs1Result else {
            Issue.record("Expected A303 to focus on CS1")
            return
        }
        #expect(controller.selectedCampus == .cs1)
        #expect(controller.activeRoute?.originGateID == "cong-nvt")

        controller.selectOriginGate("cong-ntt")
        #expect(controller.activeRoute?.originGateID == "cong-ntt")

        controller.toggleCategory(.wc)
        #expect(!controller.categoryFilters.contains(.wc))
        controller.searchQuery = "dao tao"
        #expect(controller.searchResults.contains { $0.badgeCode == "A303" })

        let mapView = CampusMapView(controller: controller, language: .vi, initialFocusRoom: "F100")
        let scrubber = CampusFloorScrubber(controller: controller, language: .vi)
        _ = (mapView, scrubber)
    }

    @Test func profileStoreLoadsAllTenSectionsAndPersistsPreferencesBellScheduleAndCacheClear() async throws {
        let suiteName = "vau.test.profile.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let cacheDir = FileManager.default.temporaryDirectory
            .appending(path: "vau-profile-cache-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: cacheDir) }

        let cacheStore = LocalCacheStore(directoryURL: cacheDir)
        try await cacheStore.save("cached-payload", forKey: "profile-test")

        let bridge = TestPlatformBridge(appVersionString: "1.0.9", appBuildNumber: "31", biometricAvailable: true)
        var capturedTheme: AppThemePreference?
        var capturedLanguage: AppLanguage?

        let store = ProfileStore(
            repository: StubStudentRepository(),
            preferencesStore: UserPreferencesStore(suiteName: suiteName),
            cacheStore: cacheStore,
            platformBridge: bridge,
            onThemeChanged: { capturedTheme = $0 },
            onLanguageChanged: { capturedLanguage = $0 }
        )

        await store.load()
        let full = try #require(store.fullProfile)
        #expect(full.basic.studentID == TestStudentFixtures.studentCode)
        #expect(!full.identityCard.identityNumber.isEmpty)
        #expect(!full.academic.major.isEmpty)
        #expect(full.advisor.academicAdvisorName != nil)
        #expect(full.contact.email != nil)
        #expect(full.bank.bankName != nil)
        #expect(full.insurance.healthInsuranceCode != nil)
        #expect(full.youthPolicy.region != nil)
        #expect(full.entranceScore.totalScore != nil)
        #expect(!full.familyRelations.isEmpty)
        #expect(store.biometricAvailable)
        #expect(store.cacheSizeBytes > 0)
        #expect(store.appVersionDisplay.contains("1.0.9"))
        #expect(store.appVersionDisplay.contains("31"))

        await store.setTheme(.daylight)
        await store.setLanguage(.en)
        #expect(capturedTheme == .daylight)
        #expect(capturedLanguage == .en)
        #expect(store.appVersionDisplay == "Version 1.0.9 (31)")

        await store.setStudyReminders(enabled: false, leadMinutes: 15)
        #expect(await bridge.cancelledRemindersCount == 1)

        let customPeriod1 = PeriodClockSlot(period: 1, startHour: 7, startMinute: 15, endHour: 8, endMinute: 5)
        await store.updateBellSlot(customPeriod1)
        #expect(store.preferences.fallbackBellSchedule.slot(for: 1)?.startText == "07:15")

        let reloaded = ProfileStore(
            repository: StubStudentRepository(),
            preferencesStore: UserPreferencesStore(suiteName: suiteName)
        )
        await reloaded.load()
        #expect(reloaded.themePreference == .daylight)
        #expect(reloaded.language == .en)
        #expect(!reloaded.preferences.studyRemindersEnabled)
        #expect(reloaded.preferences.reminderLeadMinutes == 15)
        #expect(reloaded.preferences.fallbackBellSchedule.slot(for: 1)?.startText == "07:15")

        await store.resetBellSchedule()
        #expect(store.preferences.fallbackBellSchedule == .defaultVAU)

        await store.clearCache()
        #expect(store.cacheSizeBytes == 0)

        await store.copyText(full.basic.studentID)
        #expect(await bridge.copiedTexts == [full.basic.studentID])
    }

    @Test func bookCoverImageCacheNormalizesLegacyDevLibraryCoverHostToProduction() throws {
        let legacy = try #require(
            URL(string: "https://dev-library.vau.edu.vn/uploads/books/covers/sample.jpg")
        )
        let normalized = BookCoverImageCache.normalizedCoverURL(legacy)
        #expect(
            normalized.absoluteString
                == "https://library.vau.edu.vn/uploads/books/covers/sample.jpg"
        )

        let unrelated = try #require(URL(string: "https://cdn.example.com/uploads/books/covers/sample.jpg"))
        #expect(BookCoverImageCache.normalizedCoverURL(unrelated) == unrelated)
    }

    @Test func profileStoreHydratesCacheAndSkipsRedundantTabReloads() async throws {
        actor CountingProfileRepository: StudentDataRepository {
            let base = StubStudentRepository()
            private(set) var summaryCalls = 0
            private(set) var fullCalls = 0
            private(set) var avatarCalls = 0

            func fetchSummaryProfile() async throws -> CacheEnvelope<StudentSummaryProfile> {
                summaryCalls += 1
                return try await base.fetchSummaryProfile()
            }
            func fetchFullProfile() async throws -> CacheEnvelope<StudentFullProfile> {
                fullCalls += 1
                return try await base.fetchFullProfile()
            }
            func fetchAvatarData() async throws -> Data? {
                avatarCalls += 1
                return nil
            }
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

        let suiteName = "vau.test.profile.preload.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let cacheDir = FileManager.default.temporaryDirectory
            .appending(path: "vau-profile-preload-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: cacheDir) }

        let cacheStore = LocalCacheStore(directoryURL: cacheDir)
        let avatarBytes = Data([0x89, 0x50, 0x4E, 0x47])
        try await cacheStore.save(TestStudentFixtures.summaryProfile, forKey: "profile.summary")
        try await cacheStore.save(avatarBytes.base64EncodedString(), forKey: "profile.avatar")

        let repo = CountingProfileRepository()
        let store = ProfileStore(
            repository: repo,
            preferencesStore: UserPreferencesStore(suiteName: suiteName),
            cacheStore: cacheStore,
            fallbackIdentity: TestStudentFixtures.identity
        )

        #expect(store.displayName == TestStudentFixtures.identity.fullName)
        #expect(store.displayStudentCode == TestStudentFixtures.studentCode)

        await store.loadIfNeeded()
        #expect(store.hasLoadedOnce)
        #expect(store.avatarData == avatarBytes)
        #expect(await repo.summaryCalls == 1)
        #expect(await repo.fullCalls == 1)
        #expect(await repo.avatarCalls == 1)

        // Repeated tab visits must not trigger redundant network loads.
        await store.loadIfNeeded()
        await store.loadIfNeeded()
        #expect(await repo.summaryCalls == 1)
        #expect(await repo.fullCalls == 1)
        #expect(await repo.avatarCalls == 1)

        // Explicit pull-to-refresh still fetches fresh data.
        await store.refresh()
        #expect(await repo.summaryCalls == 2)
    }

    @Test func profileStoreCountsAndClearsLibraryPDFDiskCacheAlongsideOfflineCache() async throws {
        let suiteName = "vau.test.profile.pdfcache.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let root = FileManager.default.temporaryDirectory
            .appending(path: "vau-profile-pdf-cache-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        let offlineDir = root.appending(path: "offline", directoryHint: .isDirectory)
        let pdfDir = root.appending(path: "pdfs", directoryHint: .isDirectory)
        let cacheStore = LocalCacheStore(directoryURL: offlineDir)
        let pdfDiskCache = LibraryPDFDiskCache(directoryURL: pdfDir)

        try await cacheStore.save("snapshot", forKey: "home.snapshot")
        var samplePDF = Data("%PDF-1.7\n".utf8)
        samplePDF.append(Data(repeating: 0x41, count: 512 * 1024))
        _ = try await pdfDiskCache.storeData(samplePDF, forBookID: "book-large-300p")

        let store = ProfileStore(
            repository: StubStudentRepository(),
            preferencesStore: UserPreferencesStore(suiteName: suiteName),
            cacheStore: cacheStore,
            pdfDiskCache: pdfDiskCache,
            includeSystemCaches: false
        )

        await store.refreshCacheSize()
        #expect(store.cacheSizeBytes >= 512 * 1024)

        await store.clearCache()
        #expect(store.cacheSizeBytes == 0)
        #expect(await pdfDiskCache.isCached(bookID: "book-large-300p") == false)
    }

    @Test func admissionOnboardingLauncherValidatesKeyAndEncryptsStudentCode() async throws {
        let missingKeyBridge = TestPlatformBridge(storedAdmissionKey: nil)
        let missingResult = await AdmissionOnboardingLauncher.prepareLaunch(
            studentCode: TestStudentFixtures.studentCode,
            platformBridge: missingKeyBridge
        )
        #expect(missingResult == .missingEncryptionKey)

        let rawKey = Data((0..<32).map { UInt8($0 + 1) }).base64EncodedString()
        let configuredBridge = TestPlatformBridge(storedAdmissionKey: rawKey)
        let readyResult = await AdmissionOnboardingLauncher.prepareLaunch(
            studentCode: " \(TestStudentFixtures.studentCode) ",
            platformBridge: configuredBridge,
            repository: StubStudentRepository()
        )

        guard case let .ready(encryptedCode, url) = readyResult else {
            Issue.record("Expected encrypted admission onboarding launch URL")
            return
        }

        let decrypted = try AdmissionEncryptor.decrypt(token: encryptedCode, base64Key: rawKey)
        #expect(decrypted == TestStudentFixtures.studentCode)
        #expect(url.absoluteString.contains("?code=\(encryptedCode)"))

        let portalState = ExternalPortalState(initialURL: url)
        portalState.requestReload()
        portalState.presentSSOPasswordPrompt(error: nil)
        #expect(portalState.reloadCounter == 1)
        #expect(portalState.showsSSOPasswordPrompt)
        portalState.submitSSOPassword("secret")
        #expect(!portalState.showsSSOPasswordPrompt)
        portalState.markSecurityBlocked("Blocked origin")
        #expect(portalState.securityState == .blocked(reason: "Blocked origin"))
    }
}
