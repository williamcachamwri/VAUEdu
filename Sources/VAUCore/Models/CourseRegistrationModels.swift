import Foundation

// MARK: - Course Registration (/course-registration/register)

public enum CourseRegistrationWindowStatus: String, Codable, Hashable, Sendable {
    case open
    case scheduled
    case ended
    case disabled
    case unconfigured

    public init(rawPortalValue: String?) {
        switch rawPortalValue?.trim().lowercased() {
        case "open", "active":
            self = .open
        case "scheduled", "upcoming", "pending":
            self = .scheduled
        case "ended", "closed":
            self = .ended
        case "disabled", "paused", "suspended":
            self = .disabled
        default:
            self = .unconfigured
        }
    }

    public func label(language: AppLanguage) -> String {
        let isVI = language == .vi
        switch self {
        case .open: return isVI ? "Đang mở đăng ký" : "Registration Open"
        case .scheduled: return isVI ? "Chưa đến giờ mở" : "Opens Soon"
        case .ended: return isVI ? "Đã kết thúc" : "Ended"
        case .disabled: return isVI ? "Đang tạm ngưng" : "Paused"
        case .unconfigured: return isVI ? "Chưa mở đợt" : "Not Open"
        }
    }
}

public enum CourseRegistrationType: String, Codable, CaseIterable, Hashable, Sendable {
    case new
    case retake
    case improve

    public init(rawPortalValue: String?) {
        switch rawPortalValue?.trim().lowercased() {
        case "retake", "hoc_lai", "hoclai":
            self = .retake
        case "improve", "cai_thien", "caithien":
            self = .improve
        default:
            self = .new
        }
    }

    public func label(language: AppLanguage) -> String {
        let isVI = language == .vi
        switch self {
        case .new: return isVI ? "Học mới" : "New"
        case .retake: return isVI ? "Học lại" : "Retake"
        case .improve: return isVI ? "Học cải thiện" : "Improve"
        }
    }

    public func shortLabel(language: AppLanguage) -> String {
        let isVI = language == .vi
        switch self {
        case .new: return isVI ? "Mới" : "New"
        case .retake: return isVI ? "Học lại" : "Retake"
        case .improve: return isVI ? "Cải thiện" : "Improve"
        }
    }
}

public enum CourseClassLifecycleStatus: String, Codable, Hashable, Sendable {
    case planning
    case open
    case registrationOnly
    case locked
    case cancelled
    case inProgress
    case completed
    case unknown

    public init(rawPortalValue: String?) {
        switch rawPortalValue?.trim().lowercased() {
        case "planning": self = .planning
        case "open": self = .open
        case "registrationonly", "registration_only": self = .registrationOnly
        case "locked": self = .locked
        case "cancelled", "canceled": self = .cancelled
        case "inprogress", "in_progress": self = .inProgress
        case "completed": self = .completed
        default: self = .unknown
        }
    }

    public func label(language: AppLanguage) -> String? {
        let isVI = language == .vi
        switch self {
        case .planning: return isVI ? "Đang lên kế hoạch" : "Planning"
        case .open: return isVI ? "Mở lớp" : "Open"
        case .registrationOnly: return isVI ? "Chỉ đăng ký" : "Registration Only"
        case .locked: return isVI ? "Đã khóa" : "Locked"
        case .cancelled: return isVI ? "Đã hủy" : "Cancelled"
        case .inProgress: return isVI ? "Đang học" : "In Progress"
        case .completed: return isVI ? "Đã kết thúc" : "Completed"
        case .unknown: return nil
        }
    }
}

public enum CourseRequirementKind: String, Codable, Hashable, Sendable, CaseIterable {
    case prior
    case prerequisite
    case parallel

    public init(rawPortalValue: String?) {
        switch rawPortalValue?.trim().lowercased() {
        case "prerequisite", "b": self = .prerequisite
        case "parallel", "c": self = .parallel
        default: self = .prior
        }
    }

    public var marker: String {
        switch self {
        case .prior: "(a)"
        case .prerequisite: "(b)"
        case .parallel: "(c)"
        }
    }

    public func label(language: AppLanguage) -> String {
        let isVI = language == .vi
        switch self {
        case .prior: return isVI ? "Học trước" : "Prior"
        case .prerequisite: return isVI ? "Tiên quyết" : "Prerequisite"
        case .parallel: return isVI ? "Song hành" : "Corequisite"
        }
    }
}

public struct CourseRequirementItem: Codable, Hashable, Sendable, Identifiable {
    public let kind: CourseRequirementKind
    public let courseCode: String
    public let courseName: String?

    public var id: String { "\(kind.rawValue):\(courseCode.uppercased())" }

    public init(kind: CourseRequirementKind, courseCode: String, courseName: String? = nil) {
        self.kind = kind
        self.courseCode = courseCode
        self.courseName = courseName
    }

    public func unmetDescription(language: AppLanguage) -> String {
        let target = if let courseName, !courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            "\(courseCode) (\(courseName))"
        } else {
            courseCode
        }
        let isVI = language == .vi
        switch kind {
        case .prerequisite:
            return isVI ? "Chưa đạt môn tiên quyết \(target)" : "Missing prerequisite \(target)"
        case .parallel:
            return isVI ? "Cần học song hành \(target)" : "Requires corequisite \(target)"
        case .prior:
            return isVI ? "Cần học trước \(target)" : "Requires prior course \(target)"
        }
    }
}

public struct CoursePrerequisiteState: Codable, Hashable, Sendable {
    public let isKnown: Bool
    public let unmetRequirements: [CourseRequirementItem]

    public init(isKnown: Bool = true, unmetRequirements: [CourseRequirementItem] = []) {
        self.isKnown = isKnown
        self.unmetRequirements = unmetRequirements
    }

    public var hasUnmet: Bool { !unmetRequirements.isEmpty }
}

public enum ScheduleVisualKind: String, Codable, Hashable, Sendable {
    case theory
    case practice
    case online
    case exam
    case other

    public func label(language: AppLanguage) -> String {
        let isVI = language == .vi
        switch self {
        case .theory: return isVI ? "Lý thuyết" : "Theory"
        case .practice: return isVI ? "Thực hành" : "Practice"
        case .online: return isVI ? "Trực tuyến" : "Online"
        case .exam: return isVI ? "Lịch thi" : "Exam"
        case .other: return isVI ? "Khác" : "Other"
        }
    }

    public func shortLabel(language: AppLanguage) -> String {
        let isVI = language == .vi
        switch self {
        case .theory: return isVI ? "LT" : "LEC"
        case .practice: return isVI ? "TH" : "LAB"
        case .online: return "Online"
        case .exam: return isVI ? "Thi" : "Exam"
        case .other: return isVI ? "Khác" : "Other"
        }
    }
}

public enum ScheduleSessionBand: String, Codable, CaseIterable, Hashable, Sendable {
    case morning
    case afternoon
    case evening

    public static func from(startPeriod: Int) -> ScheduleSessionBand {
        if startPeriod <= 5 { return .morning }
        if startPeriod <= 10 { return .afternoon }
        return .evening
    }

    public func label(language: AppLanguage) -> String {
        let isVI = language == .vi
        switch self {
        case .morning: return isVI ? "Sáng" : "Morning"
        case .afternoon: return isVI ? "Chiều" : "Afternoon"
        case .evening: return isVI ? "Tối" : "Evening"
        }
    }

    public var periodRangeLabel: String {
        switch self {
        case .morning: "T1–5"
        case .afternoon: "T6–10"
        case .evening: "T11–15"
        }
    }
}

public struct CourseRegistrationSlot: Codable, Hashable, Sendable, Identifiable {
    public let dayOfWeek: Int // 2 = Monday ... 8 = Sunday
    public let startPeriod: Int
    public let endPeriod: Int
    public let sessionType: String? // "theory" | "practice" | other
    public let practiceGroup: Int?
    public let roomName: String?
    public let buildingName: String?
    public let campusName: String?
    public let lecturerName: String?
    public let startDate: String? // yyyy-MM-dd
    public let endDate: String?
    public let sessionCount: Int

