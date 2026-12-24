import Foundation

// MARK: - Session Credentials

public struct LMSSessionCredentials: Codable, Hashable, Sendable {
    public let wsToken: String
    public let cookieHeader: String?
    public let sesskey: String?
    public let userID: Int?

    public init(
        wsToken: String,
        cookieHeader: String? = nil,
        sesskey: String? = nil,
        userID: Int? = nil
    ) {
        self.wsToken = wsToken
        self.cookieHeader = cookieHeader
        self.sesskey = sesskey
        self.userID = userID
    }

    public func encodedHeaderPayload() -> String {
        guard let data = try? JSONEncoder().encode(self),
              let text = String(data: data, encoding: .utf8)
        else {
            return wsToken
        }
        return text
    }

    public static func decode(from raw: String) -> LMSSessionCredentials? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("{"),
           let data = trimmed.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(LMSSessionCredentials.self, from: data),
           !decoded.wsToken.isEmpty
        {
            return decoded
        }
        return LMSSessionCredentials(wsToken: trimmed)
    }
}

// MARK: - Site & Core Entities

public struct LMSSiteInfo: Codable, Hashable, Sendable {
    public let siteName: String
    public let userID: Int
    public let username: String
    public let fullName: String
    public let moodleRelease: String?
    public let maxUploadBytes: Int

    public init(
        siteName: String = "VAU LMS",
        userID: Int = 0,
        username: String = "",
        fullName: String = "",
        moodleRelease: String? = nil,
        maxUploadBytes: Int = 52_428_800
    ) {
        self.siteName = siteName
        self.userID = userID
        self.username = username
        self.fullName = fullName
        self.moodleRelease = moodleRelease
        self.maxUploadBytes = maxUploadBytes
    }
}

