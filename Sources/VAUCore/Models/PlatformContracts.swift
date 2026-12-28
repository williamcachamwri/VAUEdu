import Foundation

public enum AppLanguage: String, Codable, Hashable, Sendable, CaseIterable {
    case vi
    case en

    public var displayName: String {
        switch self {
        case .vi: "Tiếng Việt"
        case .en: "English"
        }
    }

    public var isEnglish: Bool {
        self == .en
    }
}

public enum AppThemePreference: String, Codable, Hashable, Sendable, CaseIterable {
    case system
    case obsidian
    case daylight
}

public enum AppTab: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case home
    case schedule
    case personal

    public var id: String { rawValue }
}

public enum SettingsDestination: String, Codable, Hashable, Sendable {
    case reminders
    case bellSchedule
    case about
    case faq
    case guide
}

public enum WebPortalDestination: Codable, Hashable, Sendable {
    case lms(courseID: String?)
    case trainingDays
    case examPortal
    case support
    case voice
    case profileConfirmation
    case admissionOnboarding(encryptedCode: String)
    case degreeLookup
    case studentServices
    case handbook
    case vrTour
    case keycloakPasswordReset
    case external(title: String, url: URL)

    public var requiresKeycloakAutoLogin: Bool {
        switch self {
        case .lms, .trainingDays, .examPortal, .support, .voice, .profileConfirmation, .admissionOnboarding:
            true
        case .degreeLookup, .studentServices, .handbook, .vrTour, .keycloakPasswordReset, .external:
            false
        }
    }

    public func resolvedURL(using environment: AppEnvironment = .production) -> URL? {
        switch self {
        case let .lms(courseID):
            if let courseID, let url = environment.lmsCourseURL(courseSectionID: courseID) {
                return url
            }
            return environment.lmsLoginURL
        case .trainingDays:
            return environment.trainingDaysPortalURL
        case .examPortal:
            return environment.examPortalBaseURL.appending(path: "dashboard")
        case .support:
            return environment.supportBaseURL
        case .voice:
            return environment.voiceFeedbackURL
        case .profileConfirmation:
            return environment.personalProfileWebURL
        case let .admissionOnboarding(encryptedCode):
            return environment.admissionOnboardingURL(encryptedCode: encryptedCode)
        case .degreeLookup:
            return environment.degreeLookupURL
        case .studentServices:
            return environment.studentServicesURL
        case .handbook:
            return environment.handbookURL
        case .vrTour:
            return environment.vrTourURL
        case .keycloakPasswordReset:
            return environment.keycloakResetPasswordURL
        case let .external(_, url):
            return url
        }
    }
}

public enum AppRoute: Codable, Hashable, Sendable {
    case grades
    case semesterGrades(semesterID: String)
    case gpaWhatIf
    case attendance
    case disciplineResults
    case surveys
    case tuition
    case courseRegistration
    case semesterProgressSchedule
    case news
    case newsDetail(articleID: String)
    case notificationInbox
    case library
    case libraryBookDetail(bookID: String)
    case libraryReader(bookID: String)
    case campusMap(focusRoom: String?)
    case fullProfile
    case admissionsDirectory
    case settingsDetail(SettingsDestination)
    case webPortal(WebPortalDestination)
}

public struct CacheEnvelope<Value: Codable & Sendable>: Codable, Sendable {
    public let value: Value
    public let cachedAt: Date
    public let isStale: Bool
    public let sourceNote: String?

    public init(
        value: Value,
        cachedAt: Date = Date(),
        isStale: Bool = false,
        sourceNote: String? = nil
    ) {
        self.value = value
        self.cachedAt = cachedAt
        self.isStale = isStale
        self.sourceNote = sourceNote
    }

    public static func fresh(_ value: Value, at date: Date = Date()) -> CacheEnvelope<Value> {
        CacheEnvelope(value: value, cachedAt: date, isStale: false)
    }

    public static func cached(
        _ value: Value,
        cachedAt: Date,
        note: String? = nil
    ) -> CacheEnvelope<Value> {
        CacheEnvelope(value: value, cachedAt: cachedAt, isStale: true, sourceNote: note)
    }
}

extension CacheEnvelope: Equatable where Value: Equatable {}
extension CacheEnvelope: Hashable where Value: Hashable {}

public struct SilentOIDCLoginResult: Equatable, Sendable {
    public let authorizationCode: String
    public let state: String

    public init(authorizationCode: String, state: String) {
        self.authorizationCode = authorizationCode
        self.state = state
    }
}