    public var id: String {
        "\(dayOfWeek)-\(startPeriod)-\(endPeriod)-\(practiceGroup ?? 0)-\(startDate ?? "")-\(roomName ?? "")"
    }

    public init(
        dayOfWeek: Int,
        startPeriod: Int,
        endPeriod: Int,
        sessionType: String? = nil,
        practiceGroup: Int? = nil,
        roomName: String? = nil,
        buildingName: String? = nil,
        campusName: String? = nil,
        lecturerName: String? = nil,
        startDate: String? = nil,
        endDate: String? = nil,
        sessionCount: Int = 0
    ) {
        self.dayOfWeek = dayOfWeek
        self.startPeriod = startPeriod
        self.endPeriod = max(startPeriod, endPeriod)
        self.sessionType = sessionType
        self.practiceGroup = practiceGroup
        self.roomName = roomName
        self.buildingName = buildingName
        self.campusName = campusName
        self.lecturerName = lecturerName
        self.startDate = startDate
        self.endDate = endDate
        self.sessionCount = sessionCount
    }

    public var visualKind: ScheduleVisualKind {
        if let roomName, roomName.localizedCaseInsensitiveContains("online") {
            return .online
        }
        switch sessionType?.trim().lowercased() {
        case "practice", "th", "thực hành": return .practice
        case "theory", "lt", "lý thuyết": return .theory
        default: return .other
        }
    }

    public var sessionBand: ScheduleSessionBand {
        ScheduleSessionBand.from(startPeriod: startPeriod)
    }

    public var displayRoomCode: String? {
        RoomCodeNormalizer.displayCode(for: roomName)
    }

    public func overlaps(with other: CourseRegistrationSlot) -> Bool {
        guard dayOfWeek == other.dayOfWeek else { return false }
        guard startPeriod <= other.endPeriod && other.startPeriod <= endPeriod else { return false }
        // If both have explicit ISO date ranges (yyyy-MM-dd), confirm their date windows also overlap.
        if let s1 = normalizedDatePrefix(startDate),
           let e1 = normalizedDatePrefix(endDate) ?? normalizedDatePrefix(startDate),
           let s2 = normalizedDatePrefix(other.startDate),
           let e2 = normalizedDatePrefix(other.endDate) ?? normalizedDatePrefix(other.startDate)
        {
            return s1 <= e2 && s2 <= e1
        }
        return true
    }

    private func normalizedDatePrefix(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 10 else { return nil }
        return String(trimmed.prefix(10))
    }
}

public struct CourseScheduleConflict: Codable, Hashable, Sendable, Identifiable {
    public let courseClassCode: String
    public let courseName: String?
    public let scheduleDate: String?
    public let dayOfWeek: Int?
    public let startPeriod: Int
    public let endPeriod: Int

    public var id: String {
        "\(courseClassCode.uppercased())-\(scheduleDate ?? "\(dayOfWeek ?? 0)")-\(startPeriod)-\(endPeriod)"
    }

    public init(
        courseClassCode: String,
        courseName: String? = nil,
        scheduleDate: String? = nil,
        dayOfWeek: Int? = nil,
        startPeriod: Int,
        endPeriod: Int
    ) {
        self.courseClassCode = courseClassCode
        self.courseName = courseName
        self.scheduleDate = scheduleDate
        self.dayOfWeek = dayOfWeek
        self.startPeriod = startPeriod
        self.endPeriod = max(startPeriod, endPeriod)
    }

    public func displaySummary(classNameByCode: [String: String], language: AppLanguage) -> String {
        let resolvedName = courseName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? classNameByCode[courseClassCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()]
        let label = if let resolvedName {
            "\(resolvedName) (\(courseClassCode))"
        } else {
            language == .vi ? "lớp \(courseClassCode)" : "class \(courseClassCode)"
        }
        let periods = startPeriod == endPeriod
            ? (language == .vi ? "Tiết \(startPeriod)" : "P\(startPeriod)")
            : (language == .vi ? "Tiết \(startPeriod)–\(endPeriod)" : "P\(startPeriod)–\(endPeriod)")
        let dayPart: String = if let dayOfWeek {
            Self.dayLabel(dayOfWeek, language: language) + ", "
        } else {
            ""
        }
        let datePart: String = if let scheduleDate, !scheduleDate.isEmpty {
            " (\(scheduleDate.prefix(10)))"
        } else {
            ""
        }
        return language == .vi
            ? "Trùng lịch với \(label) — \(dayPart)\(periods)\(datePart)"
            : "Conflicts with \(label) — \(dayPart)\(periods)\(datePart)"
    }

    public static func dayLabel(_ dayOfWeek: Int, language: AppLanguage) -> String {
        let isVI = language == .vi
        switch dayOfWeek {
        case 2: return isVI ? "Thứ 2" : "Mon"
        case 3: return isVI ? "Thứ 3" : "Tue"
        case 4: return isVI ? "Thứ 4" : "Wed"
        case 5: return isVI ? "Thứ 5" : "Thu"
        case 6: return isVI ? "Thứ 6" : "Fri"
        case 7: return isVI ? "Thứ 7" : "Sat"
        case 8: return isVI ? "Chủ nhật" : "Sun"
        default: return isVI ? "Thứ \(dayOfWeek)" : "Day \(dayOfWeek)"
        }
    }

    public static func shortDayLabel(_ dayOfWeek: Int, language: AppLanguage) -> String {
        let isVI = language == .vi
        switch dayOfWeek {
        case 2: return isVI ? "T2" : "Mon"
        case 3: return isVI ? "T3" : "Tue"
        case 4: return isVI ? "T4" : "Wed"
        case 5: return isVI ? "T5" : "Thu"
        case 6: return isVI ? "T6" : "Fri"
        case 7: return isVI ? "T7" : "Sat"
        case 8: return isVI ? "CN" : "Sun"
        default: return "\(dayOfWeek)"
        }
    }
}

public struct CoursePracticeGroupOption: Codable, Hashable, Sendable, Identifiable {
    public let groupNumber: Int
    public let maxStudents: Int?
    public let seatsRemaining: Int?
    public let canEnroll: Bool
    public let canTransfer: Bool
    public let canChangePracticeGroup: Bool
    public let scheduleSummary: [CourseRegistrationSlot]
    public let scheduleConflicts: [CourseScheduleConflict]

    public var id: Int { groupNumber }

    public init(
        groupNumber: Int,
        maxStudents: Int? = nil,
        seatsRemaining: Int? = nil,
        canEnroll: Bool = false,
        canTransfer: Bool = false,
        canChangePracticeGroup: Bool = false,
        scheduleSummary: [CourseRegistrationSlot] = [],
        scheduleConflicts: [CourseScheduleConflict] = []
    ) {
        self.groupNumber = groupNumber
        self.maxStudents = maxStudents
        self.seatsRemaining = seatsRemaining
        self.canEnroll = canEnroll
        self.canTransfer = canTransfer
        self.canChangePracticeGroup = canChangePracticeGroup
        self.scheduleSummary = scheduleSummary
        self.scheduleConflicts = scheduleConflicts
    }
}

public struct CourseRegistrationStudent: Codable, Hashable, Sendable {
    public let studentCode: String
    public let studentName: String?
    public let className: String?
    public let major: String?
    public let faculty: String?

    public init(
        studentCode: String,
        studentName: String? = nil,
        className: String? = nil,
        major: String? = nil,
        faculty: String? = nil
    ) {
        self.studentCode = studentCode
        self.studentName = studentName
        self.className = className
        self.major = major
        self.faculty = faculty
    }
}

public struct CourseRegistrationWindow: Codable, Hashable, Sendable {
    public let status: CourseRegistrationWindowStatus
    public let startsAt: String?
    public let endsAt: String?
    public let maximumCredits: Int?
    public let canSelfCancel: Bool

