import Foundation
import VAUCore

public enum AttendanceEndpointError: Error, LocalizedError, Equatable, Sendable {
    case emptyRecordID
    case invalidComplaintContent

    public var errorDescription: String? {
        switch self {
        case .emptyRecordID: "Thiếu mã bản ghi điểm danh."
        case .invalidComplaintContent: "Nội dung khiếu nại không hợp lệ."
        }
    }
}

public struct AttendanceEndpoints: Sendable {
    private struct ComplaintRequestBody: Encodable {
        let content: String
    }

    public let environment: AppEnvironment
    public let client: AuthenticatedHTTPClient

    public init(
        environment: AppEnvironment = .production,
        client: AuthenticatedHTTPClient
    ) {
        self.environment = environment
        self.client = client
    }

    public func fetchStudentHistory() async throws -> AttendanceHistory {
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/attendance/students/history",
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)

        let payload: Any
        do {
            (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        } catch BFFDecodeError.missingDataField {
            return AttendanceHistory(
                stats: AttendanceStats(presentCount: 0, lateCount: 0, excusedCount: 0, absentCount: 0),
                records: []
            )
        }

        let recordObjects: [[String: Any]]
        let statsDict: [String: Any]?
        if let list = payload as? [[String: Any]] {
            recordObjects = list
            statsDict = nil
        } else if let dict = payload as? [String: Any] {
            recordObjects = JSONExtract.objectArray(dict, keys: ["records", "items", "history", "entries"]) ?? []
            statsDict = JSONExtract.object(dict, keys: ["stats", "summary"]) ?? dict
        } else {
            throw BFFDecodeError.decodingFailed("Expected array or object for attendance history")
        }

        let records = recordObjects.enumerated().compactMap { index, item in
            parseRecord(from: item, fallbackIndex: index)
        }

        let stats = parseStats(from: statsDict, fallbackRecords: records)
        return AttendanceHistory(stats: stats, records: records)
    }