public struct DeviceSecurityReport: Codable, Hashable, Sendable {
    public let findings: [SecurityFinding]
    public let isStrictBlockingEnabled: Bool

    public init(findings: [SecurityFinding] = [], isStrictBlockingEnabled: Bool = false) {
        self.findings = findings
        self.isStrictBlockingEnabled = isStrictBlockingEnabled
    }

    public var isClean: Bool {
        findings.isEmpty
    }

    public var shouldBlock: Bool {
        isStrictBlockingEnabled && findings.contains { $0.severity == .blocking }
    }
}

public enum HapticFeedbackStyle: String, Codable, Hashable, Sendable {
    case selection
    case lightImpact
    case mediumImpact
    case success
    case warning
    case error
}

public protocol StudentDataRepository: Sendable {
    var tuitionBilling: (any TuitionBillingService)? { get }
    func fetchSummaryProfile() async throws -> CacheEnvelope<StudentSummaryProfile>
    func fetchFullProfile() async throws -> CacheEnvelope<StudentFullProfile>
    func fetchAvatarData() async throws -> Data?
    func fetchProfileConfirmationStatus() async throws -> ProfileConfirmationStatus

    func fetchSemesters() async throws -> CacheEnvelope<[SemesterInfo]>
    func fetchWeeklySchedule(
        date: Date,
        isMonthly: Bool,
        language: AppLanguage
    ) async throws -> CacheEnvelope<[ScheduleEntry]>
    func fetchSemesterSchedule(semesterID: Int) async throws -> CacheEnvelope<[ScheduleEntry]>
    func fetchExamSchedule() async throws -> CacheEnvelope<[ScheduleEntry]>

    func fetchAcademicTranscript() async throws -> CacheEnvelope<AcademicTranscript>

    func fetchAttendanceHistory() async throws -> CacheEnvelope<AttendanceHistory>
    func fetchAttendanceAuditLog(recordID: String) async throws -> [AttendanceAuditEntry]
    func submitAttendanceComplaint(
        recordID: String,
        content: String
    ) async throws -> AttendanceComplaint

    func fetchTuitionOverview(
        studentCode: String,
        semesterID: Int
    ) async throws -> CacheEnvelope<TuitionOverview>
    func updateTuitionExtensions(
        studentCode: String,
        items: [TuitionExtensionUpdateItem]
    ) async throws -> TuitionExtensionUpdateResult

    func fetchNewsCategories() async throws -> [NewsCategory]
    func fetchNewsPage(
        pageNumber: Int,
        pageSize: Int,
        categoryID: String?,
        search: String?
    ) async throws -> CacheEnvelope<NewsPage>
    func fetchNewsDetail(articleID: String) async throws -> CacheEnvelope<NewsArticleDetail>

    func fetchLibraryBooks(
        page: Int,
        pageSize: Int,
        search: String?
    ) async throws -> CacheEnvelope<LibraryPage>
    func fetchLibraryTOC(
        bookID: String
    ) async throws -> (source: LibraryTOCSource, items: [LibraryTOCItem])
    func startLibraryReadSession(bookID: String) async throws -> LibraryReadSession
    func fetchLibraryPDFData(bookID: String, session: LibraryReadSession) async throws -> Data
    func endLibraryReadSession(
        bookID: String,
        sessionID: String,
        durationSeconds: Int
    ) async throws -> Bool

    func verifyAdmissionEligibility(encryptedStudentCode: String) async throws -> Bool

    func fetchSurveys(status: SurveyListStatus) async throws -> [SurveySummary]
    func fetchSurveyDetail(id: Int, scopeID: Int?) async throws -> SurveyDetail
    func saveSurveyDraft(id: Int, scopeID: Int?, answers: [SurveyAnswerInput]) async throws
    func submitSurvey(id: Int, scopeID: Int?, answers: [SurveyAnswerInput]) async throws
}

public extension StudentDataRepository {
    var tuitionBilling: (any TuitionBillingService)? { nil }
    func warmLibrarySession() async {}

    func fetchSurveys(status: SurveyListStatus) async throws -> [SurveySummary] {
        []
    }

    func fetchSurveyDetail(id: Int, scopeID: Int?) async throws -> SurveyDetail {
        throw AuthError.sessionExpired("Survey endpoint unavailable")
    }

    func saveSurveyDraft(id: Int, scopeID: Int?, answers: [SurveyAnswerInput]) async throws {
        throw AuthError.sessionExpired("Survey endpoint unavailable")
    }

    func submitSurvey(id: Int, scopeID: Int?, answers: [SurveyAnswerInput]) async throws {
        throw AuthError.sessionExpired("Survey endpoint unavailable")
    }