    public init(
        status: CourseRegistrationWindowStatus = .unconfigured,
        startsAt: String? = nil,
        endsAt: String? = nil,
        maximumCredits: Int? = nil,
        canSelfCancel: Bool = false
    ) {
        self.status = status
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.maximumCredits = maximumCredits
        self.canSelfCancel = canSelfCancel
    }
}

public struct CourseRegistrationAccessPolicy: Codable, Hashable, Sendable {
    public let effectiveWindowStatus: CourseRegistrationWindowStatus?
    public let effectiveStartsAt: String?
    public let effectiveEndsAt: String?
    public let effectiveMaximumCredits: Int?
    public let creditLimitReason: String?
    public let isAcademicWarningLimit: Bool
    public let isRestricted: Bool
    public let restrictionMessage: String?

    public init(
        effectiveWindowStatus: CourseRegistrationWindowStatus? = nil,
        effectiveStartsAt: String? = nil,
        effectiveEndsAt: String? = nil,
        effectiveMaximumCredits: Int? = nil,
        creditLimitReason: String? = nil,
        isAcademicWarningLimit: Bool = false,
        isRestricted: Bool = false,
        restrictionMessage: String? = nil
    ) {
        self.effectiveWindowStatus = effectiveWindowStatus
        self.effectiveStartsAt = effectiveStartsAt
        self.effectiveEndsAt = effectiveEndsAt
        self.effectiveMaximumCredits = effectiveMaximumCredits
        self.creditLimitReason = creditLimitReason
        self.isAcademicWarningLimit = isAcademicWarningLimit
        self.isRestricted = isRestricted
        self.restrictionMessage = restrictionMessage
    }
}

public struct RegistrableCourse: Codable, Hashable, Sendable, Identifiable {
    public let courseKey: String
    public let courseCode: String
    public let subjectCode: String?
    public let courseName: String
    public let credits: Int
    public let isRequired: Bool?
    public let inStudentCurriculum: Bool?
    public let isRegistered: Bool
    public let eligibleRegistrationType: CourseRegistrationType
    public let enrollableClassCount: Int
    public let prerequisiteDisplayText: String?
    public let prerequisites: CoursePrerequisiteState
    public let prerequisiteRequirements: [CourseRequirementItem]
    public let previousPassed: Bool?
    public let previousBestScore: Double?

    public var id: String { courseKey.uppercased() }

    public var displayCode: String {
        if let subjectCode, !subjectCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return subjectCode
        }
        return courseCode.isEmpty ? courseKey : courseCode
    }

    public init(
        courseKey: String,
        courseCode: String,
        subjectCode: String? = nil,
        courseName: String,
        credits: Int,
        isRequired: Bool? = nil,
        inStudentCurriculum: Bool? = nil,
        isRegistered: Bool = false,
        eligibleRegistrationType: CourseRegistrationType = .new,
        enrollableClassCount: Int = 0,
        prerequisiteDisplayText: String? = nil,
        prerequisites: CoursePrerequisiteState = .init(),
        prerequisiteRequirements: [CourseRequirementItem] = [],
        previousPassed: Bool? = nil,
        previousBestScore: Double? = nil
    ) {
        self.courseKey = courseKey
        self.courseCode = courseCode
        self.subjectCode = subjectCode
        self.courseName = courseName
        self.credits = credits
        self.isRequired = isRequired
        self.inStudentCurriculum = inStudentCurriculum
        self.isRegistered = isRegistered
        self.eligibleRegistrationType = eligibleRegistrationType
        self.enrollableClassCount = enrollableClassCount
        self.prerequisiteDisplayText = prerequisiteDisplayText
        self.prerequisites = prerequisites
        self.prerequisiteRequirements = prerequisiteRequirements
        self.previousPassed = previousPassed
        self.previousBestScore = previousBestScore
    }
}

public struct RegistrableCourseClass: Codable, Hashable, Sendable, Identifiable {
    public let courseClassId: String
    public let code: String
    public let name: String
    public let courseKey: String
    public let courseCode: String?
    public let subjectCode: String?
    public let subjectName: String?
    public let credits: Int
    public let expectedClasses: String?
    public let courseClassStatus: CourseClassLifecycleStatus
    public let maxStudents: Int?
    public let seatsRemaining: Int?
    public let isRegistered: Bool
    public let activeEnrollmentId: String?
    public let activeEnrollmentVersion: Int?
    public let activePracticeGroup: Int?
    public let canEnroll: Bool
    public let canTransfer: Bool
    public let canChangePracticeGroup: Bool
    public let transferFromEnrollmentId: String?
    public let transferFromEnrollmentVersion: Int?
    public let transferFromCourseClassId: String?
    public let transferFromCourseClassCode: String?
    public let duplicateCourseClassCodes: [String]
    public let eligibleRegistrationType: CourseRegistrationType?
    public let scheduleSummary: [CourseRegistrationSlot]
    public let practiceGroups: [CoursePracticeGroupOption]
    public let prerequisites: CoursePrerequisiteState
    public let scheduleConflicts: [CourseScheduleConflict]

    public var id: String { courseClassId.isEmpty ? code : courseClassId }

    public var displayTitle: String {
        subjectName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? name
    }

    public var isActionable: Bool {
        isRegistered || canEnroll || canTransfer || canChangePracticeGroup
    }

    public var isFull: Bool {
        if let seatsRemaining { return seatsRemaining <= 0 }
        return false
    }

    public func effectiveSlots(for practiceGroup: Int?) -> [CourseRegistrationSlot] {
        let base = scheduleSummary.filter { slot in
            slot.practiceGroup == nil || (practiceGroup != nil && slot.practiceGroup == practiceGroup)
        }
        if let practiceGroup,
           let groupOpt = practiceGroups.first(where: { $0.groupNumber == practiceGroup }),
           !groupOpt.scheduleSummary.isEmpty
        {
            let theoryOnly = scheduleSummary.filter { $0.practiceGroup == nil }
            let existingIDs = Set(theoryOnly.map(\.id))
            let extra = groupOpt.scheduleSummary.filter { !existingIDs.contains($0.id) }
            return theoryOnly + extra
        }
        return base
    }

    public init(
        courseClassId: String,
        code: String,
        name: String,
        courseKey: String,
        courseCode: String? = nil,
        subjectCode: String? = nil,
        subjectName: String? = nil,
        credits: Int = 0,
        expectedClasses: String? = nil,
        courseClassStatus: CourseClassLifecycleStatus = .open,
        maxStudents: Int? = nil,
        seatsRemaining: Int? = nil,
        isRegistered: Bool = false,
        activeEnrollmentId: String? = nil,
        activeEnrollmentVersion: Int? = nil,
        activePracticeGroup: Int? = nil,
        canEnroll: Bool = false,
        canTransfer: Bool = false,
        canChangePracticeGroup: Bool = false,
        transferFromEnrollmentId: String? = nil,
        transferFromEnrollmentVersion: Int? = nil,
        transferFromCourseClassId: String? = nil,
        transferFromCourseClassCode: String? = nil,
        duplicateCourseClassCodes: [String] = [],
        eligibleRegistrationType: CourseRegistrationType? = nil,
        scheduleSummary: [CourseRegistrationSlot] = [],
        practiceGroups: [CoursePracticeGroupOption] = [],
        prerequisites: CoursePrerequisiteState = .init(),
        scheduleConflicts: [CourseScheduleConflict] = []
    ) {
        self.courseClassId = courseClassId
        self.code = code
        self.name = name
        self.courseKey = courseKey
        self.courseCode = courseCode
        self.subjectCode = subjectCode
        self.subjectName = subjectName
        self.credits = credits
        self.expectedClasses = expectedClasses
        self.courseClassStatus = courseClassStatus
        self.maxStudents = maxStudents
        self.seatsRemaining = seatsRemaining
        self.isRegistered = isRegistered
        self.activeEnrollmentId = activeEnrollmentId
        self.activeEnrollmentVersion = activeEnrollmentVersion
        self.activePracticeGroup = activePracticeGroup
        self.canEnroll = canEnroll
        self.canTransfer = canTransfer
        self.canChangePracticeGroup = canChangePracticeGroup
        self.transferFromEnrollmentId = transferFromEnrollmentId
        self.transferFromEnrollmentVersion = transferFromEnrollmentVersion
        self.transferFromCourseClassId = transferFromCourseClassId
        self.transferFromCourseClassCode = transferFromCourseClassCode
        self.duplicateCourseClassCodes = duplicateCourseClassCodes
        self.eligibleRegistrationType = eligibleRegistrationType
        self.scheduleSummary = scheduleSummary
        self.practiceGroups = practiceGroups
        self.prerequisites = prerequisites
        self.scheduleConflicts = scheduleConflicts
    }
}

