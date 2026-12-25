import Foundation

// MARK: - Registration window & options

public struct SVSemesterOption: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public enum SVRegistrationType: Int, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case new = 1
    case retake = 2
    case improvement = 3

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .new: "Học mới"
        case .retake: "Học lại"
        case .improvement: "Học cải thiện"
        }
    }

    public var shortLabel: String {
        switch self {
        case .new: "Mới"
        case .retake: "Lại"
        case .improvement: "Cải thiện"
        }
    }
}

public struct SVWindowCheck: Codable, Hashable, Sendable {
    public let code: String
    public let message: String?

    public var isOpen: Bool { code == "00" }

    public init(code: String, message: String?) {
        self.code = code
        self.message = message
    }
}

// MARK: - Registrable courses & classes

public struct SVPrerequisite: Codable, Hashable, Sendable, Identifiable {
    public let code: String
    public let name: String?
    public let kind: String?

    public var id: String { "\(code):\(kind ?? "")" }

    public init(code: String, name: String? = nil, kind: String? = nil) {
        self.code = code
        self.name = name
        self.kind = kind
    }
}

public struct SVCourseOption: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let subjectCode: String
    public let courseCodes: [String]
    public let masterCourseCode: String?
    public let code: String
    public let name: String
    public let credits: Int
    public let isRequired: Bool
    public let prerequisiteText: String?
    public let prerequisites: [SVPrerequisite]

    public init(
        id: String,
        subjectCode: String,
        courseCodes: [String],
        masterCourseCode: String?,
        code: String,
        name: String,
        credits: Int,
        isRequired: Bool,
        prerequisiteText: String?,
        prerequisites: [SVPrerequisite]
    ) {
        self.id = id
        self.subjectCode = subjectCode
        self.courseCodes = courseCodes
        self.masterCourseCode = masterCourseCode
        self.code = code
        self.name = name
        self.credits = credits
        self.isRequired = isRequired
        self.prerequisiteText = prerequisiteText
        self.prerequisites = prerequisites
    }
}

public struct SVClassSection: Codable, Hashable, Sendable, Identifiable {
    public let guid: String
    public let masterCourseCode: String?
    public let courseName: String
    public let statusText: String
    public let isLocked: Bool
    public let classCode: String
    public let enrolledCount: Int?
    public let maxSeats: Int?

    public var id: String { guid }

    public var seatsRemaining: Int? {
        guard let enrolledCount, let maxSeats else { return nil }
        return max(0, maxSeats - enrolledCount)
    }

    public init(
        guid: String,
        masterCourseCode: String?,
        courseName: String,
        statusText: String,
        isLocked: Bool,
        classCode: String,
        enrolledCount: Int?,
        maxSeats: Int?
    ) {
        self.guid = guid
        self.masterCourseCode = masterCourseCode
        self.courseName = courseName
        self.statusText = statusText
        self.isLocked = isLocked
        self.classCode = classCode
        self.enrolledCount = enrolledCount
        self.maxSeats = maxSeats
    }
}

public struct SVScheduleSlot: Codable, Hashable, Sendable, Identifiable {
    public let sessionType: String
    public let dayOfWeek: Int?
    public let startPeriod: Int?
    public let endPeriod: Int?
    public let campus: String?
    public let building: String?
    public let room: String?
    public let lecturer: String?
    public let startDate: String?
    public let endDate: String?
    public let practiceGroup: Int?
    public let rawSchedule: String

    public var id: String {
        "\(sessionType)-\(dayOfWeek ?? 0)-\(startPeriod ?? 0)-\(endPeriod ?? 0)-\(room ?? "")-\(startDate ?? "")-\(practiceGroup ?? 0)"
    }

    public var dayLabel: String {
        guard let dayOfWeek else { return "" }
        return Self.dayNames[dayOfWeek] ?? "Thứ \(dayOfWeek)"
    }

    public var periodLabel: String {
        guard let startPeriod, let endPeriod else { return "" }
        return startPeriod == endPeriod ? "Tiết \(startPeriod)" : "Tiết \(startPeriod) – \(endPeriod)"
    }

    public var locationLabel: String {
        [room, building].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    public var dateRangeLabel: String {
        guard let startDate, !startDate.isEmpty else { return "" }
        if let endDate, !endDate.isEmpty, endDate != startDate {
            return "\(startDate) – \(endDate)"
        }
        return startDate
    }

    public static let dayNames: [Int: String] = [
        2: "Thứ 2", 3: "Thứ 3", 4: "Thứ 4", 5: "Thứ 5",
        6: "Thứ 6", 7: "Thứ 7", 8: "Chủ nhật",
    ]

    public init(
        sessionType: String,
        dayOfWeek: Int?,
        startPeriod: Int?,
        endPeriod: Int?,
        campus: String?,
        building: String?,
        room: String?,
        lecturer: String?,
        startDate: String?,
        endDate: String?,
        practiceGroup: Int?,
        rawSchedule: String
    ) {
        self.sessionType = sessionType
        self.dayOfWeek = dayOfWeek
        self.startPeriod = startPeriod
        self.endPeriod = endPeriod
        self.campus = campus
        self.building = building
        self.room = room
        self.lecturer = lecturer
        self.startDate = startDate
        self.endDate = endDate
        self.practiceGroup = practiceGroup
        self.rawSchedule = rawSchedule
    }
}

public struct SVClassSectionDetail: Codable, Hashable, Sendable, Identifiable {
    public let guid: String
    public let masterCourseCode: String?
    public let statusText: String?
    public let isLocked: Bool
    public let maxSeats: Int?
    public let slots: [SVScheduleSlot]
    public let requiresPracticeGroup: Bool
    public let practiceGroups: [Int]
    public let canEnroll: Bool

