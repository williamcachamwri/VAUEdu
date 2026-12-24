import Foundation
import Testing
import VAUCore
import VAUCrypto
import VAUFeatures
import VAUNetworking
import VAUStorage

private actor MockPlatformBridge: PlatformBridge {
    var biometricAvailable: Bool = true
    var biometricShouldApprove: Bool = true
    var securityReport: DeviceSecurityReport = DeviceSecurityReport()
    var silentLoginHandler: (@Sendable (OIDCAuthorizationTransaction, String, String) async throws -> SilentOIDCLoginResult)?
    var syncedReminders: [LocalStudyReminder] = []
    var cancelRemindersCallCount: Int = 0
    var openedURLs: [URL] = []
    var copiedStrings: [String] = []
    var brightnessEvents: [Bool] = []

    nonisolated let appVersionString: String = "1.0.9"
    nonisolated let appBuildNumber: String = "31"

    func setBiometric(available: Bool, approve: Bool) {
        biometricAvailable = available
        biometricShouldApprove = approve
    }

    func setSecurityReport(_ report: DeviceSecurityReport) {
        securityReport = report
    }

    func setSilentLoginHandler(
        _ handler: (@Sendable (OIDCAuthorizationTransaction, String, String) async throws -> SilentOIDCLoginResult)?
    ) {
        silentLoginHandler = handler
    }

    func performSilentOIDCLogin(
        transaction: OIDCAuthorizationTransaction,
        username: String,
        password: String
    ) async throws -> SilentOIDCLoginResult {
        if let silentLoginHandler {
            return try await silentLoginHandler(transaction, username, password)
        }
        return SilentOIDCLoginResult(authorizationCode: "mock-auth-code", state: transaction.state)
    }

    func isBiometricAuthenticationAvailable() async -> Bool {
        biometricAvailable
    }

    func authenticateBiometrically(reason: String) async throws -> Bool {
        biometricShouldApprove
    }

    func generateQRCodePNGData(payload: String, pixelSize: Int) async -> Data? {
        Data(payload.utf8)
    }

    func syncStudyReminders(_ reminders: [LocalStudyReminder]) async throws {
        syncedReminders = reminders
    }

    func listScheduledStudyReminders() async -> [LocalStudyReminder] {
        syncedReminders
    }

    func cancelAllStudyReminders() async {
        cancelRemindersCallCount += 1
        syncedReminders = []
    }

    func openExternalURL(_ url: URL) async -> Bool {
        openedURLs.append(url)
        return true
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
        DeviceSecurityReport(
            findings: securityReport.findings,
            isStrictBlockingEnabled: strictMode
        )
    }

    func loadAdmissionEncryptionKey() async -> String? { nil }
    func saveAdmissionEncryptionKey(_ base64Key: String) async throws {}

    func copyToClipboard(_ text: String) async {
        copiedStrings.append(text)
    }

    func triggerHaptic(_ style: HapticFeedbackStyle) async {}

    func setScreenBrightnessBoost(enabled: Bool) async {
        brightnessEvents.append(enabled)
    }
}

private struct StaleScheduleStubRepository: StudentDataRepository {
    let referenceDate: Date
    let staleTimestamp: Date
    let profileConfirmed: Bool

    init(
        referenceDate: Date = Date(),
        staleTimestamp: Date = Date().addingTimeInterval(-3600),
        profileConfirmed: Bool = true
    ) {
        self.referenceDate = referenceDate
        self.staleTimestamp = staleTimestamp
        self.profileConfirmed = profileConfirmed
    }

    func fetchSummaryProfile() async throws -> CacheEnvelope<StudentSummaryProfile> {
        .cached(TestStudentFixtures.summaryProfile, cachedAt: staleTimestamp, note: "offline")
    }

    func fetchFullProfile() async throws -> CacheEnvelope<StudentFullProfile> {
        .cached(TestStudentFixtures.fullProfile, cachedAt: staleTimestamp, note: "offline")
    }

    func fetchAvatarData() async throws -> Data? { nil }

    func fetchProfileConfirmationStatus() async throws -> ProfileConfirmationStatus {
        ProfileConfirmationStatus(
            isConfirmed: profileConfirmed,
            confirmationURL: AppEnvironment.production.personalProfileWebURL
        )
    }