public struct ActiveCourseEnrollment: Codable, Hashable, Sendable, Identifiable {
    public let enrollmentId: String
    public let version: Int
    public let courseClassId: String
    public let courseClassCode: String
    public let courseClassName: String
    public let subjectName: String?
    public let courseCode: String?
    public let credits: Int
    public let expectedClasses: String?
    public let registrationType: CourseRegistrationType
    public let practiceGroup: Int?
    public let courseClassStatus: CourseClassLifecycleStatus
    public let canCancel: Bool
    public let cancelBlockReason: String?
    public let isPaid: Bool
    public let estimatedTuitionFee: Double?
    public let paymentDueDate: String?
    public let scheduleSummary: [CourseRegistrationSlot]

    public var id: String { enrollmentId.isEmpty ? courseClassCode : enrollmentId }

    public var displayTitle: String {
        subjectName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? courseClassName
    }

    public init(
        enrollmentId: String,
        version: Int = 0,
        courseClassId: String,
        courseClassCode: String,
        courseClassName: String,
        subjectName: String? = nil,
        courseCode: String? = nil,
        credits: Int = 0,
        expectedClasses: String? = nil,
        registrationType: CourseRegistrationType = .new,
        practiceGroup: Int? = nil,
        courseClassStatus: CourseClassLifecycleStatus = .open,
        canCancel: Bool = false,
        cancelBlockReason: String? = nil,
        isPaid: Bool = false,
        estimatedTuitionFee: Double? = nil,
        paymentDueDate: String? = nil,
        scheduleSummary: [CourseRegistrationSlot] = []
    ) {
        self.enrollmentId = enrollmentId
        self.version = version
        self.courseClassId = courseClassId
        self.courseClassCode = courseClassCode
        self.courseClassName = courseClassName
        self.subjectName = subjectName
        self.courseCode = courseCode
        self.credits = credits
        self.expectedClasses = expectedClasses
        self.registrationType = registrationType
        self.practiceGroup = practiceGroup
        self.courseClassStatus = courseClassStatus
        self.canCancel = canCancel
        self.cancelBlockReason = cancelBlockReason
        self.isPaid = isPaid
        self.estimatedTuitionFee = estimatedTuitionFee
        self.paymentDueDate = paymentDueDate
        self.scheduleSummary = scheduleSummary
    }

    public func withTuitionFee(_ fee: Double?, isPaid: Bool?, dueDate: String?) -> ActiveCourseEnrollment {
        ActiveCourseEnrollment(
            enrollmentId: enrollmentId,
            version: version,
            courseClassId: courseClassId,
            courseClassCode: courseClassCode,
            courseClassName: courseClassName,
            subjectName: subjectName,
            courseCode: courseCode,
            credits: credits,
            expectedClasses: expectedClasses,
            registrationType: registrationType,
            practiceGroup: practiceGroup,
            courseClassStatus: courseClassStatus,
            canCancel: canCancel,
            cancelBlockReason: cancelBlockReason,
            isPaid: isPaid ?? self.isPaid,
            estimatedTuitionFee: fee ?? self.estimatedTuitionFee,
            paymentDueDate: dueDate ?? self.paymentDueDate,
            scheduleSummary: scheduleSummary
        )
    }
}

public struct CourseRegistrationEvent: Codable, Hashable, Sendable, Identifiable {
    public let eventId: String
    public let action: String // enroll | cancel | transfer | practice_group
    public let courseClassCode: String
    public let registrationType: CourseRegistrationType?
    public let practiceGroup: Int?
    public let source: String // student | staff | class_cancel
    public let reason: String?
    public let occurredAt: String?

    public var id: String { eventId.isEmpty ? "\(action)-\(courseClassCode)-\(occurredAt ?? "")" : eventId }

    public func actionLabel(language: AppLanguage) -> String {
        let isVI = language == .vi
        switch action.trim().lowercased() {
        case "enroll": return isVI ? "Đăng ký" : "Enrolled"
        case "cancel": return isVI ? "Hủy đăng ký" : "Cancelled"
        case "transfer": return isVI ? "Chuyển lớp" : "Transferred"
        case "practice_group": return isVI ? "Đổi nhóm TH" : "Lab Group Changed"
        default: return action
        }
    }

    public func sourceLabel(language: AppLanguage) -> String {
        let isVI = language == .vi
        switch source.trim().lowercased() {
        case "student": return isVI ? "Sinh viên" : "Student"
        case "staff": return isVI ? "Phòng Đào tạo" : "Academic Office"
        case "class_cancel": return isVI ? "Phòng Đào tạo (hủy lớp)" : "Academic Office (Cancelled)"
        default: return source
        }
    }

    public init(
        eventId: String,
        action: String,
        courseClassCode: String,
        registrationType: CourseRegistrationType? = nil,
        practiceGroup: Int? = nil,
        source: String = "student",
        reason: String? = nil,
        occurredAt: String? = nil
    ) {
        self.eventId = eventId
        self.action = action
        self.courseClassCode = courseClassCode
        self.registrationType = registrationType
        self.practiceGroup = practiceGroup
        self.source = source
        self.reason = reason
        self.occurredAt = occurredAt
    }
}

public struct CourseRegistrationFeeItem: Codable, Hashable, Sendable {
    public let courseClassCode: String
    public let estimatedTuition: Double?
    public let isPaid: Bool?
    public let paymentDueDate: String?

    public init(
        courseClassCode: String,
        estimatedTuition: Double? = nil,
        isPaid: Bool? = nil,
        paymentDueDate: String? = nil
    ) {
        self.courseClassCode = courseClassCode
        self.estimatedTuition = estimatedTuition
        self.isPaid = isPaid
        self.paymentDueDate = paymentDueDate
    }
}

/// Visual timetable tile rendered inside the Weekly Flight Grid (both Course Registration & Semester Progress).
public struct WeeklyGridEntry: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let courseClassCode: String
    public let title: String
    public let dayOfWeek: Int // 2...8
    public let sessionBand: ScheduleSessionBand
    public let startPeriod: Int
    public let endPeriod: Int
    public let visualKind: ScheduleVisualKind
    public let practiceGroup: Int?
    public let roomName: String?
    public let lecturerName: String?
    public let startDate: String?
    public let endDate: String?
    public let totalSessions: Int
    public let isPreview: Bool
    public let conflictsWithTitles: [String]

    public var displayRoomCode: String? {
        RoomCodeNormalizer.displayCode(for: roomName)
    }

    public var hasConflict: Bool { !conflictsWithTitles.isEmpty }

    public var periodText: String {
        startPeriod == endPeriod ? "T\(startPeriod)" : "T\(startPeriod)–\(endPeriod)"
    }

    public init(
        id: String,
        courseClassCode: String,
        title: String,
        dayOfWeek: Int,
        sessionBand: ScheduleSessionBand,
        startPeriod: Int,
        endPeriod: Int,
        visualKind: ScheduleVisualKind,
        practiceGroup: Int? = nil,
        roomName: String? = nil,
        lecturerName: String? = nil,
        startDate: String? = nil,
        endDate: String? = nil,
        totalSessions: Int = 0,
        isPreview: Bool = false,
        conflictsWithTitles: [String] = []
    ) {
        self.id = id
        self.courseClassCode = courseClassCode
        self.title = title
        self.dayOfWeek = dayOfWeek
        self.sessionBand = sessionBand
        self.startPeriod = startPeriod
        self.endPeriod = max(startPeriod, endPeriod)
        self.visualKind = visualKind
        self.practiceGroup = practiceGroup
        self.roomName = roomName
        self.lecturerName = lecturerName
        self.startDate = startDate
        self.endDate = endDate
        self.totalSessions = totalSessions
        self.isPreview = isPreview
        self.conflictsWithTitles = conflictsWithTitles
    }

    public func overlaps(with other: WeeklyGridEntry) -> Bool {
        guard dayOfWeek == other.dayOfWeek else { return false }
        guard startPeriod <= other.endPeriod && other.startPeriod <= endPeriod else { return false }
        if let s1 = startDate?.prefix(10), let e1 = (endDate ?? startDate)?.prefix(10),
           let s2 = other.startDate?.prefix(10), let e2 = (other.endDate ?? other.startDate)?.prefix(10),
           s1.count == 10, e1.count == 10, s2.count == 10, e2.count == 10
        {
            return s1 <= e2 && s2 <= e1
        }
        return true
    }
}