public struct LMSCourse: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let idNumber: String?
    public let shortName: String
    public let fullName: String
    public let categoryName: String?
    public let courseImageURL: URL?
    public let viewURL: URL?
    public let startDate: Date?
    public let endDate: Date?
    public let moodleProgress: Double?
    public let hasMoodleProgress: Bool
    public let isCompleted: Bool
    public let isFavourite: Bool
    public let isHidden: Bool
    public let assignmentTotal: Int
    public let assignmentSubmitted: Int
    public let assignmentSubmittedLate: Int
    public let assignmentGraded: Int
    public let quizTotal: Int
    public let quizFinished: Int
    public let gradeText: String?

    public init(
        id: Int,
        idNumber: String? = nil,
        shortName: String,
        fullName: String,
        categoryName: String? = nil,
        courseImageURL: URL? = nil,
        viewURL: URL? = nil,
        startDate: Date? = nil,
        endDate: Date? = nil,
        moodleProgress: Double? = nil,
        hasMoodleProgress: Bool = false,
        isCompleted: Bool = false,
        isFavourite: Bool = false,
        isHidden: Bool = false,
        assignmentTotal: Int = 0,
        assignmentSubmitted: Int = 0,
        assignmentSubmittedLate: Int = 0,
        assignmentGraded: Int = 0,
        quizTotal: Int = 0,
        quizFinished: Int = 0,
        gradeText: String? = nil
    ) {
        self.id = id
        self.idNumber = idNumber
        self.shortName = shortName
        self.fullName = fullName
        self.categoryName = categoryName
        self.courseImageURL = courseImageURL
        self.viewURL = viewURL
        self.startDate = startDate
        self.endDate = endDate
        self.moodleProgress = moodleProgress
        self.hasMoodleProgress = hasMoodleProgress
        self.isCompleted = isCompleted
        self.isFavourite = isFavourite
        self.isHidden = isHidden
        self.assignmentTotal = assignmentTotal
        self.assignmentSubmitted = assignmentSubmitted
        self.assignmentSubmittedLate = assignmentSubmittedLate
        self.assignmentGraded = assignmentGraded
        self.quizTotal = quizTotal
        self.quizFinished = quizFinished
        self.gradeText = gradeText
    }

    public func withMetrics(
        assignmentTotal: Int,
        assignmentSubmitted: Int,
        assignmentSubmittedLate: Int = 0,
        assignmentGraded: Int,
        quizTotal: Int,
        quizFinished: Int,
        gradeText: String?
    ) -> LMSCourse {
        LMSCourse(
            id: id,
            idNumber: idNumber,
            shortName: shortName,
            fullName: fullName,
            categoryName: categoryName,
            courseImageURL: courseImageURL,
            viewURL: viewURL,
            startDate: startDate,
            endDate: endDate,
            moodleProgress: moodleProgress,
            hasMoodleProgress: hasMoodleProgress,
            isCompleted: isCompleted,
            isFavourite: isFavourite,
            isHidden: isHidden,
            assignmentTotal: assignmentTotal,
            assignmentSubmitted: assignmentSubmitted,
            assignmentSubmittedLate: assignmentSubmittedLate,
            assignmentGraded: assignmentGraded,
            quizTotal: quizTotal,
            quizFinished: quizFinished,
            gradeText: gradeText ?? self.gradeText
        )
    }

    public func withFavourite(_ favourite: Bool) -> LMSCourse {
        LMSCourse(
            id: id,
            idNumber: idNumber,
            shortName: shortName,
            fullName: fullName,
            categoryName: categoryName,
            courseImageURL: courseImageURL,
            viewURL: viewURL,
            startDate: startDate,
            endDate: endDate,
            moodleProgress: moodleProgress,
            hasMoodleProgress: hasMoodleProgress,
            isCompleted: isCompleted,
            isFavourite: favourite,
            isHidden: isHidden,
            assignmentTotal: assignmentTotal,
            assignmentSubmitted: assignmentSubmitted,
            assignmentSubmittedLate: assignmentSubmittedLate,
            assignmentGraded: assignmentGraded,
            quizTotal: quizTotal,
            quizFinished: quizFinished,
            gradeText: gradeText
        )
    }

    public var assignmentSubmittedOnTime: Int {
        max(0, assignmentSubmitted - assignmentSubmittedLate)
    }

    /// Extracts the 12-digit VAU course section code such as `"010151100416"`.
    public var courseCode: String? {
        if let match = fullName.firstMatch(of: #/\[(\d{8,16})\]/#) {
            return String(match.output.1)
        }
        if let match = shortName.firstMatch(of: #/_(\d{8,16})$/#) {
            return String(match.output.1)
        }
        return idNumber?.isEmpty == false ? idNumber : nil
    }

    /// Human-readable subject title stripped of bracketed codes, class codes, and term suffixes.
    public var cleanTitle: String {
        var text = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacing(#/^\[\d+\]\s*[-–]\s*/#, with: "")
        text = text.replacing(#/\s*\(HK\d[-–]\d{4}\)\s*$/#, with: "")
        text = text.replacing(#/\s*[-–]\s*\d{2}[A-Z]{2,5}\d{2,4}(?:\s*;\s*\d{2}[A-Z]{2,5}\d{2,4})*\s*$/#, with: "")
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? fullName : cleaned
    }

    /// Compact semester tag such as `"HK2 26-27"` or `"HK1 26-27"`.
    public var semesterTag: String? {
        if let match = fullName.firstMatch(of: #/\(HK(\d)[-–](\d{2})(\d{2})\)/#) {
            return "HK\(match.output.1) \(match.output.2)-\(match.output.3)"
        }
        if let cat = categoryName,
           let match = cat.firstMatch(of: #/HK\s*(\d)\s*\(\d{2}(\d{2})[-–]\d{2}(\d{2})\)/#)
        {
            return "HK\(match.output.1) \(match.output.2)-\(match.output.3)"
        }
        if let match = shortName.firstMatch(of: #/^(\d{2})(\d{2})HK(\d)_/#) {
            return "HK\(match.output.3) \(match.output.1)-\(match.output.2)"
        }
        return nil
    }

    /// Sortable integer key for semesters (`26272` > `26271`).
    public var semesterSortRank: Int {
        if let match = fullName.firstMatch(of: #/\(HK(\d)[-–](\d{4})\)/#),
           let yr = Int(match.output.2),
           let hk = Int(match.output.1)
        {
            return yr * 10 + hk
        }
        if let match = shortName.firstMatch(of: #/^(\d{4})HK(\d)_/#),
           let yr = Int(match.output.1),
           let hk = Int(match.output.2)
        {
            return yr * 10 + hk
        }
        return 0
    }

    /// Class section tag such as `"26IT202"` or `"26FT003"`.
    public var classSectionTag: String? {
        if let match = fullName.firstMatch(of: #/[-–]\s*(\d{2}[A-Z]{2,5}\d{2,4}(?:\s*;\s*\d{2}[A-Z]{2,5}\d{2,4})*)\s*\(/#) {
            return String(match.output.1)
        }
        return nil
    }

    /// Faculty name parsed from `"[HK 2 (2026-2027)] - Khoa Công nghệ thông tin"`.
    public var facultyLabel: String? {
        guard let cat = categoryName?.trimmingCharacters(in: .whitespacesAndNewlines), !cat.isEmpty else {
            return nil
        }
        let cleaned = cat.replacing(#/^\[[^\]]+\]\s*[-–]\s*/#, with: "")
        return cleaned.isEmpty ? cat : cleaned
    }

    public var totalAssessments: Int {
        assignmentTotal + quizTotal
    }

    public var completedAssessments: Int {
        assignmentSubmitted + quizFinished
    }

    public var pendingAssessments: Int {
        max(0, totalAssessments - completedAssessments)
    }

    public var progressFraction: Double {
        if hasMoodleProgress, let moodleProgress, moodleProgress > 0 {
            return min(max(moodleProgress / 100.0, 0), 1)
        }
        if totalAssessments > 0 {
            return min(max(Double(completedAssessments) / Double(totalAssessments), 0), 1)
        }
        return isCompleted ? 1.0 : 0.0
    }

    public var hasTrackableProgress: Bool {
        totalAssessments > 0 || (hasMoodleProgress && (moodleProgress ?? 0) > 0) || isCompleted
    }

    /// Matches schedule deep-links whether keyed by Moodle ID, `idnumber`, or 12-digit course section code.
    public func matches(identifier raw: String) -> Bool {
        let needle = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return false }
        if String(id) == needle { return true }
        if idNumber?.lowercased() == needle { return true }
        if courseCode?.lowercased() == needle { return true }
        if shortName.lowercased().contains(needle) { return true }
        if fullName.lowercased().contains(needle) { return true }
        return false
    }
}

// MARK: - Files & Modules

public struct LMSFileItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let fileName: String
    public let mimeType: String?
    public let fileSize: Int?
    public let fileURL: URL
    public let modifiedAt: Date?

    public init(
        id: String? = nil,
        fileName: String,
        mimeType: String? = nil,
        fileSize: Int? = nil,
        fileURL: URL,
        modifiedAt: Date? = nil
    ) {
        self.id = id ?? fileURL.absoluteString
        self.fileName = fileName
        self.mimeType = mimeType
        self.fileSize = fileSize
        self.fileURL = fileURL
        self.modifiedAt = modifiedAt
    }

    public var isPDF: Bool {
        if mimeType?.lowercased().contains("pdf") == true { return true }
        return fileName.lowercased().hasSuffix(".pdf")
    }

    public var formattedSize: String? {
        guard let fileSize, fileSize > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file)
    }

    public var symbolName: String {
        let lower = fileName.lowercased()
        if isPDF { return "doc.richtext" }
        if lower.hasSuffix(".doc") || lower.hasSuffix(".docx") { return "doc.text" }
        if lower.hasSuffix(".ppt") || lower.hasSuffix(".pptx") { return "rectangle.on.rectangle.angled" }
        if lower.hasSuffix(".xls") || lower.hasSuffix(".xlsx") { return "tablecells" }
        if lower.hasSuffix(".zip") || lower.hasSuffix(".rar") { return "doc.zipper" }
        if lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") { return "photo" }
        return "doc"
    }
}

public struct LMSCourseModule: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let instance: Int
    public let modName: String
    public let name: String
    public let descriptionHTML: String?
    public let webURL: URL?
    public let externalURL: URL?
    public let completionTracking: Int
    public let completionState: Int
    public let files: [LMSFileItem]

    public init(
        id: Int,
        instance: Int,
        modName: String,
        name: String,
        descriptionHTML: String? = nil,
        webURL: URL? = nil,
        externalURL: URL? = nil,
        completionTracking: Int = 0,
        completionState: Int = 0,
        files: [LMSFileItem] = []
    ) {
        self.id = id
        self.instance = instance
        self.modName = modName
        self.name = name
        self.descriptionHTML = descriptionHTML
        self.webURL = webURL
        self.externalURL = externalURL
        self.completionTracking = completionTracking
        self.completionState = completionState
        self.files = files
    }

    public var isCompleted: Bool {
        completionState == 1 || completionState == 2
    }

    public var isManuallyCompletable: Bool {
        completionTracking == 1
    }

    public var hasCompletionTracking: Bool {
        completionTracking > 0
    }

    public var symbolName: String {
        switch modName {
        case "assign": "doc.badge.arrow.up"
        case "quiz": "checklist"
        case "forum": "bubble.left.and.bubble.right"
        case "resource": "doc.richtext"
        case "folder": "folder"
        case "page": "doc.plaintext"
        case "url": "link"
        case "attendance": "checkmark.circle"
        case "msteams", "bigbluebuttonbn": "video"
        case "label": "text.alignleft"
        case "book": "book.closed"
        default: "square.grid.2x2"
        }
    }

    public func typeLabel(language: AppLanguage) -> String {
        switch modName {
        case "assign": language == .en ? "Assignment" : "Bài tập"
        case "quiz": language == .en ? "Quiz" : "Trắc nghiệm"
        case "forum": language == .en ? "Forum" : "Diễn đàn"
        case "resource": language == .en ? "File" : "Tài liệu"
        case "folder": language == .en ? "Folder" : "Thư mục"
        case "page": language == .en ? "Page" : "Trang nội dung"
        case "url": language == .en ? "Link" : "Liên kết"
        case "attendance": language == .en ? "Attendance" : "Điểm danh"
        case "msteams": "Microsoft Teams"
        case "bigbluebuttonbn": "BigBlueButton"
        case "label": language == .en ? "Note" : "Thông tin"
        default: modName.capitalized
        }
    }
}

public struct LMSCourseSection: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let sectionNumber: Int
    public let name: String
    public let summaryHTML: String?
    public let modules: [LMSCourseModule]
    public let isVisible: Bool
    public let isAvailable: Bool
    public let availabilityInfoHTML: String?

    public init(
        id: Int,
        sectionNumber: Int,
        name: String,
        summaryHTML: String? = nil,
        modules: [LMSCourseModule] = [],
        isVisible: Bool = true,
        isAvailable: Bool = true,
        availabilityInfoHTML: String? = nil
    ) {
        self.id = id
        self.sectionNumber = sectionNumber
        self.name = name
        self.summaryHTML = summaryHTML
        self.modules = modules
        self.isVisible = isVisible
        self.isAvailable = isAvailable
        self.availabilityInfoHTML = availabilityInfoHTML
    }

    /// True when Moodle marks the section hidden/unopened (`visible == 0`) or restricted (`uservisible == false`).
    public var isNotYetOpen: Bool {
        !isVisible || !isAvailable
    }
}

// MARK: - Assignments & Quizzes

public enum LMSAssignmentSubmissionState: String, Codable, Hashable, Sendable {
    case submitted
    case draft
    case notSubmitted
    case unknown

    public func label(language: AppLanguage) -> String {
        switch self {
        case .submitted: language == .en ? "Submitted" : "Đã nộp"
        case .draft: language == .en ? "Draft" : "Bản nháp"
        case .notSubmitted: language == .en ? "Pending" : "Chưa nộp"
        case .unknown: language == .en ? "Check status" : "Chưa rõ"
        }
    }
}

public enum LMSAssignmentCategory: String, Codable, Hashable, Sendable, CaseIterable {
    case submittedOnTime
    case submittedLate
    case draft
    case overdue
    case pending

    public func label(language: AppLanguage) -> String {
        switch self {
        case .submittedOnTime: language == .en ? "Submitted" : "Đã nộp"
        case .submittedLate: language == .en ? "Submitted Late" : "Nộp trễ"
        case .draft: language == .en ? "Draft" : "Bản nháp"
        case .overdue: language == .en ? "Overdue" : "Quá hạn"
        case .pending: language == .en ? "Pending" : "Chưa nộp"
        }
    }
}

public struct LMSAssignment: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let cmid: Int
    public let courseID: Int
    public let courseName: String
    public let name: String
    public let introHTML: String?
    public let dueDate: Date?
    public let cutoffDate: Date?
    public let allowSubmissionsFromDate: Date?
    public let maxGrade: Double
    public let allowFileSubmission: Bool
    public let allowOnlineText: Bool
    public let maxFiles: Int
    public let submissionStatus: LMSAssignmentSubmissionState
    public let submittedAt: Date?
    public let gradingStatus: String?
    public let gradeDisplay: String?
    public let feedbackHTML: String?
    public let submittedFiles: [LMSFileItem]
    public let submittedOnlineText: String?
    public let introAttachments: [LMSFileItem]
    public let canEdit: Bool
    public let canSubmit: Bool
    public let isLocked: Bool
    public let submissionsEnabled: Bool

    public init(
        id: Int,
        cmid: Int,
        courseID: Int,
        courseName: String,
        name: String,
        introHTML: String? = nil,
        dueDate: Date? = nil,
        cutoffDate: Date? = nil,
        allowSubmissionsFromDate: Date? = nil,
        maxGrade: Double = 100,
        allowFileSubmission: Bool = true,
        allowOnlineText: Bool = false,
        maxFiles: Int = 5,
        submissionStatus: LMSAssignmentSubmissionState = .notSubmitted,
        submittedAt: Date? = nil,
        gradingStatus: String? = nil,
        gradeDisplay: String? = nil,
        feedbackHTML: String? = nil,
        submittedFiles: [LMSFileItem] = [],
        submittedOnlineText: String? = nil,
        introAttachments: [LMSFileItem] = [],
        canEdit: Bool = false,
        canSubmit: Bool = false,
        isLocked: Bool = false,
        submissionsEnabled: Bool = true
    ) {
        self.id = id
        self.cmid = cmid
        self.courseID = courseID
        self.courseName = courseName
        self.name = name
        self.introHTML = introHTML
        self.dueDate = dueDate
        self.cutoffDate = cutoffDate
        self.allowSubmissionsFromDate = allowSubmissionsFromDate
        self.maxGrade = maxGrade
        self.allowFileSubmission = allowFileSubmission
        self.allowOnlineText = allowOnlineText
        self.maxFiles = maxFiles
        self.submissionStatus = submissionStatus
        self.submittedAt = submittedAt
        self.gradingStatus = gradingStatus
        self.gradeDisplay = gradeDisplay
        self.feedbackHTML = feedbackHTML
        self.submittedFiles = submittedFiles
        self.submittedOnlineText = submittedOnlineText
        self.introAttachments = introAttachments
        self.canEdit = canEdit
        self.canSubmit = canSubmit
        self.isLocked = isLocked
        self.submissionsEnabled = submissionsEnabled
    }

    public var deadlineID: String { "assign-\(id)" }
    public var isSubmitted: Bool { submissionStatus == .submitted }
    public var isGraded: Bool { gradingStatus?.lowercased() == "graded" }

    /// Submitted strictly after `dueDate` (separated from on-time/early submissions).
    public var isSubmittedLate: Bool {
        guard submissionStatus == .submitted, let dueDate, let submittedAt else { return false }
        return submittedAt > dueDate
    }

    /// Submitted on time or early (unified bucket when `submissionStatus == .submitted && !isSubmittedLate`).
    public var isSubmittedOnTimeOrEarly: Bool {
        submissionStatus == .submitted && !isSubmittedLate
    }

    /// Positive means late by N seconds; negative means early by N seconds.
    public var submissionDeltaSeconds: TimeInterval? {
        guard submissionStatus == .submitted, let dueDate, let submittedAt else { return nil }
        return submittedAt.timeIntervalSince(dueDate)
    }

    public func isOverdue(at now: Date = Date()) -> Bool {
        guard !isSubmitted, let dueDate else { return false }
        return dueDate < now
    }

    public func canStillSubmitLate(at now: Date = Date()) -> Bool {
        guard !isSubmitted, !isLocked, submissionsEnabled else { return false }
        if let cutoffDate {
            return cutoffDate > now
        }
        return canEdit || canSubmit
    }

    public func category(at now: Date = Date()) -> LMSAssignmentCategory {
        if isSubmittedLate { return .submittedLate }
        if submissionStatus == .submitted { return .submittedOnTime }
        if submissionStatus == .draft { return .draft }
        if isOverdue(at: now) { return .overdue }
        return .pending
    }

    public func submissionTimingText(language: AppLanguage) -> String? {
        guard let delta = submissionDeltaSeconds else { return nil }
        let isVI = language == .vi
        let absSec = abs(delta)
        if delta > 0 {
            let dur = LMSReminderFormatter.formatDuration(seconds: absSec, language: language)
            return isVI ? "Nộp trễ \(dur)" : "Late by \(dur)"
        }
        if absSec >= 60 {
            let dur = LMSReminderFormatter.formatDuration(seconds: absSec, language: language)
            return isVI ? "Nộp sớm \(dur)" : "Early by \(dur)"
        }
        return isVI ? "Nộp đúng hạn" : "Submitted on time"
    }
}

