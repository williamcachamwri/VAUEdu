import Foundation
import os
import VAUCore

/// Native BFF client for:
/// 1. Course Registration (`/course-registration/register`) — 8 endpoints
/// 2. Framework Program (`/course-registration/framework-program`) — 1 endpoint
/// 3. Full-Semester Progress Schedule (`/study/progress-schedule`) — 5 endpoints
public struct CourseRegistrationEndpoints: Sendable {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "CourseRegistrationEndpoints"
    )

    public typealias PortalCookieProvider = @Sendable (_ forceRefresh: Bool) async throws -> String?

    public let environment: AppEnvironment
    public let client: HTTPClient
    public let cookieProvider: PortalCookieProvider

    public init(
        environment: AppEnvironment = .production,
        client: HTTPClient = HTTPClient(),
        platformBridge: any PlatformBridge
    ) {
        self.init(environment: environment, client: client) { force in
            try await platformBridge.acquirePortalCookieHeader(for: .portalWeb, forceRefresh: force)
        }
    }

    public init(
        environment: AppEnvironment = .production,
        client: HTTPClient = HTTPClient(),
        cookieProvider: @escaping PortalCookieProvider
    ) {
        self.environment = environment
        self.client = client
        self.cookieProvider = cookieProvider
    }

    // MARK: - 1. Course Registration (/course-registration/register)

    public func fetchOverview(includeAvailableClasses: Bool = false) async throws -> CourseRegistrationOverview {
        var query: [URLQueryItem] = []
        if !includeAvailableClasses {
            query.append(URLQueryItem(name: "includeAvailableClasses", value: "false"))
        }
        let data = try await sendPortalJSON(
            method: .get,
            path: "/bff/v1/student/course-registration/overview",
            queryItems: query,
            refererPath: "/course-registration/register",
            defaultError: "Tạm thời không tải được thông tin đăng ký học phần. Vui lòng thử lại sau.",
            treat404AsNotOpen: true
        )
        let unwrapped = unwrapEnvelope(data)
        guard let dict = unwrapped as? [String: Any] else {
            throw CourseRegistrationError.unavailable("Phản hồi đăng ký học phần không hợp lệ.")
        }
        return parseOverview(dict)
    }

    public func fetchCourseClasses(courseKey: String) async throws -> [RegistrableCourseClass] {
        let trimmed = courseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CourseRegistrationError.rejected("Mã học phần không hợp lệ.")
        }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trimmed
        let data = try await sendPortalJSON(
            method: .get,
            path: "/bff/v1/student/course-registration/courses/\(encoded)/classes",
            refererPath: "/course-registration/register",
            defaultError: "Tạm thời không tải được danh sách lớp học phần. Vui lòng thử lại sau."
        )
        let unwrapped = unwrapEnvelope(data)
        if let list = unwrapped as? [[String: Any]] {
            return list.map { parseCourseClass($0, fallbackCourseKey: trimmed) }
        }
        if let dict = unwrapped as? [String: Any],
           let list = (dict["classes"] as? [[String: Any]]) ?? (dict["items"] as? [[String: Any]])
        {
            return list.map { parseCourseClass($0, fallbackCourseKey: trimmed) }
        }
        return []
    }

    public func fetchRegistrationTuitionFees(courseClassCodes: [String]) async throws -> [CourseRegistrationFeeItem] {
        let uniqueCodes = Array(Set(courseClassCodes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
        guard !uniqueCodes.isEmpty else { return [] }
        let query = uniqueCodes.map { URLQueryItem(name: "courseClassCodes", value: $0) }
        let data = try await sendPortalJSON(
            method: .get,
            path: "/bff/v1/student/tuition/course-registration-fees",
            queryItems: query,
            refererPath: "/course-registration/register",
            defaultError: "Tạm thời chưa tải được thông tin học phí dự kiến."
        )
        let unwrapped = unwrapEnvelope(data)
        let rawItems: [[String: Any]]
        if let dict = unwrapped as? [String: Any], let arr = dict["items"] as? [[String: Any]] {
            rawItems = arr
        } else if let arr = unwrapped as? [[String: Any]] {
            rawItems = arr
        } else {
            rawItems = []
        }
        return rawItems.compactMap { item in
            guard let code = JSONExtract.string(item, keys: ["courseClassCode", "code"]) else { return nil }
            return CourseRegistrationFeeItem(
                courseClassCode: code,
                estimatedTuition: JSONExtract.double(item, keys: ["estimatedTuition", "estimatedTuitionFee", "tuitionFee"]),
                isPaid: JSONExtract.bool(item, keys: ["isPaid"]),
                paymentDueDate: JSONExtract.string(item, keys: ["paymentDueDate", "dueDate"])
            )
        }
    }

    public func enroll(
        semesterId: String,
        courseClassId: String,
        registrationType: CourseRegistrationType,
        practiceGroup: Int? = nil,
        requestId: String = UUID().uuidString
    ) async throws -> String? {
        var payload: [String: Any] = [
            "semesterId": semesterId,
            "courseClassId": courseClassId,
            "requestId": requestId,
            "registrationType": registrationType.rawValue,
        ]
        if let practiceGroup {
            payload["practiceGroup"] = practiceGroup
        }
        let data = try await sendPortalJSON(
            method: .post,
            path: "/bff/v1/student/course-registration/enroll",
            jsonBody: payload,
            refererPath: "/course-registration/register",
            defaultError: "Tạm thời chưa thể đăng ký học phần. Vui lòng thử lại sau."
        )
        let unwrapped = unwrapEnvelope(data)
        if let dict = unwrapped as? [String: Any],
           let students = dict["students"] as? [[String: Any]],
           let first = students.first
        {
            let status = JSONExtract.string(first, keys: ["status"])?.lowercased()
            let msg = JSONExtract.string(first, keys: ["message", "detail"])
            if status == "rejected" {
                throw CourseRegistrationError.rejected(msg ?? "Không thể đăng ký lớp học phần này. Vui lòng thử lại sau.")
            }
            return msg
        }
        return (unwrapped as? [String: Any]).flatMap { JSONExtract.string($0, keys: ["message"]) }
    }

    public func cancel(
        enrollmentId: String,
        semesterId: String,
        courseClassId: String,
        expectedVersion: Int,
        reason: String? = nil,
        requestId: String = UUID().uuidString
    ) async throws {
        let encoded = enrollmentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? enrollmentId
        var payload: [String: Any] = [
            "semesterId": semesterId,
            "courseClassId": courseClassId,
            "requestId": requestId,
            "expectedVersion": expectedVersion,
        ]
        if let trimmed = reason?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            payload["reason"] = String(trimmed.prefix(200))
        }
        _ = try await sendPortalJSON(
            method: .post,
            path: "/bff/v1/student/course-registration/\(encoded)/cancel",
            jsonBody: payload,
            refererPath: "/course-registration/register",
            defaultError: "Tạm thời chưa thể hủy đăng ký học phần. Vui lòng thử lại sau."
        )
    }

    public func transfer(
        sourceEnrollmentId: String,
        semesterId: String,
        sourceCourseClassId: String,
        targetCourseClassId: String,
        expectedVersion: Int,
        targetPracticeGroup: Int? = nil,
        reason: String? = nil,
        requestId: String = UUID().uuidString
    ) async throws {
        let encoded = sourceEnrollmentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? sourceEnrollmentId
        var payload: [String: Any] = [
            "semesterId": semesterId,
            "sourceCourseClassId": sourceCourseClassId,
            "targetCourseClassId": targetCourseClassId,
            "requestId": requestId,
            "expectedVersion": expectedVersion,
        ]
        if let targetPracticeGroup {
            payload["targetPracticeGroup"] = targetPracticeGroup
        }
        if let trimmed = reason?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            payload["reason"] = String(trimmed.prefix(200))
        }
        _ = try await sendPortalJSON(
            method: .post,
            path: "/bff/v1/student/course-registration/\(encoded)/transfer",
            jsonBody: payload,
            refererPath: "/course-registration/register",
            defaultError: "Tạm thời chưa thể chuyển lớp học phần. Vui lòng thử lại sau."
        )
    }

    public func changePracticeGroup(
        enrollmentId: String,
        semesterId: String,
        courseClassId: String,
        expectedVersion: Int,
        targetPracticeGroup: Int,
        reason: String? = nil,
        requestId: String = UUID().uuidString
    ) async throws {
        let encoded = enrollmentId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? enrollmentId
        var payload: [String: Any] = [
            "semesterId": semesterId,
            "courseClassId": courseClassId,
            "requestId": requestId,
            "expectedVersion": expectedVersion,
            "targetPracticeGroup": targetPracticeGroup,
        ]
        if let trimmed = reason?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            payload["reason"] = String(trimmed.prefix(200))
        }
        _ = try await sendPortalJSON(
            method: .post,
            path: "/bff/v1/student/course-registration/\(encoded)/practice-group",
            jsonBody: payload,
            refererPath: "/course-registration/register",
            defaultError: "Tạm thời chưa thể đổi nhóm thực hành. Vui lòng thử lại sau."
        )
    }

    // MARK: - 2. Framework Program (/course-registration/framework-program)

    public func fetchFrameworkProgram() async throws -> FrameworkProgram {
        let data = try await sendPortalJSON(
            method: .get,
            path: "/bff/v1/student/course-registration/framework-program",
            refererPath: "/course-registration/framework-program",
            defaultError: "Tạm thời không tải được chương trình khung đào tạo. Vui lòng thử lại sau.",
            treat404AsNotOpen: true
        )
        let unwrapped = unwrapEnvelope(data)
        guard let dict = unwrapped as? [String: Any] else {
            throw CourseRegistrationError.notOpen("Chưa tìm thấy chương trình khung đào tạo.")
        }
        return parseFrameworkProgram(dict)
    }

    // MARK: - 3. Full-Semester Progress Schedule (/study/progress-schedule)

    public func fetchAcademicSemesters() async throws -> [AcademicSemesterOption] {
        let data = try await sendPortalJSON(
            method: .get,
            path: "/bff/v1/academic/semesters",
            refererPath: "/study/progress-schedule",
            defaultError: "Không thể tải danh sách học kỳ. Vui lòng thử lại."
        )
        let rawList = extractList(unwrapEnvelope(data))
        return rawList.compactMap { item in
            guard let id = JSONExtract.int(item, keys: ["id", "semesterId"]),
                  let name = JSONExtract.string(item, keys: ["name", "semesterName"])
            else { return nil }
            let isActive = JSONExtract.bool(item, keys: ["isActive", "active"]) ?? false
            return AcademicSemesterOption(id: id, name: name, isActive: isActive)
        }
    }

    public func fetchSemesterProgressOverview(
        semesterId: Int? = nil,
        studentCode: String? = nil
    ) async throws -> SemesterProgressOverview {
        let semesters = try await fetchAcademicSemesters()
        let selected = semesters.first(where: { $0.id == semesterId })
            ?? semesters.first(where: { $0.isActive })
            ?? semesters.last

        guard let targetSemester = selected else {
            return SemesterProgressOverview(semesters: semesters)
        }

        let sid = targetSemester.id
        let trimmedCode = studentCode?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        async let scheduleTask: [SemesterScheduleBlock] = (try? await fetchSemesterSchedule(semesterId: sid)) ?? []
        async let sectionsTask: [RegisteredCourseSection] = (try? await fetchRegisteredCourseSections(semesterId: sid)) ?? []
        async let examsTask: [SemesterScheduleBlock] = trimmedCode.isEmpty
            ? []
            : ((try? await fetchSemesterExams(studentCode: trimmedCode, semesterId: sid)) ?? [])
        async let extensionTask: (hasExt: Bool, paidAll: Bool, count: Int) = trimmedCode.isEmpty
            ? (false, true, 0)
            : ((try? await fetchTuitionExtensionSummary(studentCode: trimmedCode, semesterId: sid)) ?? (false, true, 0))

        let (scheduleBlocks, sections, examBlocks, extInfo) = await (scheduleTask, sectionsTask, examsTask, extensionTask)

        return SemesterProgressOverview(
            semesters: semesters,
            selectedSemester: targetSemester,
            classBlocks: scheduleBlocks,
            examBlocks: examBlocks,
            registeredSections: sections,
            hasTuitionExtension: extInfo.hasExt,
            hasPaidAllTuition: extInfo.paidAll,
            extendedCourseSectionCount: extInfo.count
        )
    }

    public func fetchSemesterSchedule(semesterId: Int) async throws -> [SemesterScheduleBlock] {
        let data = try await sendPortalJSON(
            method: .get,
            path: "/bff/v1/academic/semester-schedule",
            queryItems: [URLQueryItem(name: "semesterId", value: "\(semesterId)")],
            refererPath: "/study/progress-schedule",
            defaultError: "Không thể tải lịch học theo tiến độ. Vui lòng thử lại."
        )
        return extractList(unwrapEnvelope(data)).enumerated().map { index, item in
            parseSemesterScheduleBlock(item, fallbackID: "sem-\(semesterId)-\(index)")
        }
    }

    public func fetchRegisteredCourseSections(semesterId: Int) async throws -> [RegisteredCourseSection] {
        let data = try await sendPortalJSON(
            method: .get,
            path: "/bff/v1/academic/semester-registered-course-sections",
            queryItems: [URLQueryItem(name: "semesterId", value: "\(semesterId)")],
            refererPath: "/study/progress-schedule",
            defaultError: "Không thể tải danh sách lớp học phần đã đăng ký."
        )
        return extractList(unwrapEnvelope(data)).compactMap { item in
            let sectionCode = JSONExtract.string(item, keys: ["courseSectionCode", "classGroupCode"]) ?? ""
            let subjectName = JSONExtract.string(item, keys: ["subjectName", "courseName"]) ?? ""
            guard !sectionCode.isEmpty || !subjectName.isEmpty else { return nil }
            return RegisteredCourseSection(
                courseSectionId: JSONExtract.int(item, keys: ["courseSectionId", "id"]) ?? 0,
                courseSectionCode: sectionCode,
                courseCode: JSONExtract.string(item, keys: ["courseCode"]) ?? "",
                subjectCode: JSONExtract.string(item, keys: ["subjectCode"]) ?? "",
                subjectName: subjectName,
                credits: JSONExtract.int(item, keys: ["credits"]) ?? 0,
                classCode: JSONExtract.string(item, keys: ["classCode"]) ?? "",
                sectionType: RegisteredSectionScheduleState(rawPortalValue: JSONExtract.string(item, keys: ["sectionType"])),
                progressStartDate: JSONExtract.string(item, keys: ["progressStartDate"]),
                progressEndDate: JSONExtract.string(item, keys: ["progressEndDate"]),
                meetingCount: JSONExtract.int(item, keys: ["meetingCount"]) ?? 0,
                lecturerDisplay: JSONExtract.string(item, keys: ["lecturerDisplay", "lecturerName"])
            )
        }
    }

    public func fetchSemesterExams(studentCode: String, semesterId: Int) async throws -> [SemesterScheduleBlock] {
        let encoded = studentCode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentCode
        let data = try await sendPortalJSON(
            method: .get,
            path: "/bff/v1/integrations/students/by-code/\(encoded)/exam-schedule/by-day",
            queryItems: [URLQueryItem(name: "semesterId", value: "\(semesterId)")],
            refererPath: "/study/progress-schedule",
            defaultError: "Không thể tải lịch thi học kỳ."
        )
        let unwrapped = unwrapEnvelope(data)
        guard let dayBuckets = unwrapped as? [[String: Any]] else { return [] }
        var blocks: [SemesterScheduleBlock] = []
        for bucket in dayBuckets {
            let bucketDate = JSONExtract.string(bucket, keys: ["date"]) ?? ""
            let events = bucket["events"] as? [[String: Any]] ?? []
            for (idx, ev) in events.enumerated() {
                let rawStart = JSONExtract.string(ev, keys: ["start"]) ?? bucketDate
                let rawEnd = JSONExtract.string(ev, keys: ["end"]) ?? ""
                let isoDate = String(rawStart.prefix(10))
                let sectionCode = JSONExtract.string(ev, keys: ["courseSectionCode"]) ?? ""
                let rawTitle = JSONExtract.string(ev, keys: ["title"]) ?? ""
                let cleanTitle = cleanExamTitle(rawTitle, courseSectionCode: sectionCode)
                let startHHMM = extractHHMM(rawStart)
                let endHHMM = extractHHMM(rawEnd)
                let examTime = [startHHMM, endHHMM].filter { !$0.isEmpty }.joined(separator: " - ")
                let typeLabel = resolveExamTypeLabel(ev)
                let location = JSONExtract.string(ev, keys: ["location", "roomName"])
                let rawID = JSONExtract.string(ev, keys: ["id"]) ?? "\(isoDate)-\(idx)"

                blocks.append(
                    SemesterScheduleBlock(
                        id: "integration-exam-\(rawID)",
                        isClassSchedule: false,
                        isTheory: false,
                        classCode: "",
                        subjectCode: JSONExtract.string(ev, keys: ["subjectCode"]) ?? sectionCode,
                        classGroupCode: sectionCode,
                        subjectName: cleanTitle.isEmpty ? sectionCode : cleanTitle,
                        dayOfWeek: vietnameseDayOfWeek(fromISODate: isoDate),
                        periodFrom: 0,
                        periodTo: 0,
                        startDate: isoDate,
                        endDate: isoDate,
                        scheduleType: typeLabel,
                        roomCode: location,
                        roomName: location,
                        note: JSONExtract.string(ev, keys: ["examFormatTitle", "description"]),
                        credits: JSONExtract.int(ev, keys: ["subjectCredit"]) ?? 0,
                        examTime: examTime.isEmpty ? nil : examTime,
                        examDuration: computeMinutesDuration(start: rawStart, end: rawEnd),
                        examTypeName: typeLabel,
                        examSessionStatus: JSONExtract.string(ev, keys: ["examSessionStatus"]),
                        examSeatNumber: JSONExtract.string(ev, keys: ["examSeatNumber", "seatNumber"]),
                        isSkillBasedExam: JSONExtract.bool(ev, keys: ["isSkillBasedExam"]) ?? false,
                        examSkillName: JSONExtract.string(ev, keys: ["examSkillName", "examSkillCode"])
                    )
                )
            }
        }
        return blocks.sorted { $0.startDate < $1.startDate }
    }

    private func fetchTuitionExtensionSummary(
        studentCode: String,
        semesterId: Int
    ) async throws -> (hasExt: Bool, paidAll: Bool, count: Int) {
        let encoded = studentCode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? studentCode
        let data = try await sendPortalJSON(
            method: .get,
            path: "/bff/v1/integrations/students/by-code/\(encoded)/tuition-extension",
            queryItems: [URLQueryItem(name: "semesterId", value: "\(semesterId)")],
            refererPath: "/study/progress-schedule",
            defaultError: ""
        )
        guard let dict = unwrapEnvelope(data) as? [String: Any] else {
            return (false, true, 0)
        }
        return (
            JSONExtract.bool(dict, keys: ["hasTuitionExtension"]) ?? false,
            JSONExtract.bool(dict, keys: ["hasPaidAllTuition"]) ?? true,
            JSONExtract.int(dict, keys: ["extendedCourseSectionCount"]) ?? 0
        )
    }

    // MARK: - Core Portal Transport (Cookie + Bearer from accessToken cookie)

    private func sendPortalJSON(
        method: HTTPMethod,
        path: String,
        queryItems: [URLQueryItem] = [],
        jsonBody: [String: Any]? = nil,
        refererPath: String,
        defaultError: String,
        treat404AsNotOpen: Bool = false
    ) async throws -> Any {
        let baseURL = environment.portalBaseURL
        let origin = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let referer = origin + refererPath
        let bodyData = try jsonBody.map { try JSONSerialization.data(withJSONObject: $0) }

        var request = try HTTPRequest.make(
            baseURL: baseURL,
            path: path,
            method: method,
            queryItems: queryItems,
            headers: [
                "Accept": "*/*",
                "Content-Type": "application/json",
                "Origin": origin,
                "Referer": referer,
            ],
            body: bodyData
        )
        request.timeoutInterval = 30
        request.followRedirects = false
        request.handleCookies = false

        for attempt in 0..<2 {
            try Task.checkCancellation()
            guard let cookieHeader = try await cookieProvider(attempt > 0), !cookieHeader.isEmpty else {
                throw CourseRegistrationError.unauthorized("Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.")
            }

            var authed = request.withHeader("Cookie", value: cookieHeader)
            if let bearer = Self.extractAccessTokenCookie(from: cookieHeader) {
                authed = authed.withHeader("Authorization", value: "Bearer \(bearer)")
            }

            let response = try await client.executeRaw(authed)
            if response.statusCode == 401 && attempt == 0 {
                continue
            }
            if (200..<300).contains(response.statusCode) {
                if response.body.isEmpty { return [String: Any]() }
                return try JSONSerialization.jsonObject(with: response.body)
            }

            throw mapPortalError(
                statusCode: response.statusCode,
                body: response.body,
                retryAfterHeader: response.headerValue("Retry-After"),
                defaultError: defaultError,
                treat404AsNotOpen: treat404AsNotOpen
            )
        }

        throw CourseRegistrationError.unauthorized("Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.")
    }

    private func mapPortalError(
        statusCode: Int,
        body: Data,
        retryAfterHeader: String?,
        defaultError: String,
        treat404AsNotOpen: Bool
    ) -> CourseRegistrationError {
        let parsed = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let detail = JSONExtract.string(parsed ?? [:], keys: ["detail", "message"])
        let errorCode = (parsed?["error"] as? [String: Any]).flatMap { JSONExtract.string($0, keys: ["code"]) }

        switch statusCode {
        case 429:
            let headerSecs = retryAfterHeader.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            let detailSecs = Self.extractSecondsFromText(detail)
            let wait = max(2, headerSecs ?? detailSecs ?? 5)
            let msg = detail ?? "Hệ thống đang có nhiều sinh viên truy cập cùng lúc. Vui lòng thử lại sau \(wait) giây."
            return .rateLimited(message: msg, retryAfterSeconds: wait)
        case 404 where treat404AsNotOpen:
            return .notOpen(detail ?? "Hiện chưa có đợt đăng ký học phần nào đang mở.")
        case 400, 404, 409:
            return .rejected(detail ?? defaultError)
        case 401:
            return .unauthorized("Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.")
        case 403:
            return .rejected(detail ?? "Bạn chưa có quyền thực hiện thao tác này.")
        case 503:
            let fallback = errorCode == "CourseRegistration.Unavailable"
                ? "Cổng đăng ký học phần hiện đang bảo trì hoặc tạm đóng. Bạn vẫn có thể xem Lịch học toàn kỳ và Lưới tuần."
                : defaultError
            return .unavailable(detail ?? fallback)
        default:
            return .unavailable(detail ?? defaultError)
        }
    }

    static func extractAccessTokenCookie(from cookieHeader: String) -> String? {
        for part in cookieHeader.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let name = String(trimmed[..<eq]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard name == "accessToken" else { continue }
            let raw = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let decoded = raw.removingPercentEncoding ?? raw
            return decoded.isEmpty ? nil : decoded
        }
        return nil
    }

    private static func extractSecondsFromText(_ text: String?) -> Int? {
        guard let text else { return nil }
        let pattern = #"(\d+)\s*(?:giây|s\b|sec)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text)
        else { return nil }
        return Int(text[range])
    }

    // MARK: - JSON Parsing Helpers

    private func unwrapEnvelope(_ object: Any) -> Any {
        if let dict = object as? [String: Any], let inner = dict["data"], !(inner is NSNull) {
            return inner
        }
        return object
    }

    private func extractList(_ object: Any) -> [[String: Any]] {
        if let list = object as? [[String: Any]] { return list }
        guard let dict = object as? [String: Any] else { return [] }
        for key in ["items", "hocKy", "results", "records", "rows", "list", "data"] {
            if let list = dict[key] as? [[String: Any]] {
                return list
            }
        }
        return []
    }

    private func parseOverview(_ dict: [String: Any]) -> CourseRegistrationOverview {
        let studentDict = dict["student"] as? [String: Any] ?? [:]
        let student = CourseRegistrationStudent(
            studentCode: JSONExtract.string(studentDict, keys: ["studentCode", "code"]) ?? "",
            studentName: JSONExtract.string(studentDict, keys: ["studentName", "fullName", "name"]),
            className: JSONExtract.string(studentDict, keys: ["className", "classCode"]),
            major: JSONExtract.string(studentDict, keys: ["major", "majorName"]),
            faculty: JSONExtract.string(studentDict, keys: ["faculty", "facultyName"])
        )

        let windowDict = dict["window"] as? [String: Any] ?? [:]
        let window = CourseRegistrationWindow(
            status: CourseRegistrationWindowStatus(rawPortalValue: JSONExtract.string(windowDict, keys: ["status"])),
            startsAt: JSONExtract.string(windowDict, keys: ["startsAt"]),
            endsAt: JSONExtract.string(windowDict, keys: ["endsAt"]),
            maximumCredits: JSONExtract.int(windowDict, keys: ["maximumCredits"]),
            canSelfCancel: JSONExtract.bool(windowDict, keys: ["canSelfCancel"]) ?? false
        )

        let accessPolicy: CourseRegistrationAccessPolicy?
        if let ap = dict["accessPolicy"] as? [String: Any] {
            let statusRaw = JSONExtract.string(ap, keys: ["effectiveWindowStatus"])
            accessPolicy = CourseRegistrationAccessPolicy(
                effectiveWindowStatus: statusRaw.map { CourseRegistrationWindowStatus(rawPortalValue: $0) },
                effectiveStartsAt: JSONExtract.string(ap, keys: ["effectiveStartsAt"]),
                effectiveEndsAt: JSONExtract.string(ap, keys: ["effectiveEndsAt"]),
                effectiveMaximumCredits: JSONExtract.int(ap, keys: ["effectiveMaximumCredits"]),
                creditLimitReason: JSONExtract.string(ap, keys: ["creditLimitReason"]),
                isAcademicWarningLimit: JSONExtract.bool(ap, keys: ["isAcademicWarningLimit"]) ?? false,
                isRestricted: JSONExtract.bool(ap, keys: ["isRestricted"]) ?? false,
                restrictionMessage: JSONExtract.string(ap, keys: ["restrictionMessage"])
            )
        } else {
            accessPolicy = nil
        }

        let rawCourses = (dict["courses"] as? [[String: Any]]) ?? (dict["eligibleCourses"] as? [[String: Any]]) ?? []
        let courses = rawCourses.map(parseCourse)

        let rawClasses = (dict["availableClasses"] as? [[String: Any]]) ?? []
        let classes = rawClasses.map { parseCourseClass($0, fallbackCourseKey: nil) }

        let rawEnrollments = (dict["activeEnrollments"] as? [[String: Any]]) ?? (dict["enrollments"] as? [[String: Any]]) ?? []
        let enrollments = rawEnrollments.map(parseEnrollment)

        let rawEvents = (dict["recentEvents"] as? [[String: Any]]) ?? []
        let events = rawEvents.map(parseEvent)

        let registeredCredits = JSONExtract.int(dict, keys: ["registeredCredits"])
            ?? enrollments.reduce(0) { $0 + $1.credits }

        return CourseRegistrationOverview(
            semesterId: JSONExtract.string(dict, keys: ["semesterId"]) ?? "",
            semesterName: JSONExtract.string(dict, keys: ["semesterName"]) ?? "",
            student: student,
            window: window,
            accessPolicy: accessPolicy,
            registeredCredits: registeredCredits,
            courses: courses,
            availableClasses: classes,
            activeEnrollments: enrollments,
            recentEvents: events
        )
    }

    private func parseCourse(_ dict: [String: Any]) -> RegistrableCourse {
        let code = JSONExtract.string(dict, keys: ["courseCode", "subjectCode", "code"]) ?? ""
        let key = JSONExtract.string(dict, keys: ["courseKey"]) ?? code
        return RegistrableCourse(
            courseKey: key,
            courseCode: code,
            subjectCode: JSONExtract.string(dict, keys: ["subjectCode"]),
            courseName: JSONExtract.string(dict, keys: ["courseName", "subjectName", "name"]) ?? code,
            credits: JSONExtract.int(dict, keys: ["credits"]) ?? 0,
            isRequired: JSONExtract.bool(dict, keys: ["isRequired"]),
            inStudentCurriculum: JSONExtract.bool(dict, keys: ["inStudentCurriculum"]),
            isRegistered: JSONExtract.bool(dict, keys: ["isRegistered"]) ?? false,
            eligibleRegistrationType: CourseRegistrationType(rawPortalValue: JSONExtract.string(dict, keys: ["eligibleRegistrationType"])),
            enrollableClassCount: JSONExtract.int(dict, keys: ["enrollableClassCount"]) ?? 0,
            prerequisiteDisplayText: JSONExtract.string(dict, keys: ["prerequisiteDisplayText"]),
            prerequisites: parsePrerequisiteState(dict["prerequisites"] as? [String: Any]),
            prerequisiteRequirements: parseRequirementItems(dict["prerequisiteRequirements"] as? [[String: Any]] ?? []),
            previousPassed: JSONExtract.bool(dict, keys: ["previousPassed"]),
            previousBestScore: JSONExtract.double(dict, keys: ["previousBestScore"])
        )
    }

    private func parseCourseClass(_ dict: [String: Any], fallbackCourseKey: String?) -> RegistrableCourseClass {
        let code = JSONExtract.string(dict, keys: ["code", "courseClassCode"]) ?? ""
        let courseKey = JSONExtract.string(dict, keys: ["courseKey", "courseCode", "subjectCode"]) ?? fallbackCourseKey ?? code
        let dupCodes = (dict["duplicateCourseClassCodes"] as? [String]) ?? []
        let slots = (dict["scheduleSummary"] as? [[String: Any]] ?? []).map(parseSlot)
        let conflicts = (dict["scheduleConflicts"] as? [[String: Any]] ?? []).map(parseConflict)
        let practiceGroups = (dict["practiceGroups"] as? [[String: Any]] ?? []).map { g -> CoursePracticeGroupOption in
            CoursePracticeGroupOption(
                groupNumber: JSONExtract.int(g, keys: ["groupNumber", "practiceGroup"]) ?? 1,
                maxStudents: JSONExtract.int(g, keys: ["maxStudents"]),
                seatsRemaining: JSONExtract.int(g, keys: ["seatsRemaining"]),
                canEnroll: JSONExtract.bool(g, keys: ["canEnroll"]) ?? false,
                canTransfer: JSONExtract.bool(g, keys: ["canTransfer"]) ?? false,
                canChangePracticeGroup: JSONExtract.bool(g, keys: ["canChangePracticeGroup"]) ?? false,
                scheduleSummary: (g["scheduleSummary"] as? [[String: Any]] ?? []).map(parseSlot),
                scheduleConflicts: (g["scheduleConflicts"] as? [[String: Any]] ?? []).map(parseConflict)
            )
        }
        let regTypeRaw = JSONExtract.string(dict, keys: ["eligibleRegistrationType"])

        return RegistrableCourseClass(
            courseClassId: JSONExtract.string(dict, keys: ["courseClassId", "id"]) ?? code,
            code: code,
            name: JSONExtract.string(dict, keys: ["name", "courseClassName", "subjectName"]) ?? code,
            courseKey: courseKey,
            courseCode: JSONExtract.string(dict, keys: ["courseCode"]),
            subjectCode: JSONExtract.string(dict, keys: ["subjectCode"]),
            subjectName: JSONExtract.string(dict, keys: ["subjectName", "courseName"]),
            credits: JSONExtract.int(dict, keys: ["credits"]) ?? 0,
            expectedClasses: JSONExtract.string(dict, keys: ["expectedClasses"]),
            courseClassStatus: CourseClassLifecycleStatus(rawPortalValue: JSONExtract.string(dict, keys: ["courseClassStatus", "status"])),
            maxStudents: JSONExtract.int(dict, keys: ["maxStudents"]),
            seatsRemaining: JSONExtract.int(dict, keys: ["seatsRemaining"]),
            isRegistered: JSONExtract.bool(dict, keys: ["isRegistered"]) ?? false,
            activeEnrollmentId: JSONExtract.string(dict, keys: ["activeEnrollmentId"]),
            activeEnrollmentVersion: JSONExtract.int(dict, keys: ["activeEnrollmentVersion", "version"]),
            activePracticeGroup: JSONExtract.int(dict, keys: ["activePracticeGroup"]),
            canEnroll: JSONExtract.bool(dict, keys: ["canEnroll"]) ?? false,
            canTransfer: JSONExtract.bool(dict, keys: ["canTransfer"]) ?? false,
            canChangePracticeGroup: JSONExtract.bool(dict, keys: ["canChangePracticeGroup"]) ?? false,
            transferFromEnrollmentId: JSONExtract.string(dict, keys: ["transferFromEnrollmentId"]),
            transferFromEnrollmentVersion: JSONExtract.int(dict, keys: ["transferFromEnrollmentVersion"]),
            transferFromCourseClassId: JSONExtract.string(dict, keys: ["transferFromCourseClassId"]),
            transferFromCourseClassCode: JSONExtract.string(dict, keys: ["transferFromCourseClassCode"]),
            duplicateCourseClassCodes: dupCodes,
            eligibleRegistrationType: regTypeRaw.map { CourseRegistrationType(rawPortalValue: $0) },
            scheduleSummary: slots,
            practiceGroups: practiceGroups,
            prerequisites: parsePrerequisiteState(dict["prerequisites"] as? [String: Any]),
            scheduleConflicts: conflicts
        )
    }

    private func parseEnrollment(_ dict: [String: Any]) -> ActiveCourseEnrollment {
        let code = JSONExtract.string(dict, keys: ["courseClassCode", "code"]) ?? ""
        return ActiveCourseEnrollment(
            enrollmentId: JSONExtract.string(dict, keys: ["enrollmentId", "id"]) ?? code,
            version: JSONExtract.int(dict, keys: ["version"]) ?? 0,
            courseClassId: JSONExtract.string(dict, keys: ["courseClassId"]) ?? code,
            courseClassCode: code,
            courseClassName: JSONExtract.string(dict, keys: ["courseClassName", "subjectName", "name"]) ?? code,
            subjectName: JSONExtract.string(dict, keys: ["subjectName", "courseName"]),
            courseCode: JSONExtract.string(dict, keys: ["courseCode"]),
            credits: JSONExtract.int(dict, keys: ["credits"]) ?? 0,
            expectedClasses: JSONExtract.string(dict, keys: ["expectedClasses"]),
            registrationType: CourseRegistrationType(rawPortalValue: JSONExtract.string(dict, keys: ["registrationType"])),
            practiceGroup: JSONExtract.int(dict, keys: ["practiceGroup"]),
            courseClassStatus: CourseClassLifecycleStatus(rawPortalValue: JSONExtract.string(dict, keys: ["courseClassStatus", "status"])),
            canCancel: JSONExtract.bool(dict, keys: ["canCancel"]) ?? false,
            cancelBlockReason: JSONExtract.string(dict, keys: ["cancelBlockReason"]),
            isPaid: JSONExtract.bool(dict, keys: ["isPaid"]) ?? false,
            estimatedTuitionFee: JSONExtract.double(dict, keys: ["estimatedTuitionFee", "estimatedTuition"]),
            paymentDueDate: JSONExtract.string(dict, keys: ["paymentDueDate"]),
            scheduleSummary: (dict["scheduleSummary"] as? [[String: Any]] ?? []).map(parseSlot)
        )
    }

    private func parseEvent(_ dict: [String: Any]) -> CourseRegistrationEvent {
        let regTypeRaw = JSONExtract.string(dict, keys: ["registrationType"])
        return CourseRegistrationEvent(
            eventId: JSONExtract.string(dict, keys: ["eventId", "id"]) ?? UUID().uuidString,
            action: JSONExtract.string(dict, keys: ["action"]) ?? "",
            courseClassCode: JSONExtract.string(dict, keys: ["courseClassCode"]) ?? "",
            registrationType: regTypeRaw.map { CourseRegistrationType(rawPortalValue: $0) },
            practiceGroup: JSONExtract.int(dict, keys: ["practiceGroup"]),
            source: JSONExtract.string(dict, keys: ["source"]) ?? "student",
            reason: JSONExtract.string(dict, keys: ["reason"]),
            occurredAt: JSONExtract.string(dict, keys: ["occurredAt", "createdAt"])
        )
    }

    private func parseSlot(_ dict: [String: Any]) -> CourseRegistrationSlot {
        CourseRegistrationSlot(
            dayOfWeek: JSONExtract.int(dict, keys: ["dayOfWeek"]) ?? 2,
            startPeriod: JSONExtract.int(dict, keys: ["startPeriod", "periodFrom"]) ?? 1,
            endPeriod: JSONExtract.int(dict, keys: ["endPeriod", "periodTo"]) ?? 1,
            sessionType: JSONExtract.string(dict, keys: ["sessionType"]),
            practiceGroup: JSONExtract.int(dict, keys: ["practiceGroup"]),
            roomName: JSONExtract.string(dict, keys: ["roomName", "roomCode"]),
            buildingName: JSONExtract.string(dict, keys: ["buildingName"]),
            campusName: JSONExtract.string(dict, keys: ["campusName"]),
            lecturerName: JSONExtract.string(dict, keys: ["lecturerName"]),
            startDate: JSONExtract.string(dict, keys: ["startDate"]),
            endDate: JSONExtract.string(dict, keys: ["endDate"]),
            sessionCount: JSONExtract.int(dict, keys: ["sessionCount"]) ?? 0
        )
    }

    private func parseConflict(_ dict: [String: Any]) -> CourseScheduleConflict {
        let dateStr = JSONExtract.string(dict, keys: ["scheduleDate", "date"])
        let day = JSONExtract.int(dict, keys: ["dayOfWeek"]) ?? dateStr.map(vietnameseDayOfWeek(fromISODate:))
        return CourseScheduleConflict(
            courseClassCode: JSONExtract.string(dict, keys: ["courseClassCode", "code"]) ?? "",
            courseName: JSONExtract.string(dict, keys: ["courseName", "subjectName"]),
            scheduleDate: dateStr,
            dayOfWeek: day,
            startPeriod: JSONExtract.int(dict, keys: ["startPeriod"]) ?? 1,
            endPeriod: JSONExtract.int(dict, keys: ["endPeriod"]) ?? 1
        )
    }

    private func parsePrerequisiteState(_ dict: [String: Any]?) -> CoursePrerequisiteState {
        guard let dict else { return CoursePrerequisiteState() }
        let isKnown = JSONExtract.bool(dict, keys: ["isKnown"]) ?? true
        let unmet = parseRequirementItems(dict["unmetRequirements"] as? [[String: Any]] ?? [])
        return CoursePrerequisiteState(isKnown: isKnown, unmetRequirements: unmet)
    }

    private func parseRequirementItems(_ list: [[String: Any]]) -> [CourseRequirementItem] {
        list.compactMap { item in
            guard let code = JSONExtract.string(item, keys: ["courseCode", "code"]) else { return nil }
            return CourseRequirementItem(
                kind: CourseRequirementKind(rawPortalValue: JSONExtract.string(item, keys: ["kind"])),
                courseCode: code,
                courseName: JSONExtract.string(item, keys: ["courseName", "name"])
            )
        }
    }

    private func parseFrameworkProgram(_ dict: [String: Any]) -> FrameworkProgram {
        let rawSemesters = dict["semesters"] as? [[String: Any]] ?? []
        let semesters = rawSemesters.enumerated().map { idx, s -> FrameworkProgramSemester in
            let num = JSONExtract.int(s, keys: ["semesterNumber"]) ?? (idx + 1)
            let req = (s["requiredCourses"] as? [[String: Any]] ?? []).map { parseFrameworkCourse($0, isRequired: true) }
            let el = (s["electiveCourses"] as? [[String: Any]] ?? []).map { parseFrameworkCourse($0, isRequired: false) }
            let reqCredits = JSONExtract.int(s, keys: ["requiredCredits"]) ?? req.reduce(0) { $0 + $1.credits }
            let elCredits = JSONExtract.int(s, keys: ["electiveCredits"]) ?? el.reduce(0) { $0 + $1.credits }
            return FrameworkProgramSemester(
                id: JSONExtract.string(s, keys: ["id"]) ?? "sem-\(num)",
                semesterNumber: num,
                label: JSONExtract.string(s, keys: ["label", "semesterLabel", "name"]) ?? "Học kỳ \(num)",
                totalCredits: JSONExtract.int(s, keys: ["totalCredits"]) ?? (reqCredits + elCredits),
                requiredCredits: reqCredits,
                electiveCredits: elCredits,
                requiredCourses: req,
                electiveCourses: el
            )
        }
        let computedTotal = semesters.reduce(0) { $0 + $1.totalCredits }
        let computedEarned = semesters.reduce(0) { $0 + $1.completedCredits }

        return FrameworkProgram(
            programCode: JSONExtract.string(dict, keys: ["programCode"]),
            programName: JSONExtract.string(dict, keys: ["programName", "majorName"]) ?? "Chương trình khung",
            majorName: JSONExtract.string(dict, keys: ["majorName"]),
            specializationName: JSONExtract.string(dict, keys: ["specializationName"]),
            cohortYear: JSONExtract.string(dict, keys: ["cohortYear"]),
            totalCredits: JSONExtract.int(dict, keys: ["totalCredits"]) ?? computedTotal,
            totalRequiredCredits: JSONExtract.int(dict, keys: ["totalRequiredCredits"]) ?? semesters.reduce(0) { $0 + $1.requiredCredits },
            totalElectiveCredits: JSONExtract.int(dict, keys: ["totalElectiveCredits"]) ?? semesters.reduce(0) { $0 + $1.electiveCredits },
            earnedCredits: JSONExtract.int(dict, keys: ["earnedCredits", "completedCredits"]) ?? computedEarned,
            currentCurriculumSemesterNumber: JSONExtract.int(dict, keys: ["currentCurriculumSemesterNumber"]),
            semesters: semesters
        )
    }

    private func parseFrameworkCourse(_ dict: [String: Any], isRequired: Bool) -> FrameworkProgramCourse {
        FrameworkProgramCourse(
            code: JSONExtract.string(dict, keys: ["code", "courseCode", "subjectCode"]) ?? "",
            name: JSONExtract.string(dict, keys: ["name", "courseName", "subjectName"]) ?? "",
            credits: JSONExtract.int(dict, keys: ["credits"]) ?? 0,
            theoryHours: JSONExtract.int(dict, keys: ["theoryHours"]) ?? 0,
            practiceHours: JSONExtract.int(dict, keys: ["practiceHours"]) ?? 0,
            isRequired: JSONExtract.bool(dict, keys: ["isRequired"]) ?? isRequired,
            electiveGroup: JSONExtract.string(dict, keys: ["electiveGroup"]),
            mandatoryCreditsOfGroup: JSONExtract.int(dict, keys: ["mandatoryCreditsOfGroup", "mandatoryCredits"]),
            passed: JSONExtract.bool(dict, keys: ["passed"]),
            hasRegistration: JSONExtract.bool(dict, keys: ["hasRegistration"]) ?? false,
            bestScore: JSONExtract.double(dict, keys: ["bestScore"]),
            countsTowardCumulativeAverage: JSONExtract.bool(dict, keys: ["countsTowardCumulativeAverage"]) ?? true,
            priorCourseText: JSONExtract.string(dict, keys: ["priorCourseText"]),
            prerequisiteText: JSONExtract.string(dict, keys: ["prerequisiteText"]),
            parallelCourseText: JSONExtract.string(dict, keys: ["parallelCourseText"])
        )
    }

    private func parseSemesterScheduleBlock(_ dict: [String: Any], fallbackID: String) -> SemesterScheduleBlock {
        let rawStart = JSONExtract.string(dict, keys: ["startDate", "date"]) ?? ""
        let rawEnd = JSONExtract.string(dict, keys: ["endDate"]) ?? rawStart
        return SemesterScheduleBlock(
            id: JSONExtract.string(dict, keys: ["id"]) ?? fallbackID,
            isClassSchedule: JSONExtract.bool(dict, keys: ["isClassSchedule"]) ?? true,
            isTheory: JSONExtract.bool(dict, keys: ["isTheory"]) ?? true,
            classCode: JSONExtract.string(dict, keys: ["classCode"]) ?? "",
            subjectCode: JSONExtract.string(dict, keys: ["subjectCode"]) ?? "",
            classGroupCode: JSONExtract.string(dict, keys: ["classGroupCode", "courseSectionCode"]) ?? "",
            classGroupId: JSONExtract.int(dict, keys: ["classGroupId", "courseSectionId"]) ?? 0,
            subjectName: JSONExtract.string(dict, keys: ["subjectName", "courseName"]) ?? "",
            group: JSONExtract.string(dict, keys: ["group"]),
            dayOfWeek: JSONExtract.int(dict, keys: ["dayOfWeek"]) ?? vietnameseDayOfWeek(fromISODate: String(rawStart.prefix(10))),
            periodFrom: JSONExtract.int(dict, keys: ["periodFrom", "startPeriod"]) ?? 0,
            periodTo: JSONExtract.int(dict, keys: ["periodTo", "endPeriod"]) ?? 0,
            startDate: String(rawStart.prefix(10)),
            endDate: String(rawEnd.prefix(10)),
            capacity: JSONExtract.int(dict, keys: ["capacity"]) ?? 0,
            scheduleType: JSONExtract.string(dict, keys: ["scheduleType"]) ?? "",
            roomCode: JSONExtract.string(dict, keys: ["roomCode"]),
            roomName: JSONExtract.string(dict, keys: ["roomName"]),
            lecturerName: JSONExtract.string(dict, keys: ["lecturerName"]),
            note: JSONExtract.string(dict, keys: ["note", "classGroupNote"]),
            credits: JSONExtract.int(dict, keys: ["credits"]) ?? 0,
            examTime: JSONExtract.string(dict, keys: ["examTime"]),
            examDuration: JSONExtract.int(dict, keys: ["examDuration"]),
            examTypeName: JSONExtract.string(dict, keys: ["examTypeName"]),
            examSessionStatus: JSONExtract.string(dict, keys: ["examSessionStatus"]),
            examSeatNumber: JSONExtract.string(dict, keys: ["examSeatNumber", "examSeatNumberText"]),
            isSkillBasedExam: JSONExtract.bool(dict, keys: ["isSkillBasedExam"]) ?? false,
            examSkillName: JSONExtract.string(dict, keys: ["examSkillName", "examSkillCode"])
        )
    }

    private func cleanExamTitle(_ raw: String, courseSectionCode: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("thi ") {
            s = String(s.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !courseSectionCode.isEmpty {
            let suffix = " - \(courseSectionCode)"
            if s.hasSuffix(suffix) {
                s = String(s.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return s
    }

    private func resolveExamTypeLabel(_ dict: [String: Any]) -> String {
        let rawType = JSONExtract.string(dict, keys: ["examSessionType"])?.uppercased() ?? ""
        let rawName = JSONExtract.string(dict, keys: ["examSessionTypeName"])
        let sitting = JSONExtract.int(dict, keys: ["sittingNumber"])
        let credits = JSONExtract.int(dict, keys: ["subjectCredit"]) ?? 0

        switch rawType {
        case "MIDTERM":
            let base = (rawName?.isEmpty == false && rawName != "Lịch thi") ? rawName! : "Thi giữa kỳ"
            if let sitting, sitting >= 2 || credits >= 3 {
                return "\(base) · Lần \(sitting)"
            }
            return base
        case "FINAL":
            return (rawName?.isEmpty == false && rawName != "Lịch thi") ? rawName! : "Thi cuối kỳ"
        case "RETAKE":
            let base = (rawName?.isEmpty == false && rawName != "Lịch thi") ? rawName! : "Thi lại cuối kỳ"
            if let sitting, sitting >= 1 {
                return "\(base) · Lần \(sitting)"
            }
            return base
        default:
            return rawName ?? "Lịch thi"
        }
    }

    private func extractHHMM(_ iso: String) -> String {
        guard let tIdx = iso.firstIndex(of: "T") else { return "" }
        let afterT = iso[iso.index(after: tIdx)...]
        return String(afterT.prefix(5))
    }

    private func computeMinutesDuration(start: String, end: String) -> Int? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let f2 = DateFormatter()
        f2.locale = Locale(identifier: "en_US_POSIX")
        f2.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        guard let d1 = f.date(from: start) ?? f2.date(from: start),
              let d2 = f.date(from: end) ?? f2.date(from: end),
              d2 > d1
        else { return nil }
        return Int(round(d2.timeIntervalSince(d1) / 60))
    }

    private func vietnameseDayOfWeek(fromISODate iso: String) -> Int {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: String(iso.prefix(10))) else { return 2 }
        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: date)
        // Gregorian: Sun=1, Mon=2, ..., Sat=7 -> Vietnamese: Mon=2..Sat=7, Sun=8
        return weekday == 1 ? 8 : weekday
    }
}