public struct CourseRegistrationOverview: Codable, Hashable, Sendable {
    public let semesterId: String
    public let semesterName: String
    public let student: CourseRegistrationStudent
    public let window: CourseRegistrationWindow
    public let accessPolicy: CourseRegistrationAccessPolicy?
    public let registeredCredits: Int
    public let courses: [RegistrableCourse]
    public let availableClasses: [RegistrableCourseClass]
    public let activeEnrollments: [ActiveCourseEnrollment]
    public let recentEvents: [CourseRegistrationEvent]

    public var effectiveWindowStatus: CourseRegistrationWindowStatus {
        accessPolicy?.effectiveWindowStatus ?? window.status
    }

    public var effectiveStartsAt: String? {
        accessPolicy?.effectiveStartsAt ?? window.startsAt
    }

    public var effectiveEndsAt: String? {
        accessPolicy?.effectiveEndsAt ?? window.endsAt
    }

    public var effectiveMaximumCredits: Int? {
        let raw = accessPolicy?.effectiveMaximumCredits ?? window.maximumCredits
        guard let raw, raw > 0 else { return nil }
        return raw
    }

    public var totalEstimatedTuition: Double? {
        let fees = activeEnrollments.compactMap(\.estimatedTuitionFee)
        guard !fees.isEmpty else { return nil }
        return fees.reduce(0, +)
    }

    public var creditsByType: (new: Int, retake: Int, improve: Int) {
        var n = 0, r = 0, i = 0
        for item in activeEnrollments {
            switch item.registrationType {
            case .new: n += item.credits
            case .retake: r += item.credits
            case .improve: i += item.credits
            }
        }
        return (n, r, i)
    }

    public var classNameByCode: [String: String] {
        var map: [String: String] = [:]
        for e in activeEnrollments where !e.courseClassCode.isEmpty {
            map[e.courseClassCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()] = e.displayTitle
        }
        for c in availableClasses where !c.code.isEmpty {
            let key = c.code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if map[key] == nil { map[key] = c.displayTitle }
        }
        return map
    }

    public func mergingFees(_ fees: [CourseRegistrationFeeItem]) -> CourseRegistrationOverview {
        guard !fees.isEmpty else { return self }
        var byCode: [String: CourseRegistrationFeeItem] = [:]
        for f in fees {
            let key = f.courseClassCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if !key.isEmpty && byCode[key] == nil {
                byCode[key] = f
            }
        }
        let updated = activeEnrollments.map { item -> ActiveCourseEnrollment in
            let key = item.courseClassCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard let fee = byCode[key] else { return item }
            return item.withTuitionFee(fee.estimatedTuition, isPaid: fee.isPaid, dueDate: fee.paymentDueDate)
        }
        return CourseRegistrationOverview(
            semesterId: semesterId,
            semesterName: semesterName,
            student: student,
            window: window,
            accessPolicy: accessPolicy,
            registeredCredits: registeredCredits,
            courses: courses,
            availableClasses: availableClasses,
            activeEnrollments: updated,
            recentEvents: recentEvents
        )
    }

    /// Builds normalized weekly grid tiles from active enrollments (mirrors `e_()` in portal bundle)
    /// plus optional live preview of a candidate class & practice group with conflict detection!
    public static func buildWeeklyGridEntries(
        enrollments: [ActiveCourseEnrollment],
        previewClass: RegistrableCourseClass? = nil,
        previewPracticeGroup: Int? = nil
    ) -> [WeeklyGridEntry] {
        var base: [WeeklyGridEntry] = []

        for item in enrollments {
            let activeSlots = item.scheduleSummary.filter { slot in
                guard (2...8).contains(slot.dayOfWeek) else { return false }
                if let selectedGroup = item.practiceGroup, let slotGroup = slot.practiceGroup, slotGroup != selectedGroup {
                    return false
                }
                return true
            }
            let grouped = Dictionary(grouping: activeSlots) { slot in
                "\(item.enrollmentId)|\(slot.dayOfWeek)|\(slot.sessionBand.rawValue)|\(slot.practiceGroup ?? 0)"
            }
            for (key, slots) in grouped {
                guard let primary = slots.sorted(by: { lhs, rhs in
                    if lhs.sessionCount != rhs.sessionCount { return lhs.sessionCount > rhs.sessionCount }
                    return lhs.startPeriod < rhs.startPeriod
                }).first else { continue }
                let minStart = slots.compactMap(\.startDate).min()
                let maxEnd = slots.compactMap(\.endDate).max()
                let totalSessions = slots.reduce(0) { $0 + max(0, $1.sessionCount) }
                base.append(
                    WeeklyGridEntry(
                        id: key,
                        courseClassCode: item.courseClassCode,
                        title: item.displayTitle,
                        dayOfWeek: primary.dayOfWeek,
                        sessionBand: primary.sessionBand,
                        startPeriod: slots.map(\.startPeriod).min() ?? primary.startPeriod,
                        endPeriod: slots.map(\.endPeriod).max() ?? primary.endPeriod,
                        visualKind: primary.visualKind,
                        practiceGroup: primary.practiceGroup,
                        roomName: primary.roomName,
                        lecturerName: primary.lecturerName,
                        startDate: minStart,
                        endDate: maxEnd,
                        totalSessions: totalSessions,
                        isPreview: false
                    )
                )
            }
        }

        // Cross-check conflicts among existing entries themselves
        var resolvedBase = base.map { entry -> WeeklyGridEntry in
            let collisions = base
                .filter { $0.id != entry.id && $0.courseClassCode != entry.courseClassCode && entry.overlaps(with: $0) }
                .map { "\($0.title) (\($0.periodText))" }
            guard !collisions.isEmpty else { return entry }
            return WeeklyGridEntry(
                id: entry.id,
                courseClassCode: entry.courseClassCode,
                title: entry.title,
                dayOfWeek: entry.dayOfWeek,
                sessionBand: entry.sessionBand,
                startPeriod: entry.startPeriod,
                endPeriod: entry.endPeriod,
                visualKind: entry.visualKind,
                practiceGroup: entry.practiceGroup,
                roomName: entry.roomName,
                lecturerName: entry.lecturerName,
                startDate: entry.startDate,
                endDate: entry.endDate,
                totalSessions: entry.totalSessions,
                isPreview: false,
                conflictsWithTitles: Array(Set(collisions)).sorted()
            )
        }

        // Overlay preview class (excluding the transfer source class if transferring)
        if let previewClass {
            let excludedCode = previewClass.transferFromCourseClassCode?.uppercased()
            let previewSlots = previewClass.effectiveSlots(for: previewPracticeGroup)
                .filter { (2...8).contains($0.dayOfWeek) }
            for (idx, slot) in previewSlots.enumerated() {
                let candidate = WeeklyGridEntry(
                    id: "preview-\(previewClass.code)-\(idx)-\(slot.id)",
                    courseClassCode: previewClass.code,
                    title: previewClass.displayTitle,
                    dayOfWeek: slot.dayOfWeek,
                    sessionBand: slot.sessionBand,
                    startPeriod: slot.startPeriod,
                    endPeriod: slot.endPeriod,
                    visualKind: slot.visualKind,
                    practiceGroup: slot.practiceGroup ?? previewPracticeGroup,
                    roomName: slot.roomName,
                    lecturerName: slot.lecturerName,
                    startDate: slot.startDate,
                    endDate: slot.endDate,
                    totalSessions: slot.sessionCount,
                    isPreview: true
                )
                let collisions = resolvedBase
                    .filter { existing in
                        if let excludedCode, existing.courseClassCode.uppercased() == excludedCode { return false }
                        if existing.courseClassCode.uppercased() == previewClass.code.uppercased() { return false }
                        return candidate.overlaps(with: existing)
                    }
                    .map { "\($0.title) (\($0.periodText))" }
                resolvedBase.append(
                    WeeklyGridEntry(
                        id: candidate.id,
                        courseClassCode: candidate.courseClassCode,
                        title: candidate.title,
                        dayOfWeek: candidate.dayOfWeek,
                        sessionBand: candidate.sessionBand,
                        startPeriod: candidate.startPeriod,
                        endPeriod: candidate.endPeriod,
                        visualKind: candidate.visualKind,
                        practiceGroup: candidate.practiceGroup,
                        roomName: candidate.roomName,
                        lecturerName: candidate.lecturerName,
                        startDate: candidate.startDate,
                        endDate: candidate.endDate,
                        totalSessions: candidate.totalSessions,
                        isPreview: true,
                        conflictsWithTitles: Array(Set(collisions)).sorted()
                    )
                )
            }
        }

        return resolvedBase.sorted { lhs, rhs in
            if lhs.dayOfWeek != rhs.dayOfWeek { return lhs.dayOfWeek < rhs.dayOfWeek }
            if lhs.startPeriod != rhs.startPeriod { return lhs.startPeriod < rhs.startPeriod }
            if lhs.isPreview != rhs.isPreview { return !lhs.isPreview }
            return lhs.courseClassCode < rhs.courseClassCode
        }
    }