    func fetchSemesters() async throws -> CacheEnvelope<[SemesterInfo]> {
        .fresh(TestStudentFixtures.semesters, at: referenceDate)
    }

    func fetchWeeklySchedule(
        date: Date,
        isMonthly: Bool,
        language: AppLanguage
    ) async throws -> CacheEnvelope<[ScheduleEntry]> {
        let lessons = TestStudentFixtures.scheduleEntries(around: referenceDate).filter { !$0.kind.isExam }
        return .cached(lessons, cachedAt: staleTimestamp, note: "offline")
    }

    func fetchSemesterSchedule(semesterID: Int) async throws -> CacheEnvelope<[ScheduleEntry]> {
        let lessons = TestStudentFixtures.scheduleEntries(around: referenceDate).filter { !$0.kind.isExam }
        return .fresh(lessons, at: referenceDate)
    }

    func fetchExamSchedule() async throws -> CacheEnvelope<[ScheduleEntry]> {
        .fresh(TestStudentFixtures.examEntries(around: referenceDate), at: referenceDate)
    }

    func fetchAcademicTranscript() async throws -> CacheEnvelope<AcademicTranscript> {
        .fresh(TestStudentFixtures.transcript, at: referenceDate)
    }

    func fetchAttendanceHistory() async throws -> CacheEnvelope<AttendanceHistory> {
        .fresh(TestStudentFixtures.attendanceHistory(around: referenceDate), at: referenceDate)
    }

    func fetchAttendanceAuditLog(recordID: String) async throws -> [AttendanceAuditEntry] { [] }

    func submitAttendanceComplaint(recordID: String, content: String) async throws -> AttendanceComplaint {
        AttendanceComplaint(id: "c", recordID: recordID, content: content, status: .pending, submittedAt: referenceDate)
    }

    func fetchTuitionOverview(studentCode: String, semesterID: Int) async throws -> CacheEnvelope<TuitionOverview> {
        .fresh(TestStudentFixtures.tuitionOverview(around: referenceDate), at: referenceDate)
    }

    func updateTuitionExtensions(
        studentCode: String,
        items: [TuitionExtensionUpdateItem]
    ) async throws -> TuitionExtensionUpdateResult {
        TuitionExtensionUpdateResult(totalItems: items.count, updatedCount: items.count, message: "OK", errors: [])
    }

    func fetchNewsCategories() async throws -> [NewsCategory] { TestStudentFixtures.newsCategories }

    func fetchNewsPage(
        pageNumber: Int,
        pageSize: Int,
        categoryID: String?,
        search: String?
    ) async throws -> CacheEnvelope<NewsPage> {
        let items = Array(TestStudentFixtures.newsSummaries(around: referenceDate).prefix(pageSize))
        let page = NewsPage(items: items, pageNumber: pageNumber, pageSize: pageSize, totalItems: items.count, totalPages: 1)
        return .cached(page, cachedAt: staleTimestamp, note: "offline")
    }

    func fetchNewsDetail(articleID: String) async throws -> CacheEnvelope<NewsArticleDetail> {
        .fresh(TestStudentFixtures.newsArticles(around: referenceDate)[0], at: referenceDate)
    }

    func fetchLibraryBooks(page: Int, pageSize: Int, search: String?) async throws -> CacheEnvelope<LibraryPage> {
        let pageData = LibraryPage(items: TestStudentFixtures.libraryBooks, page: page, pageSize: pageSize, totalCount: TestStudentFixtures.libraryBooks.count, totalPages: 1)
        return .fresh(pageData, at: referenceDate)
    }

    func fetchLibraryTOC(bookID: String) async throws -> (source: LibraryTOCSource, items: [LibraryTOCItem]) {
        (.manual, [])
    }

    func startLibraryReadSession(bookID: String) async throws -> LibraryReadSession {
        LibraryReadSession(bookID: bookID, sessionID: "s", viewMode: "native", filePath: "/api/mobile/books/\(bookID)/file", startedAt: referenceDate)
    }

    func fetchLibraryPDFData(bookID: String, session: LibraryReadSession) async throws -> Data { Data() }

    func endLibraryReadSession(bookID: String, sessionID: String, durationSeconds: Int) async throws -> Bool { true }

    func verifyAdmissionEligibility(encryptedStudentCode: String) async throws -> Bool { true }
}

private struct PartialFailureRepository: StudentDataRepository {
    enum StubFailure: Error {
        case unavailable
    }