    func cachedLibraryPDFURL(bookID: String) async -> URL? {
        nil
    }

    func fetchLibraryPDFFile(
        bookID: String,
        session: LibraryReadSession,
        onProgress: (@Sendable (LibraryDownloadProgress) -> Void)?
    ) async throws -> URL {
        let data = try await fetchLibraryPDFData(bookID: bookID, session: session)
        onProgress?(LibraryDownloadProgress(bytesReceived: Int64(data.count), expectedBytes: Int64(data.count)))
        let tempDir = URL(filePath: NSTemporaryDirectory(), directoryHint: .isDirectory)
            .appending(path: "vau-pdf-fallback", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let safeName = bookID
            .unicodeScalars
            .map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }
            .joined()
        let fileURL = tempDir.appending(path: "\(safeName.isEmpty ? UUID().uuidString : safeName).pdf")
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }
}

public enum ExamPortalInitialTab: String, Codable, Hashable, Sendable {
    case schedule
    case register
    case results
}

public enum ExamPortalReminderKind: String, Codable, Hashable, Sendable {
    case upcomingExam
    case registrationOpened
    case newRegistrationOpen
    case registrationApproved
    case registrationRejected
    case eligibilityApproved
    case eligibilityBlocked
}

public struct LocalExamPortalReminder: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let kind: ExamPortalReminderKind
    public let courseSectionName: String
    public let examPeriodName: String
    public let roomName: String?
    public let computerName: String?
    public let detail: String?
    public let eventDate: Date
    public let triggerDate: Date
    public let leadMinutes: Int

    public init(
        id: String,
        kind: ExamPortalReminderKind,
        courseSectionName: String,
        examPeriodName: String,
        roomName: String? = nil,
        computerName: String? = nil,
        detail: String? = nil,
        eventDate: Date,
        triggerDate: Date,
        leadMinutes: Int = 0
    ) {
        self.id = id
        self.kind = kind
        self.courseSectionName = courseSectionName
        self.examPeriodName = examPeriodName
        self.roomName = roomName
        self.computerName = computerName
        self.detail = detail
        self.eventDate = eventDate
        self.triggerDate = triggerDate
        self.leadMinutes = leadMinutes
    }
}

/// Typed deep-link target stored in `UNNotificationContent.userInfo` so tapping ANY local
/// notification routes directly to its matching screen, tab, date, or course.
public enum NotificationNavigationTarget: Codable, Hashable, Sendable {
    case schedule(date: Date?)
    case lms(courseIdentifier: String?, preferTasksTab: Bool)
    case examPortal(tab: ExamPortalInitialTab)
    case news(articleID: String?)
    case tuition

    public enum Key {
        public static let kind = "vau_nav_kind"
        public static let dateTimestamp = "vau_nav_date_ts"
        public static let courseIdentifier = "vau_nav_course_id"
        public static let lmsTasksTab = "vau_nav_lms_tasks"
        public static let examTab = "vau_nav_exam_tab"
        public static let articleID = "vau_nav_article_id"
    }

    public func userInfoDictionary() -> [String: Any] {
        switch self {
        case let .schedule(date):
            var dict: [String: Any] = [Key.kind: "schedule"]
            if let date {
                dict[Key.dateTimestamp] = date.timeIntervalSince1970
            }
            return dict
        case let .lms(courseIdentifier, preferTasksTab):
            var dict: [String: Any] = [
                Key.kind: "lms",
                Key.lmsTasksTab: preferTasksTab,
            ]
            if let courseIdentifier, !courseIdentifier.isEmpty {
                dict[Key.courseIdentifier] = courseIdentifier
            }
            return dict
        case let .examPortal(tab):
            return [
                Key.kind: "exam_portal",
                Key.examTab: tab.rawValue,
            ]
        case let .news(articleID):
            var dict: [String: Any] = [Key.kind: "news"]
            if let articleID, !articleID.isEmpty {
                dict[Key.articleID] = articleID
            }
            return dict
        case .tuition:
            return [Key.kind: "tuition"]
        }
    }

