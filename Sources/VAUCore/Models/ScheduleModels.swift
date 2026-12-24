import Foundation

public struct SemesterInfo: Codable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let name: String
    public let academicYear: String
    public let startDate: Date?
    public let endDate: Date?
    public let isActive: Bool

    public init(
        id: Int,
        name: String,
        academicYear: String,
        startDate: Date? = nil,
        endDate: Date? = nil,
        isActive: Bool = false
    ) {
        self.id = id
        self.name = name
        self.academicYear = academicYear
        self.startDate = startDate
        self.endDate = endDate
        self.isActive = isActive
    }
}

public struct ExamMetadata: Codable, Hashable, Sendable {
    public let formatTitle: String?
    public let sitting: Int?
    public let seatNumber: String?
    public let durationMinutes: Int?
    public let isFinalExam: Bool
    public let notes: String?

    public init(
        formatTitle: String? = nil,
        sitting: Int? = nil,
        seatNumber: String? = nil,
        durationMinutes: Int? = nil,
        isFinalExam: Bool = true,
        notes: String? = nil
    ) {
        self.formatTitle = formatTitle
        self.sitting = sitting
        self.seatNumber = seatNumber
        self.durationMinutes = durationMinutes
        self.isFinalExam = isFinalExam
        self.notes = notes
    }
}

public enum ScheduleKind: Codable, Hashable, Sendable {
    case lesson
    case exam(ExamMetadata)

    public var isExam: Bool {
        if case .exam = self { return true }
        return false
    }

    public var examMetadata: ExamMetadata? {
        if case let .exam(metadata) = self {
            return metadata
        }
        return nil
    }
}

public struct ScheduleEntry: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let kind: ScheduleKind
    public let courseCode: String
    public let lmsCourseSectionID: String?
    public let subjectName: String
    public let roomCode: String?
    public let normalizedRoom: NormalizedRoomQuery?
    public let date: Date
    public let startPeriod: Int
    public let endPeriod: Int
    public let startTimeText: String?
    public let endTimeText: String?
    public let lecturerName: String?
    public let campusName: String?
    public let note: String?

    public init(
        id: String,
        kind: ScheduleKind,
        courseCode: String,
        lmsCourseSectionID: String? = nil,
        subjectName: String,
        roomCode: String? = nil,
        normalizedRoom: NormalizedRoomQuery? = nil,
        date: Date,
        startPeriod: Int,
        endPeriod: Int,
        startTimeText: String? = nil,
        endTimeText: String? = nil,
        lecturerName: String? = nil,
        campusName: String? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.courseCode = courseCode
        self.lmsCourseSectionID = lmsCourseSectionID
        self.subjectName = subjectName
        self.roomCode = roomCode
        self.normalizedRoom = normalizedRoom ?? roomCode.flatMap(RoomCodeNormalizer.normalize)
        self.date = date
        self.startPeriod = min(startPeriod, endPeriod)
        self.endPeriod = max(startPeriod, endPeriod)
        self.startTimeText = startTimeText
        self.endTimeText = endTimeText
        self.lecturerName = lecturerName
        self.campusName = campusName
        self.note = note
    }

    public var resolvedRoom: NormalizedRoomQuery? {
        roomCode.flatMap(RoomCodeNormalizer.normalize) ?? normalizedRoom
    }

    public var displayRoomCode: String? {
        RoomCodeNormalizer.displayCode(for: roomCode)
    }

    public var effectiveLMSCourseID: String? {
        let candidate = (lmsCourseSectionID ?? courseCode)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return candidate.isEmpty ? nil : candidate
    }

    public var periodRangeLabel: String {
        startPeriod == endPeriod ? "\(startPeriod)" : "\(startPeriod) - \(endPeriod)"
    }

    public func lmsCourseURL(using environment: AppEnvironment = .production) -> URL? {
        guard let courseID = effectiveLMSCourseID else { return nil }
        return environment.lmsCourseURL(courseSectionID: courseID)
    }
}