public struct LMSQuizAttempt: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let attemptNumber: Int
    public let state: String
    public let timeStart: Date?
    public let timeFinish: Date?
    public let sumGrades: Double?

    public init(
        id: Int,
        attemptNumber: Int,
        state: String,
        timeStart: Date? = nil,
        timeFinish: Date? = nil,
        sumGrades: Double? = nil
    ) {
        self.id = id
        self.attemptNumber = attemptNumber
        self.state = state
        self.timeStart = timeStart
        self.timeFinish = timeFinish
        self.sumGrades = sumGrades
    }

    public var isFinished: Bool {
        state.lowercased() == "finished"
    }
}

public struct LMSQuiz: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let cmid: Int
    public let courseID: Int
    public let courseName: String
    public let name: String
    public let introHTML: String?
    public let timeOpen: Date?
    public let timeClose: Date?
    public let timeLimitSeconds: Int
    public let maxAttempts: Int
    public let maxGrade: Double
    public let attempts: [LMSQuizAttempt]
    public let bestGrade: Double?
    public let canAttempt: Bool
    public let preventReasons: [String]

    public init(
        id: Int,
        cmid: Int,
        courseID: Int,
        courseName: String,
        name: String,
        introHTML: String? = nil,
        timeOpen: Date? = nil,
        timeClose: Date? = nil,
        timeLimitSeconds: Int = 0,
        maxAttempts: Int = 0,
        maxGrade: Double = 10,
        attempts: [LMSQuizAttempt] = [],
        bestGrade: Double? = nil,
        canAttempt: Bool = false,
        preventReasons: [String] = []
    ) {
        self.id = id
        self.cmid = cmid
        self.courseID = courseID
        self.courseName = courseName
        self.name = name
        self.introHTML = introHTML
        self.timeOpen = timeOpen
        self.timeClose = timeClose
        self.timeLimitSeconds = timeLimitSeconds
        self.maxAttempts = maxAttempts
        self.maxGrade = maxGrade
        self.attempts = attempts
        self.bestGrade = bestGrade
        self.canAttempt = canAttempt
        self.preventReasons = preventReasons
    }

    public var isFinished: Bool {
        attempts.contains(where: \.isFinished)
    }

    public var inProgressAttempt: LMSQuizAttempt? {
        attempts.first(where: { $0.state.lowercased() == "inprogress" })
    }
}

public struct LMSQuizQuestionSlot: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let slot: Int
    public let type: String
    public let page: Int
    public let html: String
    public let sequenceCheckName: String?
    public let sequenceCheckValue: String?
    public let answerFieldName: String?
    public let choices: [LMSQuizChoiceOption]

    public init(
        slot: Int,
        type: String,
        page: Int,
        html: String,
        sequenceCheckName: String? = nil,
        sequenceCheckValue: String? = nil,
        answerFieldName: String? = nil,
        choices: [LMSQuizChoiceOption] = []
    ) {
        self.id = slot
        self.slot = slot
        self.type = type
        self.page = page
        self.html = html
        self.sequenceCheckName = sequenceCheckName
        self.sequenceCheckValue = sequenceCheckValue
        self.answerFieldName = answerFieldName
        self.choices = choices
    }
}

public struct LMSQuizChoiceOption: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let value: String
    public let label: String
    public let isMultiple: Bool
    public let isSelected: Bool

    public init(
        id: String,
        name: String,
        value: String,
        label: String,
        isMultiple: Bool = false,
        isSelected: Bool = false
    ) {
        self.id = id
        self.name = name
        self.value = value
        self.label = label
        self.isMultiple = isMultiple
        self.isSelected = isSelected
    }
}

// MARK: - Forums, Pages, Grades, Calendar, Attendance, Messages

public struct LMSForum: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let cmid: Int
    public let courseID: Int
    public let name: String
    public let type: String
    public let introHTML: String?
    public let discussionCount: Int
    public let dueDate: Date?
    public let cutoffDate: Date?

    public init(
        id: Int,
        cmid: Int,
        courseID: Int,
        name: String,
        type: String = "general",
        introHTML: String? = nil,
        discussionCount: Int = 0,
        dueDate: Date? = nil,
        cutoffDate: Date? = nil
    ) {
        self.id = id
        self.cmid = cmid
        self.courseID = courseID
        self.name = name
        self.type = type
        self.introHTML = introHTML
        self.discussionCount = discussionCount
        self.dueDate = dueDate
        self.cutoffDate = cutoffDate
    }

    public var deadlineID: String { "forum-\(id)" }
}

