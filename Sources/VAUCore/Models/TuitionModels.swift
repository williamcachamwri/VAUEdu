import Foundation

public enum TuitionStatus: String, Codable, Hashable, Sendable, CaseIterable {
    case paid
    case extensionActive
    case extensionExpired
    case paymentActive
    case paymentExpired
    case noDeadline
}

public struct TuitionSectionItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let courseSectionCode: String
    public let subjectCode: String
    public let subjectName: String
    public let isPaid: Bool
    public let hasTuitionExtension: Bool
    public let tuitionExtensionDate: Date?
    public let tuitionExtensionDeadline: Date?
    public let tuitionPaymentDeadline: Date?
    public let reasonText: String?

    public init(
        id: String,
        courseSectionCode: String,
        subjectCode: String,
        subjectName: String,
        isPaid: Bool,
        hasTuitionExtension: Bool = false,
        tuitionExtensionDate: Date? = nil,
        tuitionExtensionDeadline: Date? = nil,
        tuitionPaymentDeadline: Date? = nil,
        reasonText: String? = nil
    ) {
        self.id = id
        self.courseSectionCode = courseSectionCode
        self.subjectCode = subjectCode
        self.subjectName = subjectName
        self.isPaid = isPaid
        self.hasTuitionExtension = hasTuitionExtension
        self.tuitionExtensionDate = tuitionExtensionDate
        self.tuitionExtensionDeadline = tuitionExtensionDeadline
        self.tuitionPaymentDeadline = tuitionPaymentDeadline
        self.reasonText = reasonText
    }

    /// The cutoff for requesting an extension is separate from the due date.
    public var outstandingDeadline: Date? {
        guard !isPaid else { return nil }
        return hasTuitionExtension ? tuitionExtensionDate ?? tuitionPaymentDeadline : tuitionPaymentDeadline
    }

    public func status(asOf now: Date = Date()) -> TuitionStatus {
        if isPaid { return .paid }
        guard let deadline = outstandingDeadline else { return .noDeadline }
        if hasTuitionExtension, tuitionExtensionDate != nil {
            return now <= deadline ? .extensionActive : .extensionExpired
        }
        return now <= deadline ? .paymentActive : .paymentExpired
    }

    public func canEditExtension(asOf now: Date = Date()) -> Bool {
        guard !isPaid else { return false }
        if let deadline = tuitionExtensionDeadline {
            return now <= deadline
        }
        return true
    }
}

public struct TuitionOverview: Codable, Hashable, Sendable {
    public let studentCode: String
    public let externalTermID: Int
    public let semesterID: String
    public let semesterName: String
    public let hasTuitionExtension: Bool
    public let totalCourseSections: Int
    public let extendedCourseSectionCount: Int
    public let hasPaidAllTuition: Bool
    public let paidCourseSectionCount: Int
    public let courseSections: [TuitionSectionItem]

    public init(
        studentCode: String,
        externalTermID: Int,
        semesterID: String,
        semesterName: String,
        hasTuitionExtension: Bool,
        totalCourseSections: Int,
        extendedCourseSectionCount: Int,
        hasPaidAllTuition: Bool,
        paidCourseSectionCount: Int,
        courseSections: [TuitionSectionItem]
    ) {
        self.studentCode = studentCode
        self.externalTermID = externalTermID
        self.semesterID = semesterID
        self.semesterName = semesterName
        self.hasTuitionExtension = hasTuitionExtension
        self.totalCourseSections = totalCourseSections
        self.extendedCourseSectionCount = extendedCourseSectionCount
        self.hasPaidAllTuition = hasPaidAllTuition
        self.paidCourseSectionCount = paidCourseSectionCount
        self.courseSections = courseSections
    }
}

public struct TuitionExtensionUpdateItem: Codable, Hashable, Sendable {
    public let courseSectionCode: String
    public let tuitionExtensionDate: Date
    public let reasonText: String?

    public init(
        courseSectionCode: String,
        tuitionExtensionDate: Date,
        reasonText: String? = nil
    ) {
        self.courseSectionCode = courseSectionCode
        self.tuitionExtensionDate = tuitionExtensionDate
        self.reasonText = reasonText
    }

    /// Formats the extension timestamp in Vietnam (+07:00) matching vau.ipa _schoolIso8601.
    public func formattedSchoolISO8601Date() -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt
        let c = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: tuitionExtensionDate
        )
        let year = c.year ?? 1970
        let month = c.month ?? 1
        let day = c.day ?? 1
        let hour = c.hour ?? 0
        let minute = c.minute ?? 0
        let second = c.second ?? 0
        return String(
            format: "%04d-%02d-%02dT%02d:%02d:%02d+07:00",
            year,
            month,
            day,
            hour,
            minute,
            second
        )
    }
}

public struct TuitionExtensionUpdateResult: Codable, Hashable, Sendable {
    public let totalItems: Int
    public let updatedCount: Int
    public let message: String
    public let errors: [String]

    public init(
        totalItems: Int,
        updatedCount: Int,
        message: String,
        errors: [String] = []
    ) {
        self.totalItems = totalItems
        self.updatedCount = updatedCount
        self.message = message
        self.errors = errors
    }

    public var isSuccess: Bool {
        errors.isEmpty && updatedCount > 0
    }
}