    let base: StubStudentRepository
    var failProfile: Bool = false
    var failSemesters: Bool = false
    var failLessons: Bool = false
    var failExams: Bool = false
    var failNews: Bool = false
    var beforeLessons: (@Sendable () async -> Void)? = nil

    func fetchSummaryProfile() async throws -> CacheEnvelope<StudentSummaryProfile> {
        if failProfile { throw StubFailure.unavailable }
        return try await base.fetchSummaryProfile()
    }

    func fetchFullProfile() async throws -> CacheEnvelope<StudentFullProfile> {
        try await base.fetchFullProfile()
    }

    func fetchAvatarData() async throws -> Data? { nil }

    func fetchProfileConfirmationStatus() async throws -> ProfileConfirmationStatus {
        try await base.fetchProfileConfirmationStatus()
    }

    func fetchSemesters() async throws -> CacheEnvelope<[SemesterInfo]> {
        if failSemesters { throw StubFailure.unavailable }
        return try await base.fetchSemesters()
    }

    func fetchWeeklySchedule(
        date: Date,
        isMonthly: Bool,
        language: AppLanguage
    ) async throws -> CacheEnvelope<[ScheduleEntry]> {
        await beforeLessons?()
        if failLessons { throw StubFailure.unavailable }
        return try await base.fetchWeeklySchedule(date: date, isMonthly: isMonthly, language: language)
    }

    func fetchSemesterSchedule(semesterID: Int) async throws -> CacheEnvelope<[ScheduleEntry]> {
        if failLessons { throw StubFailure.unavailable }
        return try await base.fetchSemesterSchedule(semesterID: semesterID)
    }

    func fetchExamSchedule() async throws -> CacheEnvelope<[ScheduleEntry]> {
        if failExams { throw StubFailure.unavailable }
        return try await base.fetchExamSchedule()
    }

    func fetchAcademicTranscript() async throws -> CacheEnvelope<AcademicTranscript> {
        try await base.fetchAcademicTranscript()
    }

    func fetchAttendanceHistory() async throws -> CacheEnvelope<AttendanceHistory> {
        try await base.fetchAttendanceHistory()
    }

    func fetchAttendanceAuditLog(recordID: String) async throws -> [AttendanceAuditEntry] { [] }

    func submitAttendanceComplaint(recordID: String, content: String) async throws -> AttendanceComplaint {
        try await base.submitAttendanceComplaint(recordID: recordID, content: content)
    }

    func fetchTuitionOverview(studentCode: String, semesterID: Int) async throws -> CacheEnvelope<TuitionOverview> {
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
        if failNews { throw StubFailure.unavailable }
        return try await base.fetchNewsPage(
            pageNumber: pageNumber,
            pageSize: pageSize,
            categoryID: categoryID,
            search: search
        )
    }

    func fetchNewsDetail(articleID: String) async throws -> CacheEnvelope<NewsArticleDetail> {
        try await base.fetchNewsDetail(articleID: articleID)
    }

    func fetchLibraryBooks(page: Int, pageSize: Int, search: String?) async throws -> CacheEnvelope<LibraryPage> {
        try await base.fetchLibraryBooks(page: page, pageSize: pageSize, search: search)
    }

    func fetchLibraryTOC(bookID: String) async throws -> (source: LibraryTOCSource, items: [LibraryTOCItem]) {
        try await base.fetchLibraryTOC(bookID: bookID)
    }

    func startLibraryReadSession(bookID: String) async throws -> LibraryReadSession {
        try await base.startLibraryReadSession(bookID: bookID)
    }

    func fetchLibraryPDFData(bookID: String, session: LibraryReadSession) async throws -> Data {
        try await base.fetchLibraryPDFData(bookID: bookID, session: session)
    }

    func endLibraryReadSession(bookID: String, sessionID: String, durationSeconds: Int) async throws -> Bool {
        try await base.endLibraryReadSession(bookID: bookID, sessionID: sessionID, durationSeconds: durationSeconds)
    }

    func verifyAdmissionEligibility(encryptedStudentCode: String) async throws -> Bool { true }
}

private func makeUnsignedJWT(payload: [String: Any]) throws -> String {
    let headerData = try JSONSerialization.data(withJSONObject: ["alg": "none", "typ": "JWT"])
    let payloadData = try JSONSerialization.data(withJSONObject: payload)
    let header = Base64URL.encode(headerData, padded: false)
    let body = Base64URL.encode(payloadData, padded: false)
    return "\(header).\(body).signature"
}