    public var id: String { guid }

    public init(
        guid: String,
        masterCourseCode: String?,
        statusText: String?,
        isLocked: Bool,
        maxSeats: Int?,
        slots: [SVScheduleSlot],
        requiresPracticeGroup: Bool,
        practiceGroups: [Int],
        canEnroll: Bool
    ) {
        self.guid = guid
        self.masterCourseCode = masterCourseCode
        self.statusText = statusText
        self.isLocked = isLocked
        self.maxSeats = maxSeats
        self.slots = slots
        self.requiresPracticeGroup = requiresPracticeGroup
        self.practiceGroups = practiceGroups
        self.canEnroll = canEnroll
    }
}

// MARK: - Enrolled courses

public struct SVEnrolledCourse: Codable, Hashable, Sendable, Identifiable {
    public let enrollmentID: String
    public let enrollmentGUID: String
    public let scheduleGUID: String?
    public let classCode: String
    public let name: String
    public let expectedClass: String?
    public let credits: Int
    public let practiceGroup: String?
    public let tuition: Double?
    public let paymentDeadline: String?
    public let isPaid: Bool
    public let registrationStatus: String?
    public let registeredDate: String?
    public let classStatus: String?
    public let canCancel: Bool

    public var id: String { enrollmentGUID.isEmpty ? enrollmentID : enrollmentGUID }

    public init(
        enrollmentID: String,
        enrollmentGUID: String,
        scheduleGUID: String?,
        classCode: String,
        name: String,
        expectedClass: String?,
        credits: Int,
        practiceGroup: String?,
        tuition: Double?,
        paymentDeadline: String?,
        isPaid: Bool,
        registrationStatus: String?,
        registeredDate: String?,
        classStatus: String?,
        canCancel: Bool
    ) {
        self.enrollmentID = enrollmentID
        self.enrollmentGUID = enrollmentGUID
        self.scheduleGUID = scheduleGUID
        self.classCode = classCode
        self.name = name
        self.expectedClass = expectedClass
        self.credits = credits
        self.practiceGroup = practiceGroup
        self.tuition = tuition
        self.paymentDeadline = paymentDeadline
        self.isPaid = isPaid
        self.registrationStatus = registrationStatus
        self.registeredDate = registeredDate
        self.classStatus = classStatus
        self.canCancel = canCancel
    }
}

public struct SVEnrollmentSummary: Codable, Hashable, Sendable {
    public let totalCredits: Int
    public let totalTuition: Double?
    public let courses: [SVEnrolledCourse]

    public init(totalCredits: Int, totalTuition: Double?, courses: [SVEnrolledCourse]) {
        self.totalCredits = totalCredits
        self.totalTuition = totalTuition
        self.courses = courses
    }
}

// MARK: - Curriculum framework (Chương trình khung)

public enum SVFrameworkCourseResult: String, Codable, Hashable, Sendable {
    case passed
    case failed
    case studying
    case pending
}

public struct SVFrameworkCourse: Codable, Hashable, Sendable, Identifiable {
    public let code: String
    public let name: String
    public let credits: Int
    public let theoryHours: Int
    public let practiceHours: Int
    public let prerequisiteText: String?
    public let electiveGroup: String?
    public let requiredGroupCredits: Int?
    public let result: SVFrameworkCourseResult
    public let countsForGPA: Bool

    public var id: String { code }

    public init(
        code: String,
        name: String,
        credits: Int,
        theoryHours: Int,
        practiceHours: Int,
        prerequisiteText: String?,
        electiveGroup: String?,
        requiredGroupCredits: Int?,
        result: SVFrameworkCourseResult,
        countsForGPA: Bool
    ) {
        self.code = code
        self.name = name
        self.credits = credits
        self.theoryHours = theoryHours
        self.practiceHours = practiceHours
        self.prerequisiteText = prerequisiteText
        self.electiveGroup = electiveGroup
        self.requiredGroupCredits = requiredGroupCredits
        self.result = result
        self.countsForGPA = countsForGPA
    }
}

public struct SVFrameworkGroup: Codable, Hashable, Sendable, Identifiable {
    public let title: String
    public let credits: Int
    public let courses: [SVFrameworkCourse]

    public var id: String { title }

    public init(title: String, credits: Int, courses: [SVFrameworkCourse]) {
        self.title = title
        self.credits = credits
        self.courses = courses
    }
}

public struct SVFrameworkSemester: Codable, Hashable, Sendable, Identifiable {
    public let number: Int
    public var credits: Int
    public var groups: [SVFrameworkGroup]

    public var id: String { "sem-\(number)" }
    public var title: String { "Học kỳ \(number)" }
    public var courses: [SVFrameworkCourse] { groups.flatMap(\.courses) }
    public var passedCredits: Int {
        courses.reduce(0) { $0 + ($1.result == .passed ? $1.credits : 0) }
    }

    public init(number: Int, credits: Int, groups: [SVFrameworkGroup]) {
        self.number = number
        self.credits = credits
        self.groups = groups
    }
}

public struct SVFrameworkProgram: Codable, Hashable, Sendable {
    public let totalCredits: Int
    public let totalRequiredCredits: Int
    public let totalElectiveCredits: Int
    public let semesters: [SVFrameworkSemester]

    public var earnedCredits: Int {
        semesters.reduce(0) { $0 + $1.passedCredits }
    }

    public init(
        totalCredits: Int,
        totalRequiredCredits: Int,
        totalElectiveCredits: Int,
        semesters: [SVFrameworkSemester]
    ) {
        self.totalCredits = totalCredits
        self.totalRequiredCredits = totalRequiredCredits
        self.totalElectiveCredits = totalElectiveCredits
        self.semesters = semesters
    }
}