public struct LMSForumDiscussion: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let discussionID: Int
    public let name: String
    public let subject: String
    public let messageHTML: String
    public let authorName: String
    public let createdAt: Date?
    public let modifiedAt: Date?
    public let replyCount: Int
    public let isPinned: Bool

    public init(
        id: Int,
        discussionID: Int,
        name: String,
        subject: String,
        messageHTML: String,
        authorName: String,
        createdAt: Date? = nil,
        modifiedAt: Date? = nil,
        replyCount: Int = 0,
        isPinned: Bool = false
    ) {
        self.id = id
        self.discussionID = discussionID
        self.name = name
        self.subject = subject
        self.messageHTML = messageHTML
        self.authorName = authorName
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.replyCount = replyCount
        self.isPinned = isPinned
    }
}

public struct LMSForumPost: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let parentID: Int?
    public let subject: String
    public let messageHTML: String
    public let authorName: String
    public let createdAt: Date?
    public let canReply: Bool

    public init(
        id: Int,
        parentID: Int? = nil,
        subject: String,
        messageHTML: String,
        authorName: String,
        createdAt: Date? = nil,
        canReply: Bool = false
    ) {
        self.id = id
        self.parentID = parentID
        self.subject = subject
        self.messageHTML = messageHTML
        self.authorName = authorName
        self.createdAt = createdAt
        self.canReply = canReply
    }
}

public struct LMSPageItem: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let cmid: Int
    public let courseID: Int
    public let name: String
    public let contentHTML: String

    public init(id: Int, cmid: Int, courseID: Int, name: String, contentHTML: String) {
        self.id = id
        self.cmid = cmid
        self.courseID = courseID
        self.name = name
        self.contentHTML = contentHTML
    }
}

public struct LMSGradeItem: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let courseID: Int
    public let name: String
    public let itemType: String
    public let itemModule: String?
    public let gradeRaw: Double?
    public let gradeMax: Double?
    public let gradeFormatted: String
    public let percentageFormatted: String?
    public let feedbackHTML: String?

    public init(
        id: Int,
        courseID: Int,
        name: String,
        itemType: String,
        itemModule: String? = nil,
        gradeRaw: Double? = nil,
        gradeMax: Double? = nil,
        gradeFormatted: String = "-",
        percentageFormatted: String? = nil,
        feedbackHTML: String? = nil
    ) {
        self.id = id
        self.courseID = courseID
        self.name = name
        self.itemType = itemType
        self.itemModule = itemModule
        self.gradeRaw = gradeRaw
        self.gradeMax = gradeMax
        self.gradeFormatted = gradeFormatted
        self.percentageFormatted = percentageFormatted
        self.feedbackHTML = feedbackHTML
    }

    public var isCourseTotal: Bool {
        itemType.lowercased() == "course"
    }
}

public struct LMSCourseGradeSummary: Identifiable, Codable, Hashable, Sendable {
    public var id: Int { courseID }
    public let courseID: Int
    public let gradeFormatted: String
    public let rawGrade: Double?

    public init(courseID: Int, gradeFormatted: String, rawGrade: Double? = nil) {
        self.courseID = courseID
        self.gradeFormatted = gradeFormatted
        self.rawGrade = rawGrade
    }
}

public struct LMSCalendarEvent: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let moduleName: String?
    public let instance: Int?
    public let courseID: Int?
    public let courseName: String?
    public let startDate: Date
    public let durationSeconds: Int
    public let isOverdue: Bool
    public let actionName: String?
    public let webURL: URL?

    public init(
        id: Int,
        name: String,
        moduleName: String? = nil,
        instance: Int? = nil,
        courseID: Int? = nil,
        courseName: String? = nil,
        startDate: Date,
        durationSeconds: Int = 0,
        isOverdue: Bool = false,
        actionName: String? = nil,
        webURL: URL? = nil
    ) {
        self.id = id
        self.name = name
        self.moduleName = moduleName
        self.instance = instance
        self.courseID = courseID
        self.courseName = courseName
        self.startDate = startDate
        self.durationSeconds = durationSeconds
        self.isOverdue = isOverdue
        self.actionName = actionName
        self.webURL = webURL
    }
}

public struct LMSAttendanceSessionRow: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let dateText: String
    public let description: String
    public let status: String
    public let points: String
    public let remarks: String?
    public let selfSubmitURL: URL?

    public init(
        id: String,
        dateText: String,
        description: String,
        status: String,
        points: String,
        remarks: String? = nil,
        selfSubmitURL: URL? = nil
    ) {
        self.id = id
        self.dateText = dateText
        self.description = description
        self.status = status
        self.points = points
        self.remarks = remarks
        self.selfSubmitURL = selfSubmitURL
    }
}

public struct LMSAttendanceReport: Codable, Hashable, Sendable {
    public let cmid: Int
    public let takenSessions: String?
    public let pointsSummary: String?
    public let percentageSummary: String?
    public let sessions: [LMSAttendanceSessionRow]

    public init(
        cmid: Int,
        takenSessions: String? = nil,
        pointsSummary: String? = nil,
        percentageSummary: String? = nil,
        sessions: [LMSAttendanceSessionRow] = []
    ) {
        self.cmid = cmid
        self.takenSessions = takenSessions
        self.pointsSummary = pointsSummary
        self.percentageSummary = percentageSummary
        self.sessions = sessions
    }
}

public struct LMSMessageItem: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let senderID: Int
    public let textHTML: String
    public let createdAt: Date?

    public init(id: Int, senderID: Int, textHTML: String, createdAt: Date? = nil) {
        self.id = id
        self.senderID = senderID
        self.textHTML = textHTML
        self.createdAt = createdAt
    }
}

public struct LMSConversation: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let peerID: Int?
    public let peerName: String
    public let peerAvatarURL: URL?
    public let isRead: Bool
    public let unreadCount: Int
    public let lastMessageHTML: String?
    public let lastMessageAt: Date?
    public let messages: [LMSMessageItem]

    public init(
        id: Int,
        peerID: Int? = nil,
        peerName: String,
        peerAvatarURL: URL? = nil,
        isRead: Bool = true,
        unreadCount: Int = 0,
        lastMessageHTML: String? = nil,
        lastMessageAt: Date? = nil,
        messages: [LMSMessageItem] = []
    ) {
        self.id = id
        self.peerID = peerID
        self.peerName = peerName
        self.peerAvatarURL = peerAvatarURL
        self.isRead = isRead
        self.unreadCount = unreadCount
        self.lastMessageHTML = lastMessageHTML
        self.lastMessageAt = lastMessageAt
        self.messages = messages
    }
}

public struct LMSNotificationItem: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let subject: String
    public let smallMessage: String
    public let fullMessageHTML: String?
    public let createdAt: Date?
    public let isRead: Bool
    public let contextURL: URL?

    public init(
        id: Int,
        subject: String,
        smallMessage: String,
        fullMessageHTML: String? = nil,
        createdAt: Date? = nil,
        isRead: Bool = false,
        contextURL: URL? = nil
    ) {
        self.id = id
        self.subject = subject
        self.smallMessage = smallMessage
        self.fullMessageHTML = fullMessageHTML
        self.createdAt = createdAt
        self.isRead = isRead
        self.contextURL = contextURL
    }
}

public struct LMSRecentItem: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let courseID: Int
    public let cmid: Int
    public let modName: String
    public let name: String
    public let courseName: String
    public let accessedAt: Date?
    public let viewURL: URL?

    public init(
        id: Int,
        courseID: Int,
        cmid: Int,
        modName: String,
        name: String,
        courseName: String,
        accessedAt: Date? = nil,
        viewURL: URL? = nil
    ) {
        self.id = id
        self.courseID = courseID
        self.cmid = cmid
        self.modName = modName
        self.name = name
        self.courseName = courseName
        self.accessedAt = accessedAt
        self.viewURL = viewURL
    }
}

public struct LMSParticipant: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let fullName: String
    public let email: String?
    public let avatarURL: URL?
    public let roles: [String]

    public init(
        id: Int,
        fullName: String,
        email: String? = nil,
        avatarURL: URL? = nil,
        roles: [String] = []
    ) {
        self.id = id
        self.fullName = fullName
        self.email = email
        self.avatarURL = avatarURL
        self.roles = roles
    }

    public var isTeacher: Bool {
        roles.contains { ["editingteacher", "teacher", "manager"].contains($0.lowercased()) }
    }
}

// MARK: - Aggregates & Progress Summary

public struct LMSCourseDetail: Codable, Hashable, Sendable {
    public let course: LMSCourse
    public let sections: [LMSCourseSection]
    public let assignments: [LMSAssignment]
    public let quizzes: [LMSQuiz]
    public let forums: [LMSForum]
    public let pages: [LMSPageItem]
    public let gradeItems: [LMSGradeItem]
    public let teachers: [LMSParticipant]
    public let participantCount: Int