private func makeIsolatedCacheStore() -> LocalCacheStore {
    let tempDir = FileManager.default.temporaryDirectory
        .appending(path: "vau-features-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    return LocalCacheStore(directoryURL: tempDir)
}

private func makeIsolatedPreferencesStore() -> UserPreferencesStore {
    let suite = "com.vinhkhang.vau.tests.\(UUID().uuidString)"
    UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    return UserPreferencesStore(suiteName: suite)
}

private func makeFixedDate(
    year: Int,
    month: Int,
    day: Int,
    hour: Int,
    minute: Int,
    calendar: Calendar
) -> Date {
    calendar.date(
        from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
    )!
}

@MainActor
@Suite("AppSessionStore, AppRouter, HomeStore, and ScheduleStore")
struct HomeScheduleTests {
    @Test func bootstrapRoutesToOnboardingThenLoginAndClearsLegacyDemoFlag() async {
        let bridge = MockPlatformBridge()
        let vault = SessionVault(backend: MemoryKeychainBackend())
        let suiteName = "vau.tests.legacy-demo.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(true, forKey: "vau.pref.demo_mode")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = UserPreferencesStore(suiteName: suiteName)
        let cache = makeIsolatedCacheStore()

        let store = AppSessionStore(
            platformBridge: bridge,
            sessionVault: vault,
            preferencesStore: prefs,
            cacheStore: cache
        )

        await store.bootstrap()
        #expect(store.sessionState == .onboarding)
        #expect(defaults.object(forKey: "vau.pref.demo_mode") == nil)

        await store.completeOnboarding()
        #expect(store.sessionState == .unauthenticated(lastUsername: nil, biometricAvailable: false))
    }

    @Test func bootstrapDeviceSecurityAdvisoryIsNonBlockingAndStrictModeBlocks() async {
        let bridge = MockPlatformBridge()
        let finding = SecurityFinding(
            id: "jb-1",
            kind: .jailbreakPath,
            severity: .blocking,
            detail: "Detected test path"
        )
        await bridge.setSecurityReport(DeviceSecurityReport(findings: [finding], isStrictBlockingEnabled: false))

        let prefs = makeIsolatedPreferencesStore()
        let store = AppSessionStore(
            platformBridge: bridge,
            sessionVault: SessionVault(backend: MemoryKeychainBackend()),
            preferencesStore: prefs,
            cacheStore: makeIsolatedCacheStore()
        )

        await store.bootstrap()
        #expect(store.isSecurityNoticePresented)
        #expect(store.sessionState == .onboarding)

        await store.setStrictDeviceSecurity(true)
        await store.bootstrap()
        #expect(store.sessionState == .securityBlocked(reasons: [finding]))
    }

    @Test func liveStudentLoginGatesUnconfirmedProfileAndSignOutClearsState() async throws {
        let bridge = MockPlatformBridge()
        let transport = MockHTTPTransport()
        let vault = SessionVault(backend: MemoryKeychainBackend())
        let prefs = makeIsolatedPreferencesStore()
        let cache = makeIsolatedCacheStore()

        let studentAccessToken = try makeUnsignedJWT(payload: [
            "sub": "acc-2254810128",
            "studentCode": "2254810128",
            "fullName": "Nguyễn Minh Khang",
            "email": "2254810128@vau.edu.vn",
            "realm_access": ["roles": ["student"]],
            "exp": Int(Date().addingTimeInterval(3600).timeIntervalSince1970),
        ])

        await transport.setHandler { request in
            if request.url.path.hasSuffix("/token") {
                let json = """
                {
                  "access_token": "\(studentAccessToken)",
                  "refresh_token": "live-refresh-token-1",
                  "token_type": "Bearer",
                  "expires_in": 3600,
                  "scope": "openid profile email offline_access"
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(json.utf8))
            }
            return HTTPResponse(statusCode: 200, body: Data("{}".utf8))
        }

        let store = AppSessionStore(
            platformBridge: bridge,
            sessionVault: vault,
            preferencesStore: prefs,
            cacheStore: cache,
            httpClient: HTTPClient(transport: transport),
            liveRepositoryFactory: { _, _, _ in
                StaleScheduleStubRepository(profileConfirmed: false)
            }
        )

        await store.bootstrap()
        await store.signInWithCredentials(username: "2254810128", password: "secret-password", rememberMe: true)

        let context = try #require(store.sessionState.context)
        #expect(context.mode.tokens != nil)
        #expect(context.identity.studentCode == "2254810128")
        #expect(!context.profileConfirmed)
        #expect(store.isProfileConfirmationPresented)
        #expect(store.rememberedUsername == "2254810128")

        await store.toggleBiometrics(true)
        #expect(store.biometricEnabled)
        #expect(vault.isBiometricTokenLocked())

        // Sign out while biometrics is enabled: clears active session but keeps biometric unlock ready.
        await store.signOut()
        #expect(store.sessionState == .unauthenticated(lastUsername: "2254810128", biometricAvailable: true))
        #expect(try vault.loadTokens() == nil)
        #expect(try vault.loadExternalWebCredentials() == nil)
        #expect(store.biometricEnabled)
        #expect(store.canUseBiometricSignIn)
        #expect(await bridge.cancelRemindersCallCount == 1)

        // Re-sign in using Face ID / Touch ID restores both OIDC session and portal SSO credentials.
        await store.signInWithBiometrics()
        #expect(store.sessionState.isAuthenticated)
        #expect(try vault.loadExternalWebCredentials()?.username == "2254810128")

        // Turning biometrics off and signing out revokes the Keycloak refresh token and wipes the vault.
        await store.toggleBiometrics(false)
        #expect(!store.biometricEnabled)

        await store.signOut()
        #expect(store.sessionState == .unauthenticated(lastUsername: "2254810128", biometricAvailable: false))
        #expect(try vault.loadTokens() == nil)
        #expect(!store.canUseBiometricSignIn)

        let recordedPaths = await transport.requests().map(\.url.path)
        #expect(recordedPaths.contains { $0.hasSuffix("/revoke") })
        #expect(recordedPaths.contains { $0.hasSuffix("/logout") })
    }

    @Test func liveStaffLoginTransitionsToUnsupportedRoleWithoutPersistingTokens() async throws {
        let bridge = MockPlatformBridge()
        let transport = MockHTTPTransport()
        let vault = SessionVault(backend: MemoryKeychainBackend())

        let staffAccessToken = try makeUnsignedJWT(payload: [
            "sub": "staff-001",
            "preferred_username": "gv001",
            "realm_access": ["roles": ["student", "staff"]],
            "exp": Int(Date().addingTimeInterval(3600).timeIntervalSince1970),
        ])

        await transport.enqueueJSON("""
        {
          "access_token": "\(staffAccessToken)",
          "refresh_token": "staff-refresh-token",
          "token_type": "Bearer",
          "expires_in": 3600,
          "scope": "openid offline_access"
        }
        """)

        let store = AppSessionStore(
            platformBridge: bridge,
            sessionVault: vault,
            preferencesStore: makeIsolatedPreferencesStore(),
            cacheStore: makeIsolatedCacheStore(),
            httpClient: HTTPClient(transport: transport)
        )

        await store.signInWithCredentials(username: "gv001", password: "staff-password", rememberMe: false)
        #expect(store.sessionState == .unsupportedRole(roleName: "staff"))
        #expect(try vault.loadTokens() == nil)
    }

    @Test func themeLanguageAndBiometricSignInFlowsWork() async throws {
        let bridge = MockPlatformBridge()
        let transport = MockHTTPTransport()
        let vault = SessionVault(backend: MemoryKeychainBackend())
        let prefs = makeIsolatedPreferencesStore()

        let studentAccessToken = try makeUnsignedJWT(payload: [
            "sub": "acc-2254810128",
            "studentCode": "2254810128",
            "fullName": "Nguyễn Minh Khang",
            "user_source": "edu",
            "exp": Int(Date().addingTimeInterval(3600).timeIntervalSince1970),
        ])

        try vault.saveTokens(
            TokenBundle(
                accessToken: studentAccessToken,
                refreshToken: "offline-token-abc",
                expiresAt: Date().addingTimeInterval(3600),
                scope: "openid offline_access"
            )
        )
        try vault.lockActiveRefreshTokenForBiometrics()
        try vault.deleteTokens()

        await transport.enqueueJSON("""
        {
          "access_token": "\(studentAccessToken)",
          "refresh_token": "offline-token-rotated",
          "token_type": "Bearer",
          "expires_in": 3600,
          "scope": "openid offline_access"
        }
        """)

        let store = AppSessionStore(
            platformBridge: bridge,
            sessionVault: vault,
            preferencesStore: prefs,
            cacheStore: makeIsolatedCacheStore(),
            httpClient: HTTPClient(transport: transport),
            liveRepositoryFactory: { _, _, _ in StubStudentRepository() }
        )

        await store.bootstrap()
        #expect(store.canUseBiometricSignIn)

        await store.setTheme(.daylight)
        await store.setLanguage(.en)
        #expect(store.theme == .daylight)
        #expect(store.language == .en)

        await store.signInWithBiometrics()
        let context = try #require(store.sessionState.context)
        #expect(context.identity.studentCode == "2254810128")
        #expect(try vault.biometricVault.loadOfflineToken() == "offline-token-rotated")
    }

    @Test func appRouterNormalizesRoomCodesAndManagesTabStacks() {
        let router = AppRouter()

        router.openCampusRoom("Phòng thi G506")
        #expect(router.homePath == [.campusMap(focusRoom: "G506")])

        router.openCampusRoom("F100")
        #expect(router.homePath == [.campusMap(focusRoom: "G506"), .campusMap(focusRoom: "F100")])

        router.openRoute(.grades, in: .schedule)
        #expect(router.selectedTab == .schedule)
        #expect(router.schedulePath == [.grades])

        // Consecutive identical push should not duplicate top of stack.
        router.openRoute(.grades)
        #expect(router.schedulePath == [.grades])

        router.openPortal(.lms(courseID: "010100420101"))
        #expect(router.schedulePath.last == .webPortal(.lms(courseID: "010100420101")))

        router.presentSheet(.notificationInbox)
        #expect(router.presentedSheet == .notificationInbox)

        router.popToRoot()
        #expect(router.schedulePath.isEmpty)
        #expect(router.presentedSheet == nil)

        router.resetAll()
        #expect(router.selectedTab == .home)
        #expect(router.homePath.isEmpty)
    }

    @Test func homeStoreEvaluatesLiveCountdownAndSurfacesStaleBanner() async {
        let calendar = ScheduleStore.academicCalendar
        let referenceMorning = makeFixedDate(year: 2026, month: 12, day: 22, hour: 7, minute: 45, calendar: calendar)
        let repo = StubStudentRepository(referenceDate: referenceMorning, calendar: calendar)
        let homeStore = HomeStore(calendar: calendar)

        await homeStore.load(
            repository: repo,
            language: .vi,
            bellSchedule: .defaultVAU,
            now: referenceMorning
        )

        #expect(homeStore.summaryProfile?.studentCode == TestStudentFixtures.studentCode)
        #expect(homeStore.latestNotices.count == 3)
        #expect(homeStore.staleCachedAt == nil)

        if case let .ongoing(entry, _, remaining) = homeStore.liveStatus {
            #expect(entry.roomCode == "A303")
            #expect(Int(remaining) == 115 * 60)
        } else {
            Issue.record("Expected ongoing morning class at 07:45")
        }

        let beforeClass = makeFixedDate(year: 2026, month: 12, day: 22, hour: 6, minute: 30, calendar: calendar)
        homeStore.recomputeLiveStatus(at: beforeClass, bellSchedule: .defaultVAU)
        if case let .upcoming(entry, _, _) = homeStore.liveStatus {
            #expect(entry.roomCode == "A303")
        } else {
            Issue.record("Expected upcoming morning class at 06:30")
        }

        let evening = makeFixedDate(year: 2026, month: 12, day: 22, hour: 18, minute: 0, calendar: calendar)
        homeStore.recomputeLiveStatus(at: evening, bellSchedule: .defaultVAU)
        if case let .finishedForDay(lastEntry) = homeStore.liveStatus {
            #expect(lastEntry.roomCode == "G506")
        } else {
            Issue.record("Expected finishedForDay at 18:00")
        }

        let staleAt = referenceMorning.addingTimeInterval(-1800)
        let staleRepo = StaleScheduleStubRepository(referenceDate: referenceMorning, staleTimestamp: staleAt)
        await homeStore.load(
            repository: staleRepo,
            language: .vi,
            bellSchedule: .defaultVAU,
            now: referenceMorning
        )
        #expect(homeStore.staleCachedAt == staleAt)

        #expect(
            LiveClassCountdownCard.formattedCountdown(remainingSeconds: 1500, isOngoing: true, language: .en)
                == "25 min left"
        )
        #expect(
            LiveClassCountdownCard.formattedCountdown(remainingSeconds: 5400, isOngoing: false, language: .vi)
                == "1h 30m"
        )
        let ongoingProgress = LiveClassCountdownCard.progressFraction(
            for: LiveClassStatus.evaluate(
                entries: TestStudentFixtures.scheduleEntries(around: referenceMorning),
                at: referenceMorning,
                schedule: .defaultVAU,
                calendar: calendar
            ),
            bellSchedule: .defaultVAU,
            calendar: calendar
        )
        #expect(ongoingProgress != nil)
        if let ongoingProgress {
            #expect(ongoingProgress > 0.20 && ongoingProgress < 0.35)
        }
    }

    @Test func scheduleStoreWeekMonthSelectionAndSmartReminderSync() async {
        let calendar = ScheduleStore.academicCalendar
        let reference = makeFixedDate(year: 2026, month: 12, day: 22, hour: 6, minute: 0, calendar: calendar)
        let repo = StubStudentRepository(referenceDate: reference, calendar: calendar)
        let bridge = MockPlatformBridge()
        let scheduleStore = ScheduleStore(referenceDate: reference, calendar: calendar)

        await scheduleStore.loadInitial(
            repository: repo,
            language: .vi,
            bellSchedule: .defaultVAU,
            remindersEnabled: true,
            leadMinutes: 30,
            platformBridge: bridge,
            now: reference
        )

        #expect(scheduleStore.semesters.count == TestStudentFixtures.semesters.count)
        #expect(scheduleStore.selectedSemester?.isActive == true)
        #expect(scheduleStore.entries(on: reference).count == 2)

        let week = scheduleStore.weekDays(containing: reference)
        #expect(week.count == 7)
        #expect(calendar.component(.weekday, from: week[0]) == 2)
        #expect(calendar.component(.weekday, from: week[6]) == 1)

        let monthCells = scheduleStore.monthGridDays(for: reference)
        #expect(monthCells.count % 7 == 0)
        #expect(monthCells.compactMap { $0 }.count == 31)

        let examDay = calendar.date(byAdding: .day, value: 4, to: calendar.startOfDay(for: reference))!
        let indicators = scheduleStore.dayIndicators(for: examDay)
        #expect(!indicators.hasLesson)
        #expect(indicators.hasExam)

        let initialReminders = await bridge.listScheduledStudyReminders()
        #expect(!initialReminders.isEmpty)
        #expect(initialReminders.allSatisfy { $0.leadMinutes == 30 && $0.triggerDate > reference })
        #expect(scheduleStore.scheduledRemindersCount == initialReminders.count)

        await scheduleStore.syncReminders(
            enabled: true,
            leadMinutes: 15,
            bellSchedule: .defaultVAU,
            platformBridge: bridge,
            now: reference
        )
        let updatedReminders = await bridge.listScheduledStudyReminders()
        #expect(updatedReminders.allSatisfy { $0.leadMinutes == 15 })

        await scheduleStore.syncReminders(
            enabled: false,
            leadMinutes: 15,
            bellSchedule: .defaultVAU,
            platformBridge: bridge,
            now: reference
        )
        #expect(scheduleStore.scheduledRemindersCount == 0)
        #expect(await bridge.listScheduledStudyReminders().isEmpty)

        await scheduleStore.setViewMode(
            .month,
            repository: repo,
            language: .vi,
            bellSchedule: .defaultVAU,
            remindersEnabled: false,
            leadMinutes: 15,
            platformBridge: bridge,
            now: reference
        )
        #expect(scheduleStore.viewMode == .month)

        let previousMonth = scheduleStore.displayedMonth
        await scheduleStore.shiftMonth(
            by: 1,
            repository: repo,
            language: .vi,
            bellSchedule: .defaultVAU,
            remindersEnabled: false,
            leadMinutes: 15,
            platformBridge: bridge,
            now: reference
        )
        #expect(scheduleStore.displayedMonth > previousMonth)
    }

    @Test func olderWeekCannotOverwriteTheNewerPageOrAReset() async {
        let calendar = ScheduleStore.academicCalendar
        let first = makeFixedDate(year: 2026, month: 12, day: 7, hour: 8, minute: 0, calendar: calendar)
        let next = calendar.date(byAdding: .day, value: 7, to: first)!
        let bridge = MockPlatformBridge()
        for reset in [false, true] {
            let store = ScheduleStore(referenceDate: first, calendar: calendar)
            let started = AsyncStream<Void>.makeStream()
            let resume = AsyncStream<Void>.makeStream()
            let slow = PartialFailureRepository(base: StubStudentRepository(referenceDate: first, calendar: calendar),
                                                beforeLessons: {
                started.continuation.finish()
                for await _ in resume.stream {}
            })
            let older = Task {
                await store.reloadSchedule(repository: slow, language: .vi, bellSchedule: .defaultVAU,
                                           remindersEnabled: false, leadMinutes: 15, platformBridge: bridge)
            }
            for await _ in started.stream {}
            if reset {
                store.reset(referenceDate: next)
            } else {
                let fresh = StubStudentRepository(referenceDate: next, calendar: calendar)
                await store.shiftWeek(by: 1, repository: fresh, language: .vi, bellSchedule: .defaultVAU,
                                      remindersEnabled: false, leadMinutes: 15, platformBridge: bridge)
            }
            resume.continuation.finish()
            await older.value
            #expect(store.entries(on: first).isEmpty)
            #expect(store.entries(on: next).count == (reset ? 0 : 2))
            #expect(!store.isLoading && !store.isRefreshing)
        }
    }

    @Test func homeAndScheduleStoresKeepSuccessfulDataWhenSiblingCallsFail() async {
        let calendar = ScheduleStore.academicCalendar
        let reference = makeFixedDate(year: 2026, month: 12, day: 22, hour: 7, minute: 45, calendar: calendar)
        let base = StubStudentRepository(referenceDate: reference, calendar: calendar)

        let homeStore = HomeStore(calendar: calendar)
        let partialHomeRepo = PartialFailureRepository(base: base, failExams: true, failNews: true)
        await homeStore.load(repository: partialHomeRepo, language: .vi, now: reference)

        #expect(homeStore.errorMessage == nil)
        #expect(homeStore.summaryProfile?.studentCode == TestStudentFixtures.studentCode)
        #expect(!homeStore.scheduleEntries.isEmpty)
        #expect(homeStore.scheduleEntries.allSatisfy { !$0.kind.isExam })

        // Subsequent partial reload where lessons fail must retain previously loaded lessons while merging exams.
        let examsOnlyRepo = PartialFailureRepository(base: base, failProfile: true, failLessons: true)
        await homeStore.load(repository: examsOnlyRepo, language: .vi, now: reference, isRefresh: true)

        #expect(homeStore.errorMessage == nil)
        #expect(homeStore.summaryProfile?.studentCode == TestStudentFixtures.studentCode)
        #expect(homeStore.scheduleEntries.contains { !$0.kind.isExam })
        #expect(homeStore.scheduleEntries.contains { $0.kind.isExam })
        #expect(homeStore.latestNotices.count == 3)

        let bridge = MockPlatformBridge()
        let scheduleStore = ScheduleStore(referenceDate: reference, calendar: calendar)
        let lessonsOnlyScheduleRepo = PartialFailureRepository(base: base, failExams: true)
        await scheduleStore.loadInitial(
            repository: lessonsOnlyScheduleRepo,
            language: .vi,
            bellSchedule: .defaultVAU,
            remindersEnabled: false,
            leadMinutes: 30,
            platformBridge: bridge,
            now: reference
        )

        #expect(scheduleStore.errorMessage == nil)
        #expect(!scheduleStore.entries.isEmpty)
        #expect(scheduleStore.entries.allSatisfy { !$0.kind.isExam })

        let examsOnlyScheduleRepo = PartialFailureRepository(base: base, failLessons: true)
        await scheduleStore.reloadSchedule(
            repository: examsOnlyScheduleRepo,
            language: .vi,
            bellSchedule: .defaultVAU,
            remindersEnabled: false,
            leadMinutes: 30,
            platformBridge: bridge,
            isRefresh: true,
            now: reference
        )

        #expect(scheduleStore.errorMessage == nil)
        #expect(scheduleStore.entries.contains { !$0.kind.isExam })
        #expect(scheduleStore.entries.contains { $0.kind.isExam })
    }
}