    public init?(userInfo: [AnyHashable: Any]) {
        if let kind = userInfo[Key.kind] as? String {
            switch kind {
            case "schedule":
                let date = (userInfo[Key.dateTimestamp] as? Double).map(Date.init(timeIntervalSince1970:))
                self = .schedule(date: date)
                return
            case "lms":
                let courseID = (userInfo[Key.courseIdentifier] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let preferTasks = userInfo[Key.lmsTasksTab] as? Bool ?? true
                self = .lms(courseIdentifier: (courseID?.isEmpty == false) ? courseID : nil, preferTasksTab: preferTasks)
                return
            case "exam_portal":
                let tab = (userInfo[Key.examTab] as? String).flatMap(ExamPortalInitialTab.init(rawValue:)) ?? .schedule
                self = .examPortal(tab: tab)
                return
            case "news":
                let articleID = (userInfo[Key.articleID] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                self = .news(articleID: (articleID?.isEmpty == false) ? articleID : nil)
                return
            case "tuition":
                self = .tuition
                return
            default:
                break
            }
        }

        // Backward-compatible fallback for notifications scheduled before vau_nav_kind existed.
        if userInfo["lms_deadline_id"] != nil {
            let courseID = (userInfo[Key.courseIdentifier] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            self = .lms(courseIdentifier: (courseID?.isEmpty == false) ? courseID : nil, preferTasksTab: true)
            return
        }
        if let classTS = userInfo["class_start_timestamp"] as? Double {
            self = .schedule(date: Date(timeIntervalSince1970: classTS))
            return
        }
        if userInfo["schedule_entry_id"] != nil {
            self = .schedule(date: nil)
            return
        }
        return nil
    }
}

public protocol PlatformBridge: Sendable {
    func performSilentOIDCLogin(
        transaction: OIDCAuthorizationTransaction,
        username: String,
        password: String
    ) async throws -> SilentOIDCLoginResult

    func isBiometricAuthenticationAvailable() async -> Bool
    func biometricKind() async -> BiometricKind
    func authenticateBiometrically(reason: String) async throws -> Bool

    func generateQRCodePNGData(payload: String, pixelSize: Int) async -> Data?

    func syncStudyReminders(_ reminders: [LocalStudyReminder]) async throws
    func listScheduledStudyReminders() async -> [LocalStudyReminder]
    func cancelAllStudyReminders() async

    func syncLMSDeadlineReminders(_ reminders: [LocalLMSDeadlineReminder]) async throws
    func postImmediateLMSNotifications(_ alerts: [LocalLMSDeadlineReminder]) async throws
    func listScheduledLMSDeadlineReminders() async -> [LocalLMSDeadlineReminder]
    func cancelAllLMSDeadlineReminders() async

    func syncExamPortalReminders(_ reminders: [LocalExamPortalReminder]) async throws
    func postImmediateExamPortalNotifications(_ alerts: [LocalExamPortalReminder]) async throws
    func cancelAllExamPortalReminders() async

    func openExternalURL(_ url: URL) async -> Bool
    func openAppleMapsDirections(
        destinationName: String,
        address: String,
        latitude: Double,
        longitude: Double
    ) async -> Bool

    func inspectDeviceSecurity(strictMode: Bool) async -> DeviceSecurityReport

    func loadAdmissionEncryptionKey() async -> String?
    func saveAdmissionEncryptionKey(_ base64Key: String) async throws

    func copyToClipboard(_ text: String) async
    func triggerHaptic(_ style: HapticFeedbackStyle) async
    func setScreenBrightnessBoost(enabled: Bool) async
    func acquireLibraryWebCookieHeader(forceRefresh: Bool) async throws -> String?
    func warmLibraryWebSession() async
    func clearLibraryWebSession() async
    func acquirePortalCookieHeader(for scope: NativePortalScope, forceRefresh: Bool) async throws -> String?
    func clearAllPortalWebSessions() async

    var appVersionString: String { get }
    var appBuildNumber: String { get }
}

public extension PlatformBridge {
    func biometricKind() async -> BiometricKind {
        await isBiometricAuthenticationAvailable() ? .faceID : .none
    }
    func syncLMSDeadlineReminders(_ reminders: [LocalLMSDeadlineReminder]) async throws {}
    func postImmediateLMSNotifications(_ alerts: [LocalLMSDeadlineReminder]) async throws {}
    func listScheduledLMSDeadlineReminders() async -> [LocalLMSDeadlineReminder] { [] }
    func cancelAllLMSDeadlineReminders() async {}
    func syncExamPortalReminders(_ reminders: [LocalExamPortalReminder]) async throws {}
    func postImmediateExamPortalNotifications(_ alerts: [LocalExamPortalReminder]) async throws {}
    func cancelAllExamPortalReminders() async {}
    func acquireLibraryWebCookieHeader(forceRefresh: Bool) async throws -> String? { nil }
    func warmLibraryWebSession() async {}
    func clearLibraryWebSession() async {}
    func acquirePortalCookieHeader(for scope: NativePortalScope, forceRefresh: Bool) async throws -> String? { nil }
    func clearAllPortalWebSessions() async {}
}