    public init(
        course: LMSCourse,
        sections: [LMSCourseSection] = [],
        assignments: [LMSAssignment] = [],
        quizzes: [LMSQuiz] = [],
        forums: [LMSForum] = [],
        pages: [LMSPageItem] = [],
        gradeItems: [LMSGradeItem] = [],
        teachers: [LMSParticipant] = [],
        participantCount: Int = 0
    ) {
        self.course = course
        self.sections = sections
        self.assignments = assignments
        self.quizzes = quizzes
        self.forums = forums
        self.pages = pages
        self.gradeItems = gradeItems
        self.teachers = teachers
        self.participantCount = participantCount
    }
}

// MARK: - Unified Deadlines & Local Notification Reminders

public enum LMSDeadlineKind: String, Codable, Hashable, Sendable, CaseIterable {
    case assignment
    case quiz
    case forum
    case attendance
    case other

    public var symbolName: String {
        switch self {
        case .assignment: "doc.badge.arrow.up"
        case .quiz: "checklist"
        case .forum: "bubble.left.and.bubble.right"
        case .attendance: "checkmark.circle"
        case .other: "calendar.badge.clock"
        }
    }

    public func label(language: AppLanguage) -> String {
        switch self {
        case .assignment: language == .en ? "Assignment" : "Bài tập"
        case .quiz: language == .en ? "Quiz" : "Trắc nghiệm"
        case .forum: language == .en ? "Forum" : "Diễn đàn"
        case .attendance: language == .en ? "Attendance" : "Điểm danh"
        case .other: language == .en ? "Deadline" : "Hạn nộp"
        }
    }
}

public struct LMSDeadlineItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let kind: LMSDeadlineKind
    public let courseID: Int?
    public let courseName: String
    public let courseCode: String?
    public let semesterTag: String?
    public let title: String
    public let dueDate: Date
    public let cutoffDate: Date?
    public let submittedAt: Date?
    public let isCompleted: Bool
    public let isSubmittedLate: Bool
    public let allowsLateSubmission: Bool
    public let assignmentID: Int?
    public let quizID: Int?
    public let cmid: Int?
    public let submittedFiles: [LMSFileItem]

    public init(
        id: String,
        kind: LMSDeadlineKind,
        courseID: Int? = nil,
        courseName: String,
        courseCode: String? = nil,
        semesterTag: String? = nil,
        title: String,
        dueDate: Date,
        cutoffDate: Date? = nil,
        submittedAt: Date? = nil,
        isCompleted: Bool = false,
        isSubmittedLate: Bool = false,
        allowsLateSubmission: Bool = false,
        assignmentID: Int? = nil,
        quizID: Int? = nil,
        cmid: Int? = nil,
        submittedFiles: [LMSFileItem] = []
    ) {
        self.id = id
        self.kind = kind
        self.courseID = courseID
        self.courseName = courseName
        self.courseCode = courseCode
        self.semesterTag = semesterTag
        self.title = title
        self.dueDate = dueDate
        self.cutoffDate = cutoffDate
        self.submittedAt = submittedAt
        self.isCompleted = isCompleted
        self.isSubmittedLate = isSubmittedLate
        self.allowsLateSubmission = allowsLateSubmission
        self.assignmentID = assignmentID
        self.quizID = quizID
        self.cmid = cmid
        self.submittedFiles = submittedFiles
    }

    public func isOverdue(at now: Date = Date()) -> Bool {
        !isCompleted && dueDate < now
    }

    public func countdownLabel(at now: Date = Date(), language: AppLanguage) -> String {
        let isVI = language == .vi
        let delta = dueDate.timeIntervalSince(now)
        if delta >= 0 {
            let dur = LMSReminderFormatter.formatDuration(seconds: delta, language: language)
            return isVI ? "Còn \(dur)" : "Due in \(dur)"
        } else {
            let dur = LMSReminderFormatter.formatDuration(seconds: abs(delta), language: language)
            return isVI ? "Quá hạn \(dur)" : "Overdue \(dur)"
        }
    }
}

public enum LMSReminderPreset: Int, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case minutes30 = 30
    case minutes60 = 60
    case days1 = 1440
    case days2 = 2880
    case days3 = 4320

    public var id: Int { rawValue }
    public var minutes: Int { rawValue }

    public func label(language: AppLanguage) -> String {
        LMSReminderFormatter.formatLead(minutes: rawValue, language: language)
    }
}

public struct LMSDeadlineReminderConfig: Codable, Hashable, Sendable {
    public var leadMinutesList: [Int]
    public var customFireDates: [Date]

    public init(leadMinutesList: [Int] = [], customFireDates: [Date] = []) {
        self.leadMinutesList = Self.normalizedLeads(leadMinutesList)
        self.customFireDates = Self.normalizedDates(customFireDates)
    }

    public var isEmpty: Bool {
        leadMinutesList.isEmpty && customFireDates.isEmpty
    }

    public var totalCount: Int {
        leadMinutesList.count + customFireDates.count
    }

    public mutating func toggleLeadMinutes(_ minutes: Int) {
        let clamped = max(1, min(minutes, 43_200))
        if let idx = leadMinutesList.firstIndex(of: clamped) {
            leadMinutesList.remove(at: idx)
        } else {
            leadMinutesList.append(clamped)
            leadMinutesList = Self.normalizedLeads(leadMinutesList)
        }
    }

    public mutating func addLeadMinutes(_ minutes: Int) {
        let clamped = max(1, min(minutes, 43_200))
        if !leadMinutesList.contains(clamped) {
            leadMinutesList.append(clamped)
            leadMinutesList = Self.normalizedLeads(leadMinutesList)
        }
    }

    public mutating func removeLeadMinutes(_ minutes: Int) {
        leadMinutesList.removeAll { $0 == minutes }
    }

    public mutating func addCustomFireDate(_ date: Date) {
        if !customFireDates.contains(where: { abs($0.timeIntervalSince(date)) < 30 }) {
            customFireDates.append(date)
            customFireDates = Self.normalizedDates(customFireDates)
        }
    }

    public mutating func removeCustomFireDate(_ date: Date) {
        customFireDates.removeAll { abs($0.timeIntervalSince(date)) < 30 }
    }

    public static func normalizedLeads(_ raw: [Int]) -> [Int] {
        Array(Set(raw.map { max(1, min($0, 43_200)) })).sorted()
    }

    public static func normalizedDates(_ raw: [Date]) -> [Date] {
        raw.sorted()
    }
}

public enum LMSReminderEventKind: String, Codable, Hashable, Sendable {
    case deadline
    case opened
    case newlyPosted
}