    public init(
        semesterId: String,
        semesterName: String,
        student: CourseRegistrationStudent,
        window: CourseRegistrationWindow,
        accessPolicy: CourseRegistrationAccessPolicy? = nil,
        registeredCredits: Int = 0,
        courses: [RegistrableCourse] = [],
        availableClasses: [RegistrableCourseClass] = [],
        activeEnrollments: [ActiveCourseEnrollment] = [],
        recentEvents: [CourseRegistrationEvent] = []
    ) {
        self.semesterId = semesterId
        self.semesterName = semesterName
        self.student = student
        self.window = window
        self.accessPolicy = accessPolicy
        self.registeredCredits = registeredCredits
        self.courses = courses
        self.availableClasses = availableClasses
        self.activeEnrollments = activeEnrollments
        self.recentEvents = recentEvents
    }
}

public enum CourseRegistrationError: Error, LocalizedError, Equatable, Sendable {
    case notOpen(String)
    case rateLimited(message: String, retryAfterSeconds: Int)
    case unavailable(String)
    case rejected(String)
    case unauthorized(String)

    public var errorDescription: String? {
        switch self {
        case let .notOpen(msg), let .rateLimited(msg, _), let .unavailable(msg), let .rejected(msg), let .unauthorized(msg):
            return msg
        }
    }

    public var retryAfterSeconds: Int? {
        if case let .rateLimited(_, seconds) = self { return seconds }
        return nil
    }
}

// MARK: - Framework Program (/course-registration/framework-program)

public struct FrameworkProgramCourse: Codable, Hashable, Sendable, Identifiable {
    public let code: String
    public let name: String
    public let credits: Int
    public let theoryHours: Int
    public let practiceHours: Int
    public let isRequired: Bool
    public let electiveGroup: String?
    public let mandatoryCreditsOfGroup: Int?
    public let passed: Bool?
    public let hasRegistration: Bool
    public let bestScore: Double?
    public let countsTowardCumulativeAverage: Bool
    public let priorCourseText: String?
    public let prerequisiteText: String?
    public let parallelCourseText: String?

    public var id: String { "\(code)-\(name)-\(isRequired ? "req" : "el")" }

    public var isStudied: Bool {
        hasRegistration || passed != nil || bestScore != nil
    }

    public var status: String {
        if passed == true { return "passed" }
        if passed == false { return "failed" }
        return isStudied ? "studying" : "pending"
    }

    public init(
        code: String,
        name: String,
        credits: Int,
        theoryHours: Int = 0,
        practiceHours: Int = 0,
        isRequired: Bool = true,
        electiveGroup: String? = nil,
        mandatoryCreditsOfGroup: Int? = nil,
        passed: Bool? = nil,
        hasRegistration: Bool = false,
        bestScore: Double? = nil,
        countsTowardCumulativeAverage: Bool = true,
        priorCourseText: String? = nil,
        prerequisiteText: String? = nil,
        parallelCourseText: String? = nil
    ) {
        self.code = code
        self.name = name
        self.credits = credits
        self.theoryHours = theoryHours
        self.practiceHours = practiceHours
        self.isRequired = isRequired
        self.electiveGroup = electiveGroup
        self.mandatoryCreditsOfGroup = mandatoryCreditsOfGroup
        self.passed = passed
        self.hasRegistration = hasRegistration
        self.bestScore = bestScore
        self.countsTowardCumulativeAverage = countsTowardCumulativeAverage
        self.priorCourseText = priorCourseText
        self.prerequisiteText = prerequisiteText
        self.parallelCourseText = parallelCourseText
    }
}

public struct FrameworkProgramSemester: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let semesterNumber: Int
    public let label: String
    public let totalCredits: Int
    public let requiredCredits: Int
    public let electiveCredits: Int
    public let requiredCourses: [FrameworkProgramCourse]
    public let electiveCourses: [FrameworkProgramCourse]

    public var allCourses: [FrameworkProgramCourse] {
        requiredCourses + electiveCourses
    }

    public var completedCredits: Int {
        allCourses.filter { $0.passed == true }.reduce(0) { $0 + $1.credits }
    }

    public var failedCount: Int {
        allCourses.filter { $0.passed == false }.count
    }

    public init(
        id: String,
        semesterNumber: Int,
        label: String,
        totalCredits: Int = 0,
        requiredCredits: Int = 0,
        electiveCredits: Int = 0,
        requiredCourses: [FrameworkProgramCourse] = [],
        electiveCourses: [FrameworkProgramCourse] = []
    ) {
        self.id = id
        self.semesterNumber = semesterNumber
        self.label = label
        self.totalCredits = totalCredits
        self.requiredCredits = requiredCredits
        self.electiveCredits = electiveCredits
        self.requiredCourses = requiredCourses
        self.electiveCourses = electiveCourses
    }
}

public struct FrameworkProgram: Codable, Hashable, Sendable {
    public let programCode: String?
    public let programName: String
    public let majorName: String?
    public let specializationName: String?
    public let cohortYear: String?
    public let totalCredits: Int
    public let totalRequiredCredits: Int
    public let totalElectiveCredits: Int
    public let earnedCredits: Int
    public let currentCurriculumSemesterNumber: Int?
    public let semesters: [FrameworkProgramSemester]

    public var progressFraction: Double {
        guard totalCredits > 0 else { return 0 }
        return min(max(Double(earnedCredits) / Double(totalCredits), 0), 1)
    }

    public init(
        programCode: String? = nil,
        programName: String,
        majorName: String? = nil,
        specializationName: String? = nil,
        cohortYear: String? = nil,
        totalCredits: Int = 0,
        totalRequiredCredits: Int = 0,
        totalElectiveCredits: Int = 0,
        earnedCredits: Int = 0,
        currentCurriculumSemesterNumber: Int? = nil,
        semesters: [FrameworkProgramSemester] = []
    ) {
        self.programCode = programCode
        self.programName = programName
        self.majorName = majorName
        self.specializationName = specializationName
        self.cohortYear = cohortYear
        self.totalCredits = totalCredits
        self.totalRequiredCredits = totalRequiredCredits
        self.totalElectiveCredits = totalElectiveCredits
        self.earnedCredits = earnedCredits
        self.currentCurriculumSemesterNumber = currentCurriculumSemesterNumber
        self.semesters = semesters
    }
}

