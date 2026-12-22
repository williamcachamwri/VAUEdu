import Foundation

public enum AttendanceStatus: Codable, Hashable, Sendable {
    case present
    case late(seconds: Int)
    case excused
    case absent
    case unmarked

    public var lateMinutes: Int? {
        guard case let .late(seconds) = self else { return nil }
        return max(1, (seconds + 59) / 60)
    }

    public var wireName: String {
        switch self {
        case .present: "Present"
        case .late: "Late"
        case .excused: "Excused"
        case .absent: "Absent"
        case .unmarked: "Unmarked"
        }
    }
}

public struct AttendanceStats: Codable, Hashable, Sendable {
    public let presentCount: Int
    public let lateCount: Int
    public let excusedCount: Int
    public let absentCount: Int
    public let unmarkedCount: Int
    public let reportedRate: Double?

    public init(
        presentCount: Int,
        lateCount: Int,
        excusedCount: Int,
        absentCount: Int,
        unmarkedCount: Int = 0,
        reportedRate: Double? = nil
    ) {
        self.presentCount = max(0, presentCount)
        self.lateCount = max(0, lateCount)
        self.excusedCount = max(0, excusedCount)
        self.absentCount = max(0, absentCount)
        self.unmarkedCount = max(0, unmarkedCount)
        self.reportedRate = reportedRate
    }

    public var totalMarkedSessions: Int {
        presentCount + lateCount + excusedCount + absentCount
    }

    public var totalSessions: Int {
        totalMarkedSessions + unmarkedCount
    }

    public var attendanceRate: Double {
        if let reportedRate {
            return min(max(reportedRate, 0), 1)
        }
        guard totalMarkedSessions > 0 else { return 1.0 }
        return Double(presentCount + lateCount) / Double(totalMarkedSessions)
    }
}

public struct AttendanceAuditEntry: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let timestamp: Date
    public let actorName: String
    public let previousStatus: AttendanceStatus?
    public let newStatus: AttendanceStatus
    public let note: String?

    public init(
        id: String,
        timestamp: Date,
        actorName: String,
        previousStatus: AttendanceStatus? = nil,
        newStatus: AttendanceStatus,
        note: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.actorName = actorName
        self.previousStatus = previousStatus
        self.newStatus = newStatus
        self.note = note
    }
}

public enum AttendanceComplaintStatus: String, Codable, Hashable, Sendable {
    case pending
    case approved
    case rejected
}

public struct AttendanceComplaint: Codable, Hashable, Sendable, Identifiable {
    public static let maxContentLength = 2000

    public let id: String
    public let recordID: String
    public let content: String
    public let status: AttendanceComplaintStatus
    public let submittedAt: Date
    public let resolutionNote: String?

    public init(
        id: String,
        recordID: String,
        content: String,
        status: AttendanceComplaintStatus = .pending,
        submittedAt: Date,
        resolutionNote: String? = nil
    ) {
        self.id = id
        self.recordID = recordID
        self.content = content
        self.status = status
        self.submittedAt = submittedAt
        self.resolutionNote = resolutionNote
    }

    /// Matches vau.ipa POST /api/attendance/records/complaints validation (1...2000 trimmed chars).
    public static func validatedContent(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxContentLength else {
            return nil
        }
        return trimmed
    }
}

public enum AttendanceTemporalBucket: String, Codable, Hashable, Sendable, CaseIterable {
    case today
    case thisWeek
    case lastWeek
    case older
    case other
}

public struct AttendanceSessionRecord: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let courseSectionCode: String
    public let subjectName: String
    public let sessionDate: Date
    public let startPeriod: Int?
    public let endPeriod: Int?
    public let roomCode: String?
    public let lecturerName: String?
    public let status: AttendanceStatus
    public let note: String?
    public let auditLog: [AttendanceAuditEntry]
    public let complaint: AttendanceComplaint?

    public init(
        id: String,
        courseSectionCode: String,
        subjectName: String,
        sessionDate: Date,
        startPeriod: Int? = nil,
        endPeriod: Int? = nil,
        roomCode: String? = nil,
        lecturerName: String? = nil,
        status: AttendanceStatus,
        note: String? = nil,
        auditLog: [AttendanceAuditEntry] = [],
        complaint: AttendanceComplaint? = nil
    ) {
        self.id = id
        self.courseSectionCode = courseSectionCode
        self.subjectName = subjectName
        self.sessionDate = sessionDate
        self.startPeriod = startPeriod
        self.endPeriod = endPeriod
        self.roomCode = roomCode
        self.lecturerName = lecturerName
        self.status = status
        self.note = note
        self.auditLog = auditLog
        self.complaint = complaint
    }

    public func temporalBucket(
        relativeTo now: Date = Date(),
        calendar: Calendar = .current
    ) -> AttendanceTemporalBucket {
        if calendar.isDate(sessionDate, inSameDayAs: now) {
            return .today
        }
        if sessionDate > now {
            return .other
        }
        if calendar.isDate(sessionDate, equalTo: now, toGranularity: .weekOfYear) {
            return .thisWeek
        }
        if let lastWeek = calendar.date(byAdding: .weekOfYear, value: -1, to: now),
           calendar.isDate(sessionDate, equalTo: lastWeek, toGranularity: .weekOfYear)
        {
            return .lastWeek
        }
        return .older
    }
}

public struct AttendanceHistory: Codable, Hashable, Sendable {
    public let stats: AttendanceStats
    public let records: [AttendanceSessionRecord]

    public init(stats: AttendanceStats, records: [AttendanceSessionRecord]) {
        self.stats = stats
        self.records = records
    }

    public var uniqueSubjects: [String] {
        Array(Set(records.map(\.subjectName))).sorted()
    }
}