public struct LocalLMSDeadlineReminder: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let deadlineID: String
    public let title: String
    public let courseTitle: String
    public let courseIdentifier: String?
    public let kind: LMSDeadlineKind
    public let eventKind: LMSReminderEventKind
    public let dueDate: Date
    public let triggerDate: Date
    public let leadMinutes: Int

    public init(
        id: String,
        deadlineID: String,
        title: String,
        courseTitle: String,
        courseIdentifier: String? = nil,
        kind: LMSDeadlineKind,
        eventKind: LMSReminderEventKind = .deadline,
        dueDate: Date,
        triggerDate: Date,
        leadMinutes: Int
    ) {
        self.id = id
        self.deadlineID = deadlineID
        self.title = title
        self.courseTitle = courseTitle
        self.courseIdentifier = courseIdentifier
        self.kind = kind
        self.eventKind = eventKind
        self.dueDate = dueDate
        self.triggerDate = triggerDate
        self.leadMinutes = leadMinutes
    }

    private enum CodingKeys: String, CodingKey {
        case id, deadlineID, title, courseTitle, courseIdentifier, kind, eventKind, dueDate, triggerDate, leadMinutes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.deadlineID = try c.decode(String.self, forKey: .deadlineID)
        self.title = try c.decode(String.self, forKey: .title)
        self.courseTitle = try c.decode(String.self, forKey: .courseTitle)
        self.courseIdentifier = try c.decodeIfPresent(String.self, forKey: .courseIdentifier)
        self.kind = try c.decode(LMSDeadlineKind.self, forKey: .kind)
        self.eventKind = try c.decodeIfPresent(LMSReminderEventKind.self, forKey: .eventKind) ?? .deadline
        self.dueDate = try c.decode(Date.self, forKey: .dueDate)
        self.triggerDate = try c.decode(Date.self, forKey: .triggerDate)
        self.leadMinutes = try c.decode(Int.self, forKey: .leadMinutes)
    }

    public static func buildGlobalReminders(
        deadlines: [LMSDeadlineItem],
        enabled: Bool,
        leadMinutesList: [Int],
        now: Date = Date()
    ) -> [LocalLMSDeadlineReminder] {
        guard enabled else { return [] }
        let normalizedLeads = LMSDeadlineReminderConfig.normalizedLeads(leadMinutesList)
        guard !normalizedLeads.isEmpty else { return [] }

        var results: [LocalLMSDeadlineReminder] = []
        for item in deadlines {
            guard !item.isCompleted, item.kind != .attendance else { continue }
            let courseRef = item.courseCode ?? item.courseID.map(String.init)
            for lead in normalizedLeads {
                let fireDate = item.dueDate.addingTimeInterval(-TimeInterval(lead * 60))
                guard fireDate > now else { continue }
                results.append(
                    LocalLMSDeadlineReminder(
                        id: "\(item.id).m\(lead)",
                        deadlineID: item.id,
                        title: item.title,
                        courseTitle: item.courseName,
                        courseIdentifier: courseRef,
                        kind: item.kind,
                        dueDate: item.dueDate,
                        triggerDate: fireDate,
                        leadMinutes: lead
                    )
                )
            }
        }
        return results.sorted { $0.triggerDate < $1.triggerDate }
    }

    public static func buildReminders(
        deadlines: [LMSDeadlineItem],
        configs: [String: LMSDeadlineReminderConfig],
        now: Date = Date()
    ) -> [LocalLMSDeadlineReminder] {
        var results: [LocalLMSDeadlineReminder] = []
        for item in deadlines {
            guard !item.isCompleted, let cfg = configs[item.id], !cfg.isEmpty else { continue }
            let courseRef = item.courseCode ?? item.courseID.map(String.init)
            for lead in cfg.leadMinutesList {
                let fireDate = item.dueDate.addingTimeInterval(-TimeInterval(lead * 60))
                guard fireDate > now else { continue }
                results.append(
                    LocalLMSDeadlineReminder(
                        id: "\(item.id).m\(lead)",
                        deadlineID: item.id,
                        title: item.title,
                        courseTitle: item.courseName,
                        courseIdentifier: courseRef,
                        kind: item.kind,
                        dueDate: item.dueDate,
                        triggerDate: fireDate,
                        leadMinutes: lead
                    )
                )
            }
            for customDate in cfg.customFireDates {
                guard customDate > now else { continue }
                let lead = max(0, Int(item.dueDate.timeIntervalSince(customDate) / 60))
                let epoch = Int(customDate.timeIntervalSince1970)
                results.append(
                    LocalLMSDeadlineReminder(
                        id: "\(item.id).at\(epoch)",
                        deadlineID: item.id,
                        title: item.title,
                        courseTitle: item.courseName,
                        courseIdentifier: courseRef,
                        kind: item.kind,
                        dueDate: item.dueDate,
                        triggerDate: customDate,
                        leadMinutes: lead
                    )
                )
            }
        }
        return results.sorted { $0.triggerDate < $1.triggerDate }
    }
}

public enum LMSReminderFormatter: Sendable {
    public static func formatLead(minutes: Int, language: AppLanguage) -> String {
        let isVI = language == .vi
        let clamped = max(1, minutes)
        if clamped % 1440 == 0 {
            let days = clamped / 1440
            return isVI ? "\(days) ngày" : "\(days)d"
        }
        if clamped >= 1440 {
            let days = clamped / 1440
            let remHours = (clamped % 1440) / 60
            if remHours > 0 {
                return isVI ? "\(days) ngày \(remHours) giờ" : "\(days)d \(remHours)h"
            }
            return isVI ? "\(days) ngày" : "\(days)d"
        }
        if clamped == 60 {
            return isVI ? "60 phút" : "60 min"
        }
        if clamped % 60 == 0 {
            let hours = clamped / 60
            return isVI ? "\(hours) giờ" : "\(hours)h"
        }
        if clamped > 60 {
            let hours = clamped / 60
            let mins = clamped % 60
            return isVI ? "\(hours) giờ \(mins) phút" : "\(hours)h \(mins)m"
        }
        return isVI ? "\(clamped) phút" : "\(clamped)m"
    }

    public static func formatCompactLead(minutes: Int, language: AppLanguage) -> String {
        let isVI = language == .vi
        let clamped = max(1, minutes)
        if clamped >= 1440 && clamped % 1440 == 0 {
            let d = clamped / 1440
            return isVI ? "\(d) ngày" : "\(d)d"
        }
        if clamped >= 60 && clamped % 60 == 0 {
            let h = clamped / 60
            return isVI ? "\(h)g" : "\(h)h"
        }
        return isVI ? "\(clamped)p" : "\(clamped)m"
    }

    public static func formatDuration(seconds: TimeInterval, language: AppLanguage) -> String {
        let isVI = language == .vi
        let totalMinutes = max(1, Int((seconds / 60).rounded()))
        let days = totalMinutes / 1440
        let hours = (totalMinutes % 1440) / 60
        let mins = totalMinutes % 60
        if days > 0 {
            if hours > 0 {
                return isVI ? "\(days) ngày \(hours) giờ" : "\(days)d \(hours)h"
            }
            return isVI ? "\(days) ngày" : "\(days)d"
        }
        if hours > 0 {
            if mins > 0 {
                return isVI ? "\(hours) giờ \(mins) phút" : "\(hours)h \(mins)m"
            }
            return isVI ? "\(hours) giờ" : "\(hours)h"
        }
        return isVI ? "\(mins) phút" : "\(mins)m"
    }
}

public struct LMSProgressSummary: Codable, Hashable, Sendable {
    public let activeSemesterLabel: String?
    public let totalCourses: Int
    public let activeCoursesCount: Int
    public let totalTasks: Int
    public let completedTasks: Int
    public let submittedOnTimeCount: Int
    public let submittedLateCount: Int
    public let submittedFilesCount: Int
    public let pendingTasks: Int
    public let gradedTasks: Int
    public let overdueTasks: Int
    public let overallFraction: Double
    public let nextEvent: LMSCalendarEvent?
    public let upcomingDeadlines: [LMSDeadlineItem]
    public let recentItem: LMSRecentItem?
    public let highlightCourses: [LMSCourse]
    public let unreadMessagesCount: Int
    public let unreadNotificationsCount: Int

    public init(
        activeSemesterLabel: String? = nil,
        totalCourses: Int = 0,
        activeCoursesCount: Int = 0,
        totalTasks: Int = 0,
        completedTasks: Int = 0,
        submittedOnTimeCount: Int = 0,
        submittedLateCount: Int = 0,
        submittedFilesCount: Int = 0,
        pendingTasks: Int = 0,
        gradedTasks: Int = 0,
        overdueTasks: Int = 0,
        overallFraction: Double = 0,
        nextEvent: LMSCalendarEvent? = nil,
        upcomingDeadlines: [LMSDeadlineItem] = [],
        recentItem: LMSRecentItem? = nil,
        highlightCourses: [LMSCourse] = [],
        unreadMessagesCount: Int = 0,
        unreadNotificationsCount: Int = 0
    ) {
        self.activeSemesterLabel = activeSemesterLabel
        self.totalCourses = totalCourses
        self.activeCoursesCount = activeCoursesCount
        self.totalTasks = totalTasks
        self.completedTasks = completedTasks
        self.submittedOnTimeCount = submittedOnTimeCount
        self.submittedLateCount = submittedLateCount
        self.submittedFilesCount = submittedFilesCount
        self.pendingTasks = pendingTasks
        self.gradedTasks = gradedTasks
        self.overdueTasks = overdueTasks
        self.overallFraction = overallFraction
        self.nextEvent = nextEvent
        self.upcomingDeadlines = upcomingDeadlines
        self.recentItem = recentItem
        self.highlightCourses = highlightCourses
        self.unreadMessagesCount = unreadMessagesCount
        self.unreadNotificationsCount = unreadNotificationsCount
    }

    public var percentageInt: Int {
        Int((min(max(overallFraction, 0), 1) * 100).rounded())
    }
}

public struct LMSDashboardOverview: Codable, Hashable, Sendable {
    public let siteInfo: LMSSiteInfo
    public let courses: [LMSCourse]
    public let assignments: [LMSAssignment]
    public let quizzes: [LMSQuiz]
    public let forums: [LMSForum]
    public let upcomingEvents: [LMSCalendarEvent]
    public let courseGrades: [LMSCourseGradeSummary]
    public let recentItems: [LMSRecentItem]
    public let notifications: [LMSNotificationItem]
    public let unreadNotificationsCount: Int
    public let conversations: [LMSConversation]
    public let unreadMessagesCount: Int
    public let fetchedAt: Date