// MARK: - Full-Semester Progress Schedule (/study/progress-schedule)

public struct AcademicSemesterOption: Codable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public let isActive: Bool

    public init(id: Int, name: String, isActive: Bool) {
        self.id = id
        self.name = name
        self.isActive = isActive
    }
}

public enum RegisteredSectionScheduleState: String, Codable, Hashable, Sendable {
    case scheduled = "SCHEDULED"
    case pending = "PENDING"
    case notScheduledWithMeetings = "NOT_SCHEDULED_WITH_MEETINGS"
    case notScheduled = "NOT_SCHEDULED"

    public init(rawPortalValue: String?) {
        switch rawPortalValue?.trim().uppercased() {
        case "SCHEDULED": self = .scheduled
        case "PENDING": self = .pending
        case "NOT_SCHEDULED_WITH_MEETINGS": self = .notScheduledWithMeetings
        default: self = .notScheduled
        }
    }

    public func badgeLabel(language: AppLanguage) -> String {
        let isVI = language == .vi
        switch self {
        case .scheduled: return isVI ? "Đã xếp lịch" : "Scheduled"
        case .pending: return isVI ? "Chưa xếp lịch" : "Pending Schedule"
        case .notScheduledWithMeetings: return isVI ? "Không xếp lịch · có buổi gặp" : "Meetings Only"
        case .notScheduled: return isVI ? "Không xếp lịch" : "Unscheduled"
        }
    }
}

public struct RegisteredCourseSection: Codable, Hashable, Sendable, Identifiable {
    public let courseSectionId: Int
    public let courseSectionCode: String
    public let courseCode: String
    public let subjectCode: String
    public let subjectName: String
    public let credits: Int
    public let classCode: String
    public let sectionType: RegisteredSectionScheduleState
    public let progressStartDate: String?
    public let progressEndDate: String?
    public let meetingCount: Int
    public let lecturerDisplay: String?

    public var id: String { "\(courseSectionId)-\(courseSectionCode)" }

    public init(
        courseSectionId: Int,
        courseSectionCode: String,
        courseCode: String,
        subjectCode: String,
        subjectName: String,
        credits: Int,
        classCode: String,
        sectionType: RegisteredSectionScheduleState = .scheduled,
        progressStartDate: String? = nil,
        progressEndDate: String? = nil,
        meetingCount: Int = 0,
        lecturerDisplay: String? = nil
    ) {
        self.courseSectionId = courseSectionId
        self.courseSectionCode = courseSectionCode
        self.courseCode = courseCode
        self.subjectCode = subjectCode
        self.subjectName = subjectName
        self.credits = credits
        self.classCode = classCode
        self.sectionType = sectionType
        self.progressStartDate = progressStartDate
        self.progressEndDate = progressEndDate
        self.meetingCount = meetingCount
        self.lecturerDisplay = lecturerDisplay
    }
}

public struct SemesterScheduleBlock: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let isClassSchedule: Bool
    public let isTheory: Bool
    public let classCode: String
    public let subjectCode: String
    public let classGroupCode: String
    public let classGroupId: Int
    public let subjectName: String
    public let group: String?
    public let dayOfWeek: Int // 2...8
    public let periodFrom: Int
    public let periodTo: Int
    public let startDate: String // yyyy-MM-dd
    public let endDate: String
    public let capacity: Int
    public let scheduleType: String
    public let roomCode: String?
    public let roomName: String?
    public let lecturerName: String?
    public let note: String?
    public let credits: Int
    public let examTime: String?
    public let examDuration: Int?
    public let examTypeName: String?
    public let examSessionStatus: String?
    public let examSeatNumber: String?
    public let isSkillBasedExam: Bool
    public let examSkillName: String?

    public var visualKind: ScheduleVisualKind {
        if !isClassSchedule { return .exam }
        let room = roomName ?? roomCode ?? ""
        if room.localizedCaseInsensitiveContains("online") { return .online }
        return isTheory ? .theory : .practice
    }

    public var displayRoomCode: String? {
        RoomCodeNormalizer.displayCode(for: roomName ?? roomCode)
    }

    public var isCancelledExam: Bool {
        guard !isClassSchedule, let s = examSessionStatus?.trim().lowercased() else { return false }
        return s == "cancelled" || s == "canceled"
    }

    public var periodRangeLabel: String {
        if !isClassSchedule, let examTime, !examTime.isEmpty {
            return examTime
        }
        guard periodFrom > 0 else { return "—" }
        return periodFrom == periodTo ? "T\(periodFrom)" : "T\(periodFrom)–\(periodTo)"
    }

    public var sessionBand: ScheduleSessionBand {
        if periodFrom > 0 {
            return ScheduleSessionBand.from(startPeriod: periodFrom)
        }
        if let examTime, let hour = Int(examTime.prefix(2)) {
            if hour < 12 { return .morning }
            if hour < 18 { return .afternoon }
            return .evening
        }
        return .morning
    }

    public func overlapsInSchedule(with other: SemesterScheduleBlock) -> Bool {
        guard isClassSchedule && other.isClassSchedule else { return false }
        guard classGroupCode != other.classGroupCode else { return false }
        guard dayOfWeek == other.dayOfWeek, periodFrom > 0, other.periodFrom > 0 else { return false }
        guard periodFrom <= other.periodTo && other.periodFrom <= periodTo else { return false }
        let s1 = String(startDate.prefix(10))
        let e1 = String((endDate.isEmpty ? startDate : endDate).prefix(10))
        let s2 = String(other.startDate.prefix(10))
        let e2 = String((other.endDate.isEmpty ? other.startDate : other.endDate).prefix(10))
        if s1.count == 10, e1.count == 10, s2.count == 10, e2.count == 10 {
            return s1 <= e2 && s2 <= e1
        }
        return true
    }

    public init(
        id: String,
        isClassSchedule: Bool,
        isTheory: Bool,
        classCode: String,
        subjectCode: String,
        classGroupCode: String,
        classGroupId: Int = 0,
        subjectName: String,
        group: String? = nil,
        dayOfWeek: Int,
        periodFrom: Int,
        periodTo: Int,
        startDate: String,
        endDate: String,
        capacity: Int = 0,
        scheduleType: String = "",
        roomCode: String? = nil,
        roomName: String? = nil,
        lecturerName: String? = nil,
        note: String? = nil,
        credits: Int = 0,
        examTime: String? = nil,
        examDuration: Int? = nil,
        examTypeName: String? = nil,
        examSessionStatus: String? = nil,
        examSeatNumber: String? = nil,
        isSkillBasedExam: Bool = false,
        examSkillName: String? = nil
    ) {
        self.id = id
        self.isClassSchedule = isClassSchedule
        self.isTheory = isTheory
        self.classCode = classCode
        self.subjectCode = subjectCode
        self.classGroupCode = classGroupCode
        self.classGroupId = classGroupId
        self.subjectName = subjectName
        self.group = group
        self.dayOfWeek = dayOfWeek
        self.periodFrom = periodFrom
        self.periodTo = max(periodFrom, periodTo)
        self.startDate = startDate
        self.endDate = endDate
        self.capacity = capacity
        self.scheduleType = scheduleType
        self.roomCode = roomCode
        self.roomName = roomName
        self.lecturerName = lecturerName
        self.note = note
        self.credits = credits
        self.examTime = examTime
        self.examDuration = examDuration
        self.examTypeName = examTypeName
        self.examSessionStatus = examSessionStatus
        self.examSeatNumber = examSeatNumber
        self.isSkillBasedExam = isSkillBasedExam
        self.examSkillName = examSkillName
    }
}

