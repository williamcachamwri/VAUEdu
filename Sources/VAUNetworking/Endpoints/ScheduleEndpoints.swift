import Foundation
import VAUCore

public struct ScheduleEndpoints: Sendable {
    private static let vietnamTimeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt

    public let environment: AppEnvironment
    public let client: AuthenticatedHTTPClient

    public init(
        environment: AppEnvironment = .production,
        client: AuthenticatedHTTPClient
    ) {
        self.environment = environment
        self.client = client
    }

    public func fetchSemesters() async throws -> [SemesterInfo] {
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/academic/semesters",
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)
        let objects = try extractArrayPayload(from: response.body)

        return objects.compactMap { dict in
            guard let id = JSONExtract.int(dict, keys: ["semesterId", "id", "dotId"]) else {
                return nil
            }
            let name = JSONExtract.string(dict, keys: ["semesterName", "tenDot", "name"]) ?? "HK \(id)"
            let year = JSONExtract.string(dict, keys: ["academicYear", "namHoc", "hocKy"]) ?? ""
            return SemesterInfo(
                id: id,
                name: name,
                academicYear: year,
                startDate: JSONExtract.date(dict, keys: ["startDate", "tuNgay"]),
                endDate: JSONExtract.date(dict, keys: ["endDate", "denNgay"]),
                isActive: JSONExtract.bool(dict, keys: ["isActive", "isCurrent", "active"]) ?? false
            )
        }
    }

    public func fetchWeeklySchedule(
        date: Date,
        isMonthly: Bool = false,
        language: AppLanguage = .vi
    ) async throws -> [ScheduleEntry] {
        let queryItems = [
            URLQueryItem(name: "date", value: Self.formatYYYYMMDD(date)),
            URLQueryItem(name: "viewMode", value: isMonthly ? "monthly" : "weekly"),
            URLQueryItem(name: "scheduleType", value: "0"),
            URLQueryItem(name: "isEnglish", value: language.isEnglish ? "true" : "false"),
        ]

        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/academic/weekly-schedule",
            queryItems: queryItems,
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)
        let objects = try extractArrayPayload(from: response.body)
        return objects.enumerated().compactMap { index, item in
            parseLesson(from: item, fallbackIndex: index)
        }
    }

    public func fetchSemesterSchedule(semesterID: Int) async throws -> [ScheduleEntry] {
        let queryItems = [
            URLQueryItem(name: "semesterId", value: "\(semesterID)"),
            URLQueryItem(name: "scheduleType", value: "0"),
        ]

        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/academic/semester-schedule",
            queryItems: queryItems,
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)
        let objects = try extractArrayPayload(from: response.body)
        return objects.enumerated().compactMap { index, item in
            parseLesson(from: item, fallbackIndex: index)
        }
    }

    /// Calls GET /api/v1/mobile/exam/schedule/by-day with NO query parameters, matching vau.ipa.
    public func fetchExamSchedule() async throws -> [ScheduleEntry] {
        let request = try HTTPRequest.make(
            baseURL: environment.bffBaseURL,
            path: "/api/v1/mobile/exam/schedule/by-day",
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)
        let objects = try extractArrayPayload(from: response.body)

        var entries: [ScheduleEntry] = []
        for (dayIndex, dayObject) in objects.enumerated() {
            let groupDate = JSONExtract.date(dayObject, keys: ["date", "examDate"])
            if let events = JSONExtract.objectArray(dayObject, keys: ["events", "items"]) {
                for (eventIndex, event) in events.enumerated() {
                    if let parsed = parseExam(
                        from: event,
                        fallbackDate: groupDate,
                        fallbackID: "exam-\(dayIndex)-\(eventIndex)"
                    ) {
                        entries.append(parsed)
                    }
                }
            } else if let parsed = parseExam(
                from: dayObject,
                fallbackDate: groupDate,
                fallbackID: "exam-\(dayIndex)"
            ) {
                entries.append(parsed)
            }
        }
        return entries
    }

    public static func mergeSchedule(
        lessons: [ScheduleEntry],
        exams: [ScheduleEntry]
    ) -> [ScheduleEntry] {
        var seenIDs = Set<String>()
        var merged: [ScheduleEntry] = []
        merged.reserveCapacity(lessons.count + exams.count)

        for entry in lessons + exams {
            if seenIDs.insert(entry.id).inserted {
                merged.append(entry)
            }
        }

        return merged.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            if lhs.startPeriod != rhs.startPeriod { return lhs.startPeriod < rhs.startPeriod }
            if lhs.endPeriod != rhs.endPeriod { return lhs.endPeriod < rhs.endPeriod }
            if lhs.kind.isExam != rhs.kind.isExam { return lhs.kind.isExam }
            return lhs.id < rhs.id
        }
    }

    public static func formatYYYYMMDD(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = vietnamTimeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            c.year ?? 1970,
            c.month ?? 1,
            c.day ?? 1
        )
    }

    private func parseLesson(from dict: [String: Any], fallbackIndex: Int) -> ScheduleEntry? {
        guard let date = JSONExtract.date(dict, keys: ["studyDate", "date", "ngayHoc", "scheduleDate"]) else {
            return nil
        }

        let courseCode = JSONExtract.string(dict, keys: ["courseSectionCode", "courseCode", "maLopHocPhan", "maMonHoc"]) ?? ""
        let lmsID = JSONExtract.string(dict, keys: ["courseSectionId", "lmsCourseSectionId", "idnumber"]) ?? (courseCode.isEmpty ? nil : courseCode)
        let subjectName = JSONExtract.string(dict, keys: ["subjectName", "tenMonHoc", "courseName", "title"]) ?? courseCode
        let roomCode = RoomCodeNormalizer.displayCode(
            for: JSONExtract.string(dict, keys: ["roomCode", "roomName", "phongHoc", "room", "location"])
        )
        let periodRange = parseLessonPeriodRange(from: dict)

        let id = JSONExtract.string(dict, keys: ["id", "scheduleId"])
            ?? "lesson-\(Self.formatYYYYMMDD(date))-\(courseCode)-\(periodRange.lowerBound)-\(fallbackIndex)"

        let timeSlotClocks = extractClockPair(
            from: JSONExtract.string(dict, keys: ["timeSlot", "time_slot", "examTime"])
        )
        let startTime = normalizeClock(JSONExtract.string(dict, keys: ["periodStartTime", "startTime", "gioBatDau"]))
            ?? timeSlotClocks.start
        let endTime = normalizeClock(JSONExtract.string(dict, keys: ["periodEndTime", "endTime", "gioKetThuc"]))
            ?? timeSlotClocks.end

        return ScheduleEntry(
            id: id,
            kind: .lesson,
            courseCode: courseCode,
            lmsCourseSectionID: lmsID,
            subjectName: subjectName,
            roomCode: roomCode,
            date: date,
            startPeriod: periodRange.lowerBound,
            endPeriod: periodRange.upperBound,
            startTimeText: startTime,
            endTimeText: endTime,
            lecturerName: JSONExtract.string(dict, keys: ["lecturerName", "tenGiangVien", "giangVien", "lecturer"]),
            campusName: JSONExtract.string(dict, keys: ["campusName", "coSo", "tenCoSo"]),
            note: JSONExtract.string(dict, keys: ["note", "ghiChu", "description"])
        )
    }

    private func parseExam(
        from dict: [String: Any],
        fallbackDate: Date?,
        fallbackID: String
    ) -> ScheduleEntry? {
        let startDate = JSONExtract.date(dict, keys: ["start", "startTime", "examStart"])
        let endDate = JSONExtract.date(dict, keys: ["end", "endTime", "examEnd"])
        guard let date = JSONExtract.date(dict, keys: ["examDate", "date"]) ?? startDate ?? fallbackDate else {
            return nil
        }

        let title = JSONExtract.string(dict, keys: ["subjectName", "tenMonHoc", "title"]) ?? "Kỳ thi"
        let description = JSONExtract.string(dict, keys: ["description", "note", "ghiChu"])
        let periodRange = resolveExamPeriodRange(
            dict: dict,
            title: title,
            description: description,
            start: startDate,
            end: endDate
        )

        let metadata = ExamMetadata(
            formatTitle: JSONExtract.string(dict, keys: ["examFormatTitle", "examFormat", "hinhThucThi"]),
            sitting: JSONExtract.int(dict, keys: ["sitting", "caThi", "examSitting"]),
            seatNumber: JSONExtract.string(dict, keys: ["seatNumber", "soBaoDanh", "sbd"]),
            durationMinutes: JSONExtract.int(dict, keys: ["durationMinutes", "thoiLuong"]),
            isFinalExam: JSONExtract.bool(dict, keys: ["isFinalExam"]) ?? true,
            notes: description
        )

        let startClock = normalizeClock(JSONExtract.string(dict, keys: ["examTimeStart", "periodStartTime"]))
            ?? startDate.map(Self.formatHHMM)
        let endClock = normalizeClock(JSONExtract.string(dict, keys: ["examTimeEnd", "periodEndTime"]))
            ?? endDate.map(Self.formatHHMM)

        let courseCode = JSONExtract.string(dict, keys: ["courseSectionCode", "courseCode", "maLopHocPhan"]) ?? ""
        return ScheduleEntry(
            id: JSONExtract.string(dict, keys: ["id", "eventId"]) ?? fallbackID,
            kind: .exam(metadata),
            courseCode: courseCode,
            lmsCourseSectionID: courseCode.isEmpty ? nil : courseCode,
            subjectName: title,
            roomCode: RoomCodeNormalizer.displayCode(
                for: JSONExtract.string(dict, keys: ["location", "roomCode", "room", "phongThi"])
            ),
            date: date,
            startPeriod: periodRange.lowerBound,
            endPeriod: periodRange.upperBound,
            startTimeText: startClock,
            endTimeText: endClock,
            campusName: JSONExtract.string(dict, keys: ["campusName", "coSo"]),
            note: description
        )
    }

    private func parseLessonPeriodRange(from dict: [String: Any]) -> ClosedRange<Int> {
        let from = JSONExtract.int(dict, keys: ["periodFrom", "fromPeriod", "startPeriod", "tuTiet"])
        let to = JSONExtract.int(dict, keys: ["periodTo", "toPeriod", "endPeriod", "denTiet"])
        if let from {
            let upper = max(from, to ?? from)
            return from...upper
        }
        if let text = JSONExtract.string(dict, keys: ["periodText", "tietHoc"]),
           let parsed = parsePeriodNumbers(from: text)
        {
            return parsed
        }
        return 1...1
    }

    private func resolveExamPeriodRange(
        dict: [String: Any],
        title: String,
        description: String?,
        start: Date?,
        end: Date?
    ) -> ClosedRange<Int> {
        // Matches ExamRemoteDatasourceImpl._parsePeriods 3-tier fallback order in vau.ipa.
        if let from = JSONExtract.int(dict, keys: ["periodFrom", "fromPeriod", "startPeriod"]) {
            let to = max(from, JSONExtract.int(dict, keys: ["periodTo", "toPeriod", "endPeriod"]) ?? from)
            return from...to
        }

        let titlePattern = #/Ti[eế]t\s+(\d+)\s*[–\-]\s*(\d+)/#
        for text in [title, description].compactMap({ $0 }) {
            if let match = text.firstMatch(of: titlePattern),
               let from = Int(match.output.1),
               let to = Int(match.output.2)
            {
                return min(from, to)...max(from, to)
            }
        }

        if let start {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = Self.vietnamTimeZone
            return PeriodClockSchedule.examPeriodRange(
                start: start,
                end: end ?? start,
                calendar: calendar
            )
        }
        return 1...1
    }

    private func parsePeriodNumbers(from text: String) -> ClosedRange<Int>? {
        let numbers = text.split { !$0.isNumber }.compactMap { Int($0) }
        guard let first = numbers.first else { return nil }
        let last = numbers.last ?? first
        return min(first, last)...max(first, last)
    }

    private func normalizeClock(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let pattern = #/(\d{1,2}):(\d{2})/#
        guard let match = raw.firstMatch(of: pattern),
              let hour = Int(match.output.1),
              let minute = Int(match.output.2),
              (0...23).contains(hour),
              (0...59).contains(minute)
        else {
            return nil
        }
        return String(format: "%02d:%02d", hour, minute)
    }

    private static func formatHHMM(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = vietnamTimeZone
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private func extractClockPair(from raw: String?) -> (start: String?, end: String?) {
        guard let raw else { return (nil, nil) }
        let pattern = #/(\d{1,2}):(\d{2})/#
        let clocks: [String] = raw.matches(of: pattern).compactMap { match in
            guard let hour = Int(match.output.1),
                  let minute = Int(match.output.2),
                  (0...23).contains(hour),
                  (0...59).contains(minute)
            else {
                return nil
            }
            return String(format: "%02d:%02d", hour, minute)
        }
        return (clocks.first, clocks.count >= 2 ? clocks[1] : nil)
    }

    private func extractArrayPayload(from body: Data) throws -> [[String: Any]] {
        let payload: Any
        do {
            (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: body)
        } catch BFFDecodeError.missingDataField {
            return []
        }

        if let list = payload as? [[String: Any]] {
            return list
        }
        if let dict = payload as? [String: Any] {
            let nestedKeys = [
                "items", "schedules", "events", "data", "days",
                "scheduleItems", "weeklySchedules", "semesterSchedules", "semesters", "list",
            ]
            if let nested = JSONExtract.objectArray(dict, keys: nestedKeys) {
                return nested
            }
            if nestedKeys.contains(where: { dict[$0] is NSNull }) {
                return []
            }
        }
        throw BFFDecodeError.decodingFailed("Expected array payload for schedule endpoint")
    }
}