    public init(
        siteInfo: LMSSiteInfo = LMSSiteInfo(),
        courses: [LMSCourse] = [],
        assignments: [LMSAssignment] = [],
        quizzes: [LMSQuiz] = [],
        forums: [LMSForum] = [],
        upcomingEvents: [LMSCalendarEvent] = [],
        courseGrades: [LMSCourseGradeSummary] = [],
        recentItems: [LMSRecentItem] = [],
        notifications: [LMSNotificationItem] = [],
        unreadNotificationsCount: Int = 0,
        conversations: [LMSConversation] = [],
        unreadMessagesCount: Int = 0,
        fetchedAt: Date = Date()
    ) {
        self.siteInfo = siteInfo
        self.courses = courses
        self.assignments = assignments
        self.quizzes = quizzes
        self.forums = forums
        self.upcomingEvents = upcomingEvents
        self.courseGrades = courseGrades
        self.recentItems = recentItems
        self.notifications = notifications
        self.unreadNotificationsCount = unreadNotificationsCount
        self.conversations = conversations
        self.unreadMessagesCount = unreadMessagesCount
        self.fetchedAt = fetchedAt
    }

    public var semesterTags: [String] {
        var seen = Set<String>()
        var pairs: [(String, Int)] = []
        for course in courses {
            if let tag = course.semesterTag, seen.insert(tag).inserted {
                pairs.append((tag, course.semesterSortRank))
            }
        }
        return pairs.sorted { $0.1 > $1.1 }.map(\.0)
    }

    public var currentSemesterTag: String? {
        semesterTags.first
    }

    public func courses(inSemester tag: String?) -> [LMSCourse] {
        let filtered = tag.map { t in courses.filter { $0.semesterTag == t } } ?? courses
        return filtered.sorted { lhs, rhs in
            if lhs.isFavourite != rhs.isFavourite { return lhs.isFavourite }
            if lhs.pendingAssessments != rhs.pendingAssessments {
                return lhs.pendingAssessments > rhs.pendingAssessments
            }
            return lhs.cleanTitle.localizedStandardCompare(rhs.cleanTitle) == .orderedAscending
        }
    }

    public func allDeadlines(now: Date = Date()) -> [LMSDeadlineItem] {
        let courseByID = Dictionary(uniqueKeysWithValues: courses.map { ($0.id, $0) })
        var items: [LMSDeadlineItem] = []
        var representedAssignIDs = Set<Int>()
        var representedQuizIDs = Set<Int>()
        var representedForumIDs = Set<Int>()

        for assign in assignments {
            guard let due = assign.dueDate else { continue }
            representedAssignIDs.insert(assign.id)
            let course = courseByID[assign.courseID]
            items.append(
                LMSDeadlineItem(
                    id: assign.deadlineID,
                    kind: .assignment,
                    courseID: assign.courseID,
                    courseName: course?.cleanTitle ?? assign.courseName,
                    courseCode: course?.courseCode,
                    semesterTag: course?.semesterTag,
                    title: assign.name,
                    dueDate: due,
                    cutoffDate: assign.cutoffDate,
                    submittedAt: assign.submittedAt,
                    isCompleted: assign.isSubmitted,
                    isSubmittedLate: assign.isSubmittedLate,
                    allowsLateSubmission: assign.canStillSubmitLate(at: now),
                    assignmentID: assign.id,
                    cmid: assign.cmid,
                    submittedFiles: assign.submittedFiles
                )
            )
        }

        for quiz in quizzes {
            guard let close = quiz.timeClose else { continue }
            representedQuizIDs.insert(quiz.id)
            let course = courseByID[quiz.courseID]
            let lastFinish = quiz.attempts.compactMap(\.timeFinish).max()
            let finishedLate = quiz.isFinished && lastFinish.map { $0 > close } == true
            items.append(
                LMSDeadlineItem(
                    id: "quiz-\(quiz.id)",
                    kind: .quiz,
                    courseID: quiz.courseID,
                    courseName: course?.cleanTitle ?? quiz.courseName,
                    courseCode: course?.courseCode,
                    semesterTag: course?.semesterTag,
                    title: quiz.name,
                    dueDate: close,
                    submittedAt: lastFinish,
                    isCompleted: quiz.isFinished,
                    isSubmittedLate: finishedLate,
                    allowsLateSubmission: quiz.canAttempt,
                    quizID: quiz.id,
                    cmid: quiz.cmid
                )
            )
        }

        for forum in forums {
            guard let due = forum.dueDate else { continue }
            representedForumIDs.insert(forum.id)
            let course = courseByID[forum.courseID]
            items.append(
                LMSDeadlineItem(
                    id: forum.deadlineID,
                    kind: .forum,
                    courseID: forum.courseID,
                    courseName: course?.cleanTitle ?? "",
                    courseCode: course?.courseCode,
                    semesterTag: course?.semesterTag,
                    title: forum.name,
                    dueDate: due,
                    cutoffDate: forum.cutoffDate,
                    cmid: forum.cmid
                )
            )
        }

        for event in upcomingEvents {
            let mod = (event.moduleName ?? "").lowercased()
            if mod == "assign", let inst = event.instance, representedAssignIDs.contains(inst) { continue }
            if mod == "quiz", let inst = event.instance, representedQuizIDs.contains(inst) { continue }
            if mod == "forum", let inst = event.instance, representedForumIDs.contains(inst) { continue }

            let kind: LMSDeadlineKind = switch mod {
            case "assign": .assignment
            case "quiz": .quiz
            case "forum": .forum
            case "attendance": .attendance
            default: .other
            }
            let course = event.courseID.flatMap { courseByID[$0] }
            let fallbackCourse = event.courseName.map { LMSCourse(id: 0, shortName: $0, fullName: $0).cleanTitle } ?? ""
            items.append(
                LMSDeadlineItem(
                    id: "event-\(event.id)",
                    kind: kind,
                    courseID: event.courseID,
                    courseName: course?.cleanTitle ?? fallbackCourse,
                    courseCode: course?.courseCode,
                    semesterTag: course?.semesterTag,
                    title: event.name,
                    dueDate: event.startDate,
                    isCompleted: false,
                    assignmentID: mod == "assign" ? event.instance : nil,
                    quizID: mod == "quiz" ? event.instance : nil
                )
            )
        }

        return items.sorted { $0.dueDate < $1.dueDate }
    }

    /// Actionable submission deadlines prioritized for Home (assignments, quizzes, forums, etc. —
    /// excluding recurring attendance sessions): future open deadlines soonest-first,
    /// followed by recent overdue items that still accept late submissions.
    public func upcomingDeadlines(now: Date = Date()) -> [LMSDeadlineItem] {
        let all = allDeadlines(now: now).filter { !$0.isCompleted && $0.kind != .attendance }
        let future = all
            .filter { $0.dueDate >= now.addingTimeInterval(-1800) }
            .sorted { $0.dueDate < $1.dueDate }
        let actionableOverdue = all
            .filter { $0.dueDate < now.addingTimeInterval(-1800) && $0.allowsLateSubmission }
            .sorted { $0.dueDate > $1.dueDate }
        return future + actionableOverdue
    }

    /// Schedules local open-time alerts for unsubmitted assignments and unfinished quizzes whose
    /// open timestamp (`allowSubmissionsFromDate` / `timeOpen`) is still in the future.
    public func buildOpenTimeReminders(
        enabled: Bool,
        now: Date = Date()
    ) -> [LocalLMSDeadlineReminder] {
        guard enabled else { return [] }
        let courseByID = Dictionary(uniqueKeysWithValues: courses.map { ($0.id, $0) })
        var results: [LocalLMSDeadlineReminder] = []

        for assign in assignments {
            guard !assign.isSubmitted,
                  let openDate = assign.allowSubmissionsFromDate,
                  openDate > now
            else { continue }
            if let due = assign.dueDate, openDate >= due { continue }
            let course = courseByID[assign.courseID]
            let courseName = course?.cleanTitle ?? assign.courseName
            let courseRef = course?.courseCode ?? "\(assign.courseID)"
            results.append(
                LocalLMSDeadlineReminder(
                    id: "\(assign.deadlineID).open",
                    deadlineID: assign.deadlineID,
                    title: assign.name,
                    courseTitle: courseName,
                    courseIdentifier: courseRef,
                    kind: .assignment,
                    eventKind: .opened,
                    dueDate: assign.dueDate ?? openDate,
                    triggerDate: openDate,
                    leadMinutes: 0
                )
            )
        }

        for quiz in quizzes {
            guard !quiz.isFinished,
                  let openDate = quiz.timeOpen,
                  openDate > now
            else { continue }
            if let close = quiz.timeClose, openDate >= close { continue }
            let course = courseByID[quiz.courseID]
            let courseName = course?.cleanTitle ?? quiz.courseName
            let courseRef = course?.courseCode ?? "\(quiz.courseID)"
            results.append(
                LocalLMSDeadlineReminder(
                    id: "quiz-\(quiz.id).open",
                    deadlineID: "quiz-\(quiz.id)",
                    title: quiz.name,
                    courseTitle: courseName,
                    courseIdentifier: courseRef,
                    kind: .quiz,
                    eventKind: .opened,
                    dueDate: quiz.timeClose ?? openDate,
                    triggerDate: openDate,
                    leadMinutes: 0
                )
            )
        }

        return results.sorted { $0.triggerDate < $1.triggerDate }
    }