public struct SemesterCourseProgressGroup: Hashable, Sendable, Identifiable {
    public let courseSectionCode: String
    public let courseSectionId: Int
    public let subjectName: String
    public let subjectCode: String
    public let credits: Int
    public let classCode: String
    public let lecturerDisplay: String?
    public let sectionType: RegisteredSectionScheduleState
    public let progressStartDate: String?
    public let progressEndDate: String?
    public let meetingCount: Int
    public let classBlocks: [SemesterScheduleBlock]
    public let examBlocks: [SemesterScheduleBlock]

    public var id: String { courseSectionCode.isEmpty ? "\(courseSectionId)-\(subjectName)" : courseSectionCode }
}

public struct SemesterProgressOverview: Codable, Hashable, Sendable {
    public let semesters: [AcademicSemesterOption]
    public let selectedSemester: AcademicSemesterOption?
    public let classBlocks: [SemesterScheduleBlock]
    public let examBlocks: [SemesterScheduleBlock]
    public let registeredSections: [RegisteredCourseSection]
    public let hasTuitionExtension: Bool
    public let hasPaidAllTuition: Bool
    public let extendedCourseSectionCount: Int

    public var totalCredits: Int {
        if !registeredSections.isEmpty {
            return registeredSections.reduce(0) { $0 + $1.credits }
        }
        var seen: [String: Int] = [:]
        for b in classBlocks where seen[b.classGroupCode] == nil {
            seen[b.classGroupCode] = b.credits
        }
        return seen.values.reduce(0, +)
    }

    public var totalCourseCount: Int {
        if !registeredSections.isEmpty { return registeredSections.count }
        return Set(classBlocks.map(\.classGroupCode)).count
    }

    public func groupedCourses() -> [SemesterCourseProgressGroup] {
        var blocksByCode = Dictionary(grouping: classBlocks) { $0.classGroupCode.uppercased() }
        var examsByCode = Dictionary(grouping: examBlocks) { $0.classGroupCode.uppercased() }
        var groups: [SemesterCourseProgressGroup] = []
        var visited = Set<String>()

        for sec in registeredSections {
            let key = sec.courseSectionCode.uppercased()
            visited.insert(key)
            let cBlocks = (blocksByCode.removeValue(forKey: key) ?? []).sorted { lhs, rhs in
                if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
                if lhs.dayOfWeek != rhs.dayOfWeek { return lhs.dayOfWeek < rhs.dayOfWeek }
                return lhs.periodFrom < rhs.periodFrom
            }
            let eBlocks = (examsByCode.removeValue(forKey: key) ?? []).sorted { $0.startDate < $1.startDate }
            groups.append(
                SemesterCourseProgressGroup(
                    courseSectionCode: sec.courseSectionCode,
                    courseSectionId: sec.courseSectionId,
                    subjectName: sec.subjectName,
                    subjectCode: sec.subjectCode,
                    credits: sec.credits,
                    classCode: sec.classCode,
                    lecturerDisplay: sec.lecturerDisplay ?? cBlocks.first?.lecturerName,
                    sectionType: sec.sectionType,
                    progressStartDate: sec.progressStartDate,
                    progressEndDate: sec.progressEndDate,
                    meetingCount: sec.meetingCount,
                    classBlocks: cBlocks,
                    examBlocks: eBlocks
                )
            )
        }

        // Any schedule blocks whose course section wasn't listed in registeredSections
        for (key, cBlocks) in blocksByCode where !visited.contains(key) {
            guard let first = cBlocks.first else { continue }
            let eBlocks = (examsByCode.removeValue(forKey: key) ?? []).sorted { $0.startDate < $1.startDate }
            groups.append(
                SemesterCourseProgressGroup(
                    courseSectionCode: first.classGroupCode,
                    courseSectionId: first.classGroupId,
                    subjectName: first.subjectName,
                    subjectCode: first.subjectCode,
                    credits: first.credits,
                    classCode: first.classCode,
                    lecturerDisplay: first.lecturerName,
                    sectionType: .scheduled,
                    progressStartDate: cBlocks.map(\.startDate).min(),
                    progressEndDate: cBlocks.map(\.endDate).max(),
                    meetingCount: cBlocks.count,
                    classBlocks: cBlocks.sorted { $0.startDate < $1.startDate },
                    examBlocks: eBlocks
                )
            )
        }

        return groups.sorted { lhs, rhs in
            if (lhs.classBlocks.isEmpty) != (rhs.classBlocks.isEmpty) { return !lhs.classBlocks.isEmpty }
            return lhs.subjectName.localizedCompare(rhs.subjectName) == .orderedAscending
        }
    }

    /// Converts semester schedule blocks into WeeklyGridEntry tiles with automatic overlap detection.
    public func weeklyGridEntries() -> [WeeklyGridEntry] {
        let grouped = Dictionary(grouping: classBlocks.filter { (2...8).contains($0.dayOfWeek) && $0.periodFrom > 0 }) { block in
            "\(block.classGroupCode)|\(block.dayOfWeek)|\(block.sessionBand.rawValue)|\(block.visualKind.rawValue)"
        }
        var rawEntries: [WeeklyGridEntry] = []
        for (key, blocks) in grouped {
            guard let primary = blocks.sorted(by: { $0.startDate < $1.startDate }).first else { continue }
            rawEntries.append(
                WeeklyGridEntry(
                    id: key,
                    courseClassCode: primary.classGroupCode,
                    title: primary.subjectName,
                    dayOfWeek: primary.dayOfWeek,
                    sessionBand: primary.sessionBand,
                    startPeriod: blocks.map(\.periodFrom).min() ?? primary.periodFrom,
                    endPeriod: blocks.map(\.periodTo).max() ?? primary.periodTo,
                    visualKind: primary.visualKind,
                    practiceGroup: primary.group.flatMap(Int.init),
                    roomName: primary.displayRoomCode ?? primary.roomName ?? primary.roomCode,
                    lecturerName: primary.lecturerName,
                    startDate: blocks.map(\.startDate).min(),
                    endDate: blocks.map(\.endDate).max(),
                    totalSessions: blocks.count,
                    isPreview: false
                )
            )
        }

        return rawEntries.map { entry in
            let collisions = rawEntries
                .filter { $0.id != entry.id && $0.courseClassCode != entry.courseClassCode && entry.overlaps(with: $0) }
                .map { "\($0.title) (\($0.periodText))" }
            guard !collisions.isEmpty else { return entry }
            return WeeklyGridEntry(
                id: entry.id,
                courseClassCode: entry.courseClassCode,
                title: entry.title,
                dayOfWeek: entry.dayOfWeek,
                sessionBand: entry.sessionBand,
                startPeriod: entry.startPeriod,
                endPeriod: entry.endPeriod,
                visualKind: entry.visualKind,
                practiceGroup: entry.practiceGroup,
                roomName: entry.roomName,
                lecturerName: entry.lecturerName,
                startDate: entry.startDate,
                endDate: entry.endDate,
                totalSessions: entry.totalSessions,
                isPreview: false,
                conflictsWithTitles: Array(Set(collisions)).sorted()
            )
        }.sorted { lhs, rhs in
            if lhs.dayOfWeek != rhs.dayOfWeek { return lhs.dayOfWeek < rhs.dayOfWeek }
            if lhs.startPeriod != rhs.startPeriod { return lhs.startPeriod < rhs.startPeriod }
            return lhs.title < rhs.title
        }
    }

    public init(
        semesters: [AcademicSemesterOption] = [],
        selectedSemester: AcademicSemesterOption? = nil,
        classBlocks: [SemesterScheduleBlock] = [],
        examBlocks: [SemesterScheduleBlock] = [],
        registeredSections: [RegisteredCourseSection] = [],
        hasTuitionExtension: Bool = false,
        hasPaidAllTuition: Bool = true,
        extendedCourseSectionCount: Int = 0
    ) {
        self.semesters = semesters
        self.selectedSemester = selectedSemester
        self.classBlocks = classBlocks
        self.examBlocks = examBlocks
        self.registeredSections = registeredSections
        self.hasTuitionExtension = hasTuitionExtension
        self.hasPaidAllTuition = hasPaidAllTuition
        self.extendedCourseSectionCount = extendedCourseSectionCount
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }

    func trim() -> String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
