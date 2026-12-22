import Foundation
import Observation
import os
import VAUCore

@Observable
public final class AttendanceStore {
    public enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    public struct TemporalSection: Identifiable, Hashable {
        public let bucket: AttendanceTemporalBucket
        public let records: [AttendanceSessionRecord]

        public var id: AttendanceTemporalBucket { bucket }

        public init(bucket: AttendanceTemporalBucket, records: [AttendanceSessionRecord]) {
            self.bucket = bucket
            self.records = records
        }
    }

    public enum ComplaintValidationError: Error, Equatable {
        case empty
        case tooLong(count: Int, max: Int)
    }

    public enum ComplaintSubmissionState: Equatable {
        case idle
        case submitting
        case submitted(AttendanceComplaint)
        case failed(String)
    }

    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "AttendanceStore"
    )

    private let repository: any StudentDataRepository
    private let calendar: Calendar
    private let nowProvider: () -> Date

    public private(set) var loadState: LoadState = .idle
    public private(set) var historyEnvelope: CacheEnvelope<AttendanceHistory>?
    public private(set) var selectedSubject: String?
    public private(set) var auditLogsByRecordID: [String: [AttendanceAuditEntry]] = [:]
    public private(set) var isLoadingAuditLog: Bool = false
    public private(set) var complaintSubmissionState: ComplaintSubmissionState = .idle

    public init(
        repository: any StudentDataRepository,
        calendar: Calendar = .current,
        nowProvider: @escaping () -> Date = Date.init
    ) {
        self.repository = repository
        self.calendar = calendar
        self.nowProvider = nowProvider
    }

    public var history: AttendanceHistory? {
        historyEnvelope?.value
    }

    public var isStale: Bool {
        historyEnvelope?.isStale ?? false
    }

    public var cachedAt: Date? {
        historyEnvelope?.cachedAt
    }

    public var availableSubjects: [String] {
        history?.uniqueSubjects ?? []
    }

    public var filteredRecords: [AttendanceSessionRecord] {
        guard let records = history?.records else { return [] }
        let matched: [AttendanceSessionRecord]
        if let selected = selectedSubject?.trimmingCharacters(in: .whitespacesAndNewlines),
           !selected.isEmpty
        {
            matched = records.filter { record in
                record.subjectName.localizedCaseInsensitiveCompare(selected) == .orderedSame
                    || record.courseSectionCode.localizedCaseInsensitiveCompare(selected) == .orderedSame
            }
        } else {
            matched = records
        }

        return matched.sorted { lhs, rhs in
            if lhs.sessionDate != rhs.sessionDate {
                return lhs.sessionDate > rhs.sessionDate
            }
            let leftPeriod = lhs.startPeriod ?? 0
            let rightPeriod = rhs.startPeriod ?? 0
            if leftPeriod != rightPeriod {
                return leftPeriod > rightPeriod
            }
            return lhs.id < rhs.id
        }
    }

    public var groupedSections: [TemporalSection] {
        let now = nowProvider()
        var buckets: [AttendanceTemporalBucket: [AttendanceSessionRecord]] = [:]
        for record in filteredRecords {
            let bucket = record.temporalBucket(relativeTo: now, calendar: calendar)
            buckets[bucket, default: []].append(record)
        }

        return AttendanceTemporalBucket.allCases.compactMap { bucket in
            guard let items = buckets[bucket], !items.isEmpty else { return nil }
            return TemporalSection(bucket: bucket, records: items)
        }
    }

    public var activeStats: AttendanceStats {
        guard let history else {
            return AttendanceStats(presentCount: 0, lateCount: 0, excusedCount: 0, absentCount: 0)
        }
        guard selectedSubject != nil else {
            return history.stats
        }
        var present = 0
        var late = 0
        var excused = 0
        var absent = 0
        var unmarked = 0

        for record in filteredRecords {
            switch record.status {
            case .present: present += 1
            case .late: late += 1
            case .excused: excused += 1
            case .absent: absent += 1
            case .unmarked: unmarked += 1
            }
        }
        return AttendanceStats(
            presentCount: present,
            lateCount: late,
            excusedCount: excused,
            absentCount: absent,
            unmarkedCount: unmarked
        )
    }

    public func record(withID id: String) -> AttendanceSessionRecord? {
        history?.records.first { $0.id == id }
    }

    public func auditLog(for record: AttendanceSessionRecord) -> [AttendanceAuditEntry] {
        let entries = auditLogsByRecordID[record.id] ?? record.auditLog
        return entries.sorted { $0.timestamp > $1.timestamp }
    }

    public func load(forceRefresh: Bool = false) async {
        if !forceRefresh, history != nil {
            return
        }
        if history == nil {
            loadState = .loading
        }

        do {
            let envelope = try await repository.fetchAttendanceHistory()
            historyEnvelope = envelope
            loadState = .loaded
        } catch {
            Self.logger.error(
                "Failed to load attendance history: \(error.localizedDescription, privacy: .public)"
            )
            if history == nil {
                loadState = .failed(error.localizedDescription)
            }
        }
    }

    public func selectSubject(_ subject: String?) {
        let normalized = subject?.trimmingCharacters(in: .whitespacesAndNewlines)
        selectedSubject = (normalized?.isEmpty == false) ? normalized : nil
    }

    @discardableResult
    public func fetchAttendanceRecordHistory(recordID: String) async -> [AttendanceAuditEntry] {
        let trimmed = recordID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        isLoadingAuditLog = true
        defer { isLoadingAuditLog = false }

        do {
            let fetched = try await repository.fetchAttendanceAuditLog(recordID: trimmed)
            let sorted = fetched.sorted { $0.timestamp > $1.timestamp }
            auditLogsByRecordID[trimmed] = sorted
            return sorted
        } catch {
            Self.logger.warning(
                "Failed to fetch audit log for record \(trimmed, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
            return record(withID: trimmed)?.auditLog.sorted { $0.timestamp > $1.timestamp } ?? []
        }
    }

    public func validateComplaintContent(_ raw: String) -> Result<String, ComplaintValidationError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.empty)
        }
        guard trimmed.count <= AttendanceComplaint.maxContentLength else {
            return .failure(
                .tooLong(count: trimmed.count, max: AttendanceComplaint.maxContentLength)
            )
        }
        guard let validated = AttendanceComplaint.validatedContent(trimmed) else {
            return .failure(.empty)
        }
        return .success(validated)
    }

    @discardableResult
    public func submitAttendanceComplaint(
        recordID: String,
        content: String,
        language: AppLanguage = .vi
    ) async -> Bool {
        switch validateComplaintContent(content) {
        case .failure(.empty):
            let message = language == .en
                ? "Please enter your appeal reason before submitting."
                : "Vui lòng nhập nội dung khiếu nại trước khi gửi."
            complaintSubmissionState = .failed(message)
            return false
        case let .failure(.tooLong(count, max)):
            let message = language == .en
                ? "Appeal exceeds the \(max)-character limit (\(count)/\(max))."
                : "Nội dung khiếu nại vượt quá giới hạn \(max) ký tự (\(count)/\(max))."
            complaintSubmissionState = .failed(message)
            return false
        case let .success(validated):
            complaintSubmissionState = .submitting
            do {
                let complaint = try await repository.submitAttendanceComplaint(
                    recordID: recordID,
                    content: validated
                )
                applySubmittedComplaint(complaint, toRecordID: recordID)
                complaintSubmissionState = .submitted(complaint)
                return true
            } catch {
                Self.logger.error(
                    "Failed to submit attendance complaint: \(error.localizedDescription, privacy: .public)"
                )
                complaintSubmissionState = .failed(error.localizedDescription)
                return false
            }
        }
    }

    public func resetComplaintState() {
        complaintSubmissionState = .idle
    }

    private func applySubmittedComplaint(_ complaint: AttendanceComplaint, toRecordID recordID: String) {
        guard let envelope = historyEnvelope else { return }
        let updatedRecords = envelope.value.records.map { record -> AttendanceSessionRecord in
            guard record.id == recordID else { return record }
            return AttendanceSessionRecord(
                id: record.id,
                courseSectionCode: record.courseSectionCode,
                subjectName: record.subjectName,
                sessionDate: record.sessionDate,
                startPeriod: record.startPeriod,
                endPeriod: record.endPeriod,
                roomCode: record.roomCode,
                lecturerName: record.lecturerName,
                status: record.status,
                note: record.note,
                auditLog: record.auditLog,
                complaint: complaint
            )
        }
        let updatedHistory = AttendanceHistory(
            stats: envelope.value.stats,
            records: updatedRecords
        )
        historyEnvelope = CacheEnvelope(
            value: updatedHistory,
            cachedAt: envelope.cachedAt,
            isStale: envelope.isStale,
            sourceNote: envelope.sourceNote
        )
    }
}