    public func fetchRecordAuditLog(recordID: String) async throws -> [AttendanceAuditEntry] {
        let trimmedID = recordID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            throw AttendanceEndpointError.emptyRecordID
        }

        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/attendance/records/history",
            queryItems: [URLQueryItem(name: "recordId", value: trimmedID)],
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)
        let payload: Any
        do {
            (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        } catch BFFDecodeError.missingDataField {
            return []
        }

        let objects: [[String: Any]]
        if let list = payload as? [[String: Any]] {
            objects = list
        } else if let dict = payload as? [String: Any],
                  let nested = JSONExtract.objectArray(dict, keys: ["items", "history", "auditLog"])
        {
            objects = nested
        } else {
            objects = []
        }

        return objects.enumerated().map { index, item in
            parseAuditEntry(from: item, fallbackIndex: index)
        }
    }

    /// Sends recordId in the query string and {"content": trimmed} in JSON body per vau.ipa contract.
    public func submitComplaint(
        recordID: String,
        content: String,
        now: Date = Date()
    ) async throws -> AttendanceComplaint {
        let trimmedID = recordID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            throw AttendanceEndpointError.emptyRecordID
        }
        guard let validated = AttendanceComplaint.validatedContent(content) else {
            throw AttendanceEndpointError.invalidComplaintContent
        }

        let body = try HTTPRequest.jsonBody(ComplaintRequestBody(content: validated))
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/attendance/records/complaints",
            method: .post,
            queryItems: [URLQueryItem(name: "recordId", value: trimmedID)],
            headers: [
                "Content-Type": "application/json",
                "Accept": "application/json",
            ],
            body: body
        )

        let response = try await client.execute(request)
        if !response.body.isEmpty,
           let (payload, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body),
           let dict = payload as? [String: Any]
        {
            return parseComplaint(from: dict, fallbackRecordID: trimmedID, fallbackContent: validated, now: now)
        }

        return AttendanceComplaint(
            id: "complaint-\(trimmedID)",
            recordID: trimmedID,
            content: validated,
            status: .pending,
            submittedAt: now
        )
    }

    private func parseRecord(from dict: [String: Any], fallbackIndex: Int) -> AttendanceSessionRecord? {
        guard let sessionDate = JSONExtract.date(dict, keys: ["sessionDate", "scheduleDate", "date", "ngayHoc"]) else {
            return nil
        }

        let id = JSONExtract.string(dict, keys: ["id", "recordId"]) ?? "att-\(fallbackIndex + 1)"
        let status = parseStatus(
            raw: JSONExtract.string(dict, keys: ["status", "attendanceStatus"]),
            lateSeconds: JSONExtract.int(dict, keys: ["lateSeconds", "lateDurationSeconds"]) ?? 0
        )

        let auditLog = (JSONExtract.objectArray(dict, keys: ["auditLog", "history"]) ?? [])
            .enumerated()
            .map { idx, entry in parseAuditEntry(from: entry, fallbackIndex: idx) }

        let complaint = JSONExtract.object(dict, keys: ["complaint"]).map { item in
            parseComplaint(from: item, fallbackRecordID: id, fallbackContent: "", now: sessionDate)
        }

        return AttendanceSessionRecord(
            id: id,
            courseSectionCode: JSONExtract.string(dict, keys: ["courseSectionCode", "courseCode", "maLopHocPhan"]) ?? "",
            subjectName: JSONExtract.string(dict, keys: ["subjectName", "tenMonHoc", "courseName"]) ?? "",
            sessionDate: sessionDate,
            startPeriod: JSONExtract.int(dict, keys: ["startPeriod", "periodFrom"]),
            endPeriod: JSONExtract.int(dict, keys: ["endPeriod", "periodTo"]),
            roomCode: RoomCodeNormalizer.displayCode(
                for: JSONExtract.string(dict, keys: ["roomCode", "room", "phongHoc"])
            ),
            lecturerName: JSONExtract.string(dict, keys: ["lecturerName", "giangVien"]),
            status: status,
            note: JSONExtract.string(dict, keys: ["note", "ghiChu"]),
            auditLog: auditLog,
            complaint: complaint
        )
    }

    private func parseAuditEntry(from dict: [String: Any], fallbackIndex: Int) -> AttendanceAuditEntry {
        let lateSeconds = JSONExtract.int(dict, keys: ["lateSeconds"]) ?? 0
        let prev = JSONExtract.string(dict, keys: ["previousStatus", "oldStatus"])
            .map { parseStatus(raw: $0, lateSeconds: 0) }
        let next = parseStatus(
            raw: JSONExtract.string(dict, keys: ["newStatus", "status", "targetStatus"]),
            lateSeconds: lateSeconds
        )

        return AttendanceAuditEntry(
            id: JSONExtract.string(dict, keys: ["id", "historyId"]) ?? "audit-\(fallbackIndex + 1)",
            timestamp: JSONExtract.date(dict, keys: ["timestamp", "createdAt", "updatedAt"]) ?? Date(),
            actorName: JSONExtract.string(dict, keys: ["actorName", "updatedBy", "createdByName"]) ?? "",
            previousStatus: prev,
            newStatus: next,
            note: JSONExtract.string(dict, keys: ["note", "reason", "comment"])
        )
    }

    private func parseComplaint(
        from dict: [String: Any],
        fallbackRecordID: String,
        fallbackContent: String,
        now: Date
    ) -> AttendanceComplaint {
        let statusRaw = JSONExtract.string(dict, keys: ["status", "complaintStatus"])?.lowercased() ?? "pending"
        let status: AttendanceComplaintStatus = switch statusRaw {
        case "approved", "accepted": .approved
        case "rejected", "denied": .rejected
        default: .pending
        }

        return AttendanceComplaint(
            id: JSONExtract.string(dict, keys: ["id", "complaintId"]) ?? "cmp-\(fallbackRecordID)",
            recordID: JSONExtract.string(dict, keys: ["recordId", "recordID"]) ?? fallbackRecordID,
            content: JSONExtract.string(dict, keys: ["content", "reason", "reasonText"]) ?? fallbackContent,
            status: status,
            submittedAt: JSONExtract.date(dict, keys: ["submittedAt", "createdAt"]) ?? now,
            resolutionNote: JSONExtract.string(dict, keys: ["resolutionNote", "note"])
        )
    }

    private func parseStats(
        from dict: [String: Any]?,
        fallbackRecords: [AttendanceSessionRecord]
    ) -> AttendanceStats {
        if let dict,
           let present = JSONExtract.int(dict, keys: ["presentCount", "present"]),
           let absent = JSONExtract.int(dict, keys: ["absentCount", "absent"])
        {
            return AttendanceStats(
                presentCount: present,
                lateCount: JSONExtract.int(dict, keys: ["lateCount", "late"]) ?? 0,
                excusedCount: JSONExtract.int(dict, keys: ["excusedCount", "excused"]) ?? 0,
                absentCount: absent,
                unmarkedCount: JSONExtract.int(dict, keys: ["unmarkedCount", "unmarked"]) ?? 0,
                reportedRate: JSONExtract.double(dict, keys: ["attendanceRate", "rate"])
            )
        }

        var present = 0
        var late = 0
        var excused = 0
        var absent = 0
        var unmarked = 0
        for record in fallbackRecords {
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

    private func parseStatus(raw: String?, lateSeconds: Int) -> AttendanceStatus {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "present", "co_mat":
            .present
        case "late", "di_tre":
            .late(seconds: max(60, lateSeconds))
        case "excused", "vang_co_phep":
            .excused
        case "absent", "vang_khong_phep":
            .absent
        default:
            .unmarked
        }
    }
}