    /// Compares current LMS assignments & quizzes against previously seen activity IDs.
    /// When `previousKnownIDs` is `nil` (first sync for this account), seeds silently without alerts
    /// so existing semester tasks never spam the user. On subsequent syncs, returns immediate
    /// `.newlyPosted` alerts for newly posted unsubmitted tasks that have not yet closed.
    public func detectNewActivityAlerts(
        previousKnownIDs: Set<String>?,
        enabled: Bool,
        now: Date = Date(),
        maxAlerts: Int = 8
    ) -> (alerts: [LocalLMSDeadlineReminder], updatedKnownIDs: Set<String>) {
        let currentIDs = Set(
            assignments.map(\.deadlineID) + quizzes.map { "quiz-\($0.id)" }
        )
        guard let previousKnownIDs else {
            return ([], currentIDs)
        }

        let updatedKnownIDs = previousKnownIDs.union(currentIDs)
        guard enabled else {
            return ([], updatedKnownIDs)
        }

        let addedIDs = currentIDs.subtracting(previousKnownIDs)
        guard !addedIDs.isEmpty else {
            return ([], updatedKnownIDs)
        }

        let courseByID = Dictionary(uniqueKeysWithValues: courses.map { ($0.id, $0) })
        var alerts: [LocalLMSDeadlineReminder] = []

        for assign in assignments where addedIDs.contains(assign.deadlineID) {
            guard !assign.isSubmitted else { continue }
            if let due = assign.dueDate, due < now, !assign.canStillSubmitLate(at: now) { continue }
            let course = courseByID[assign.courseID]
            let courseName = course?.cleanTitle ?? assign.courseName
            let courseRef = course?.courseCode ?? "\(assign.courseID)"
            let targetDate = assign.allowSubmissionsFromDate.flatMap { $0 > now ? $0 : nil }
                ?? assign.dueDate
                ?? now
            alerts.append(
                LocalLMSDeadlineReminder(
                    id: "\(assign.deadlineID).new",
                    deadlineID: assign.deadlineID,
                    title: assign.name,
                    courseTitle: courseName,
                    courseIdentifier: courseRef,
                    kind: .assignment,
                    eventKind: .newlyPosted,
                    dueDate: assign.dueDate ?? targetDate,
                    triggerDate: targetDate,
                    leadMinutes: (assign.allowSubmissionsFromDate.map { $0 > now } == true) ? 1 : 0
                )
            )
        }

        for quiz in quizzes where addedIDs.contains("quiz-\(quiz.id)") {
            guard !quiz.isFinished else { continue }
            if let close = quiz.timeClose, close < now { continue }
            let course = courseByID[quiz.courseID]
            let courseName = course?.cleanTitle ?? quiz.courseName
            let courseRef = course?.courseCode ?? "\(quiz.courseID)"
            let targetDate = quiz.timeOpen.flatMap { $0 > now ? $0 : nil }
                ?? quiz.timeClose
                ?? now
            alerts.append(
                LocalLMSDeadlineReminder(
                    id: "quiz-\(quiz.id).new",
                    deadlineID: "quiz-\(quiz.id)",
                    title: quiz.name,
                    courseTitle: courseName,
                    courseIdentifier: courseRef,
                    kind: .quiz,
                    eventKind: .newlyPosted,
                    dueDate: quiz.timeClose ?? targetDate,
                    triggerDate: targetDate,
                    leadMinutes: (quiz.timeOpen.map { $0 > now } == true) ? 1 : 0
                )
            )
        }

        alerts.sort { $0.dueDate < $1.dueDate }
        return (Array(alerts.prefix(maxAlerts)), updatedKnownIDs)
    }

    public func makeProgressSummary(now: Date = Date()) -> LMSProgressSummary {
        let latestSemester = semesterTags.first
        let activeCourses = latestSemester.map { tag in
            courses.filter { $0.semesterTag == tag }
        } ?? courses

        let totalTasks = assignments.count + quizzes.count
        let submittedOnTimeAssignments = assignments.filter(\.isSubmittedOnTimeOrEarly).count
        let submittedLateAssignments = assignments.filter(\.isSubmittedLate).count
        let completedQuizzes = quizzes.filter(\.isFinished).count
        let submittedOnTimeCount = submittedOnTimeAssignments + completedQuizzes
        let completedTasks = submittedOnTimeCount + submittedLateAssignments
        let submittedFilesCount = assignments.reduce(0) { $0 + $1.submittedFiles.count }
        let pendingTasks = max(0, totalTasks - completedTasks)
        let gradedTasks = assignments.filter(\.isGraded).count
            + quizzes.filter { $0.bestGrade != nil }.count
        let overdueTasks = assignments.filter { $0.isOverdue(at: now) }.count

        let fraction: Double
        if totalTasks > 0 {
            fraction = Double(completedTasks) / Double(totalTasks)
        } else if !courses.isEmpty {
            let sum = courses.reduce(0.0) { $0 + $1.progressFraction }
            fraction = sum / Double(courses.count)
        } else {
            fraction = 0
        }

        let sortedUpcoming = upcomingEvents
            .filter { $0.startDate >= now.addingTimeInterval(-3600) }
            .sorted { $0.startDate < $1.startDate }

        let highlights: [LMSCourse]
        if !activeCourses.isEmpty {
            highlights = Array(activeCourses.sorted { lhs, rhs in
                if lhs.isFavourite != rhs.isFavourite { return lhs.isFavourite }
                if lhs.pendingAssessments != rhs.pendingAssessments {
                    return lhs.pendingAssessments > rhs.pendingAssessments
                }
                return lhs.cleanTitle.localizedStandardCompare(rhs.cleanTitle) == .orderedAscending
            }.prefix(3))
        } else {
            highlights = Array(courses.prefix(3))
        }

        return LMSProgressSummary(
            activeSemesterLabel: latestSemester,
            totalCourses: courses.count,
            activeCoursesCount: activeCourses.count,
            totalTasks: totalTasks,
            completedTasks: completedTasks,
            submittedOnTimeCount: submittedOnTimeCount,
            submittedLateCount: submittedLateAssignments,
            submittedFilesCount: submittedFilesCount,
            pendingTasks: pendingTasks,
            gradedTasks: gradedTasks,
            overdueTasks: overdueTasks,
            overallFraction: min(max(fraction, 0), 1),
            nextEvent: sortedUpcoming.first,
            upcomingDeadlines: upcomingDeadlines(now: now),
            recentItem: recentItems.first,
            highlightCourses: highlights,
            unreadMessagesCount: unreadMessagesCount,
            unreadNotificationsCount: unreadNotificationsCount
        )
    }
}

// MARK: - Clean HTML Plaintext & Entity Decoder

public enum LMSHTMLFormatter: Sendable {
    public static func plainText(from html: String?) -> String {
        guard let html, !html.isEmpty else { return "" }
        var text = html
            .replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "(?i)</(p|div|li|tr|h[1-6])>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "(?i)<li[^>]*>", with: "• ", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)

        text = decodeEntities(text)
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    public static func extractLinks(from html: String?) -> [(label: String, url: URL)] {
        guard let html, !html.isEmpty else { return [] }
        let pattern = #/<a[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)</a>/#.ignoresCase()
        var results: [(String, URL)] = []
        var seen = Set<String>()
        for match in html.matches(of: pattern) {
            let rawHref = decodeEntities(String(match.output.1)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: rawHref),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http",
                  seen.insert(url.absoluteString).inserted
            else { continue }
            let rawLabel = plainText(from: String(match.output.2))
            results.append((rawLabel.isEmpty ? (url.host ?? url.absoluteString) : rawLabel, url))
        }
        return results
    }

    public static func decodeEntities(_ raw: String) -> String {
        var output = raw
        let map: [(String, String)] = [
            ("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&raquo;", "»"),
            ("&laquo;", "«"), ("&ndash;", "–"), ("&mdash;", "—"),
        ]
        for (entity, replacement) in map {
            output = output.replacingOccurrences(of: entity, with: replacement)
        }
        // Numeric HTML entities (&#123; or &#x1F;)
        if let regex = try? NSRegularExpression(pattern: "&#(x?[0-9A-Fa-f]+);") {
            let ns = output as NSString
            let matches = regex.matches(in: output, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                let codeStr = ns.substring(with: match.range(at: 1))
                let value: UInt32? = codeStr.lowercased().hasPrefix("x")
                    ? UInt32(codeStr.dropFirst(), radix: 16)
                    : UInt32(codeStr, radix: 10)
                if let value, let scalar = UnicodeScalar(value) {
                    output = (output as NSString).replacingCharacters(in: match.range, with: String(scalar))
                }
            }
        }
        return output
    }
}
