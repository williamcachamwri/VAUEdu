import Foundation
import os
import VAUCore
import VAUStorage

public struct NativePortalEndpoints: Sendable {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "NativePortalEndpoints"
    )
    private static let fallbackHandbookPDFURL = URL(
        string: "https://cdnm.heyzine.com/files/uploaded/v3/fa9fad344f29df80e5e609c475062337ec390bc5.pdf"
    )!
    public static let handbookCacheKey = "vau-student-handbook-pdf"

    public typealias PortalCookieProvider = @Sendable (_ scope: NativePortalScope, _ forceRefresh: Bool) async throws -> String?

    public let environment: AppEnvironment
    public let client: HTTPClient
    public let pdfDiskCache: LibraryPDFDiskCache
    public let cookieProvider: PortalCookieProvider?

    public init(
        environment: AppEnvironment = .production,
        client: HTTPClient = HTTPClient(),
        pdfDiskCache: LibraryPDFDiskCache = LibraryPDFDiskCache(),
        cookieProvider: PortalCookieProvider? = nil
    ) {
        self.environment = environment
        self.client = client
        self.pdfDiskCache = pdfDiskCache
        self.cookieProvider = cookieProvider
    }

    // MARK: - 1. Ngày rèn luyện (nrl.vau.edu.vn)

    public func fetchTrainingDaysOverview(academicTermID: String? = nil) async throws -> TrainingDaysOverview {
        async let termsTask = fetchNRLTermsSafely()
        async let eventsTask = fetchNRLEventsSafely(academicTermID: academicTermID)
        async let authTask = fetchNRLAuthenticatedBundleSafely(academicTermID: academicTermID)

        let (terms, events, authBundle) = await (termsTask, eventsTask, authTask)
        let regByEventID = Dictionary(
            authBundle.registrations.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let mergedEvents = events.map { event -> TrainingEventItem in
            let regItem = regByEventID[event.id]
            return TrainingEventItem(
                id: event.id,
                title: event.title,
                description: event.description,
                imageURL: event.imageURL,
                location: event.location,
                registrationOpenAt: event.registrationOpenAt,
                registrationCloseAt: event.registrationCloseAt,
                startAt: event.startAt,
                endAt: event.endAt,
                status: event.status,
                displayStatus: event.displayStatus,
                trainingDays: event.trainingDays,
                capacity: event.capacity,
                registeredCount: event.registeredCount,
                isFull: event.isFull,
                canRegister: event.canRegister,
                requiresCheckout: event.requiresCheckout,
                oneSessionPerStudent: event.oneSessionPerStudent,
                academicTermID: event.academicTermID,
                academicTermLabel: event.academicTermLabel,
                isRegistered: event.isRegistered || regItem != nil,
                sessions: event.sessions.isEmpty ? (regItem?.sessions ?? []) : event.sessions,
                myRegistration: event.myRegistration ?? regItem?.myRegistration
            )
        }

        return TrainingDaysOverview(
            totalDays: authBundle.totalDays,
            pointsFromEvents: authBundle.pointsFromEvents,
            importedPoints: authBundle.importedPoints,
            requiredDays: authBundle.requiredDays,
            checkedInCount: authBundle.checkedInCount,
            notCheckedInCount: authBundle.notCheckedInCount,
            records: authBundle.records,
            importedSources: authBundle.importedSources,
            registrations: authBundle.registrations,
            events: mergedEvents,
            terms: terms,
            isAuthenticated: authBundle.isAuthenticated
        )
    }

    public func fetchTrainingEventDetail(id: String) async throws -> TrainingEventItem {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
        let resp: HTTPResponse
        if cookieProvider != nil {
            resp = try await executeOptionalPortalRequest(
                scope: .trainingDays,
                baseURL: environment.trainingDaysBaseURL,
                path: "/api/events/\(encoded)",
                method: .get
            )
        } else {
            let req = try HTTPRequest.make(
                baseURL: environment.trainingDaysBaseURL,
                path: "/api/events/\(encoded)",
                headers: ["Accept": "application/json"]
            )
            resp = try await client.execute(req)
        }
        guard resp.isSuccess,
              let root = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any]
        else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg, body: resp.body)
        }
        let eventDict = JSONExtract.object(root, keys: ["event", "data"]) ?? root
        let myRegObj = JSONExtract.object(root, keys: ["myRegistration"])
        let parsedReg = myRegObj.map(parseNRLRegistrationInfo)
        return parseNRLEvent(
            from: eventDict,
            fallbackID: id,
            myRegistration: parsedReg
        )
    }

    public func registerForTrainingEvent(id: String, sessionIDs: [String]) async throws {
        try await mutateTrainingEventRegistration(id: id, method: .post, sessionIDs: sessionIDs)
    }

    public func updateTrainingEventRegistration(id: String, sessionIDs: [String]) async throws {
        try await mutateTrainingEventRegistration(id: id, method: .patch, sessionIDs: sessionIDs)
    }

    public func cancelTrainingEventRegistration(id: String) async throws {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
        let resp = try await executePortalRequest(
            scope: .trainingDays,
            baseURL: environment.trainingDaysBaseURL,
            path: "/api/events/\(encoded)/register",
            method: .delete
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Hủy đăng ký thất bại", body: resp.body)
        }
    }

    public func fetchTrainingEventCheckInQR(id: String) async throws -> String {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
        let resp = try await executePortalRequest(
            scope: .trainingDays,
            baseURL: environment.trainingDaysBaseURL,
            path: "/api/events/\(encoded)/my-qr",
            method: .get
        )
        guard resp.isSuccess,
              let dict = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any],
              let payload = JSONExtract.string(dict, keys: ["username", "qr", "code", "token"]),
              !payload.isEmpty
        else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Không thể tải mã QR check-in", body: resp.body)
        }
        return payload
    }

    private func mutateTrainingEventRegistration(id: String, method: HTTPMethod, sessionIDs: [String]) async throws {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
        let body = try JSONSerialization.data(withJSONObject: ["sessionIds": sessionIDs])
        let resp = try await executePortalRequest(
            scope: .trainingDays,
            baseURL: environment.trainingDaysBaseURL,
            path: "/api/events/\(encoded)/register",
            method: method,
            body: body
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Đăng ký sự kiện thất bại", body: resp.body)
        }
    }

    private func fetchNRLTermsSafely() async -> [TrainingAcademicTerm] {
        guard let req = try? HTTPRequest.make(
            baseURL: environment.trainingDaysBaseURL,
            path: "/api/academic-terms",
            headers: ["Accept": "application/json"]
        ),
            let resp = try? await client.execute(req),
            let root = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any],
            let rawTerms = JSONExtract.objectArray(root, keys: ["terms", "data", "items"])
        else {
            return []
        }

        return rawTerms.compactMap { dict in
            guard let id = JSONExtract.string(dict, keys: ["id"]) else { return nil }
            return TrainingAcademicTerm(
                id: id,
                yearRange: JSONExtract.string(dict, keys: ["yearRange", "academicYear", "year"]) ?? "",
                semester: JSONExtract.string(dict, keys: ["semester", "name"]) ?? ""
            )
        }
    }

    private func fetchNRLEventsSafely(academicTermID: String? = nil) async -> [TrainingEventItem] {
        var queryItems = [URLQueryItem(name: "pageSize", value: "40")]
        if let academicTermID, !academicTermID.isEmpty {
            queryItems.append(URLQueryItem(name: "academicTermId", value: academicTermID))
        }
        guard let req = try? HTTPRequest.make(
            baseURL: environment.trainingDaysBaseURL,
            path: "/api/events",
            queryItems: queryItems,
            headers: ["Accept": "application/json"]
        ),
            let resp = try? await client.execute(req),
            let obj = try? JSONSerialization.jsonObject(with: resp.body)
        else {
            return []
        }

        let items: [[String: Any]] = if let dict = obj as? [String: Any] {
            JSONExtract.objectArray(dict, keys: ["events", "data", "items"]) ?? []
        } else if let arr = obj as? [[String: Any]] {
            arr
        } else {
            []
        }

        return items.enumerated().map { idx, item in
            parseNRLEvent(from: item, fallbackID: "nrl-event-\(idx)")
        }
    }

    private struct NRLAuthBundle: Sendable {
        let totalDays: Double
        let pointsFromEvents: Double
        let importedPoints: Double
        let requiredDays: Double
        let checkedInCount: Int
        let notCheckedInCount: Int
        let records: [TrainingDayRecord]
        let importedSources: [TrainingImportedSource]
        let registrations: [TrainingEventItem]
        let isAuthenticated: Bool
    }

    private func fetchNRLAuthenticatedBundleSafely(academicTermID: String? = nil) async -> NRLAuthBundle {
        guard cookieProvider != nil else {
            return NRLAuthBundle(
                totalDays: 0,
                pointsFromEvents: 0,
                importedPoints: 0,
                requiredDays: 15,
                checkedInCount: 0,
                notCheckedInCount: 0,
                records: [],
                importedSources: [],
                registrations: [],
                isAuthenticated: false
            )
        }

        var queryItems: [URLQueryItem] = [URLQueryItem(name: "pageSize", value: "50")]
        if let academicTermID, !academicTermID.isEmpty {
            queryItems.append(URLQueryItem(name: "academicTermId", value: academicTermID))
        }

        async let daysRespTask: HTTPResponse? = try? await executePortalRequest(
            scope: .trainingDays,
            baseURL: environment.trainingDaysBaseURL,
            path: "/api/my/training-days",
            queryItems: queryItems,
            method: .get
        )
        async let regsRespTask: HTTPResponse? = try? await executePortalRequest(
            scope: .trainingDays,
            baseURL: environment.trainingDaysBaseURL,
            path: "/api/my/registrations",
            queryItems: queryItems,
            method: .get
        )

        let (daysResp, regsResp) = await (daysRespTask, regsRespTask)
        var totalDays: Double = 0
        var pointsFromEvents: Double = 0
        var importedPoints: Double = 0
        var requiredDays: Double = 15
        var checkedInCount = 0
        var notCheckedInCount = 0
        var records: [TrainingDayRecord] = []
        var importedSources: [TrainingImportedSource] = []
        var isAuthenticated = false

        if let daysResp, daysResp.isSuccess,
           let obj = try? JSONSerialization.jsonObject(with: daysResp.body)
        {
            isAuthenticated = true
            if let dict = obj as? [String: Any] {
                let summary = JSONExtract.object(dict, keys: ["summary", "overview", "stats"]) ?? dict
                totalDays = JSONExtract.double(
                    summary,
                    keys: ["totalPoints", "totalDays", "totalTrainingDays", "earnedDays", "days", "total"]
                ) ?? 0
                pointsFromEvents = JSONExtract.double(summary, keys: ["pointsFromEvents"]) ?? 0
                importedPoints = JSONExtract.double(summary, keys: ["importedPoints"]) ?? 0
                requiredDays = JSONExtract.double(summary, keys: ["requiredDays", "targetDays", "goalDays", "maxDays"]) ?? 15

                let rawItems = JSONExtract.objectArray(
                    dict,
                    keys: ["participations", "records", "items", "trainingDays", "history", "activities", "logs", "entries", "data"]
                ) ?? []
                records = rawItems.enumerated().map { idx, item in
                    parseTrainingDayRecord(from: item, fallbackIndex: idx)
                }

                let rawImported = JSONExtract.objectArray(dict, keys: ["importedSources"]) ?? []
                importedSources = rawImported.enumerated().map { idx, src in
                    let termObj = JSONExtract.object(src, keys: ["academicTerm", "term"])
                    let termLabel = termObj.map(formatNRLTermLabel)
                    return TrainingImportedSource(
                        id: JSONExtract.string(src, keys: ["id"]) ?? "imp-\(idx)",
                        title: JSONExtract.string(src, keys: ["source", "sourceName", "title", "name", "label", "reason"]) ?? "Nguồn chuyển đổi #\(idx + 1)",
                        days: JSONExtract.double(src, keys: ["points", "days", "value", "amount"]) ?? 0,
                        termLabel: termLabel,
                        note: JSONExtract.string(src, keys: ["note", "description"])
                    )
                }

                if records.isEmpty, let byTerm = JSONExtract.objectArray(dict, keys: ["terms", "byTerm", "semesters"]) {
                    var idx = 0
                    for termDict in byTerm {
                        let termLabel = formatNRLTermLabel(termDict)
                        let termID = JSONExtract.string(termDict, keys: ["id", "termId", "academicTermId"])
                        let nested = JSONExtract.objectArray(termDict, keys: ["participations", "records", "items", "activities", "events", "trainingDays"]) ?? []
                        for item in nested {
                            var rec = parseTrainingDayRecord(from: item, fallbackIndex: idx)
                            if rec.termLabel == nil && !termLabel.isEmpty {
                                rec = TrainingDayRecord(
                                    id: rec.id,
                                    title: rec.title,
                                    days: rec.days,
                                    termLabel: termLabel,
                                    termID: rec.termID ?? termID,
                                    category: rec.category,
                                    location: rec.location,
                                    dateText: rec.dateText,
                                    status: rec.status,
                                    checkedInAt: rec.checkedInAt,
                                    checkedOutAt: rec.checkedOutAt
                                )
                            }
                            records.append(rec)
                            idx += 1
                        }
                    }
                }

                if totalDays == 0 && !records.isEmpty {
                    totalDays = records.reduce(0) { $0 + $1.days }
                }
            } else if let arr = obj as? [[String: Any]] {
                records = arr.enumerated().map { idx, item in
                    parseTrainingDayRecord(from: item, fallbackIndex: idx)
                }
                totalDays = records.reduce(0) { $0 + $1.days }
            }
        }

        var registrations: [TrainingEventItem] = []
        if let regsResp, regsResp.isSuccess,
           let obj = try? JSONSerialization.jsonObject(with: regsResp.body)
        {
            isAuthenticated = true
            if let dict = obj as? [String: Any],
               let summary = JSONExtract.object(dict, keys: ["summary"])
            {
                checkedInCount = JSONExtract.int(summary, keys: ["checkedIn"]) ?? 0
                notCheckedInCount = JSONExtract.int(summary, keys: ["notCheckedIn"]) ?? 0
            }

            let rawRegs: [[String: Any]] = if let dict = obj as? [String: Any] {
                JSONExtract.objectArray(dict, keys: ["registrations", "items", "events", "data"]) ?? []
            } else if let arr = obj as? [[String: Any]] {
                arr
            } else {
                []
            }

            registrations = rawRegs.enumerated().map { idx, reg in
                let eventDict = JSONExtract.object(reg, keys: ["event"]) ?? reg
                let regInfo = parseNRLRegistrationInfo(from: reg)
                return parseNRLEvent(
                    from: eventDict,
                    fallbackID: "nrl-reg-\(idx)",
                    forceRegistered: true,
                    myRegistration: regInfo
                )
            }
        }

        return NRLAuthBundle(
            totalDays: totalDays,
            pointsFromEvents: pointsFromEvents,
            importedPoints: importedPoints,
            requiredDays: requiredDays,
            checkedInCount: checkedInCount,
            notCheckedInCount: notCheckedInCount,
            records: records,
            importedSources: importedSources,
            registrations: registrations,
            isAuthenticated: isAuthenticated
        )
    }

    private func formatNRLTermLabel(_ termDict: [String: Any]) -> String {
        let year = JSONExtract.string(termDict, keys: ["yearRange", "year"]) ?? ""
        let rawSem = JSONExtract.string(termDict, keys: ["semester", "name", "label"]) ?? ""
        let sem: String = switch rawSem.uppercased() {
        case "SEMESTER_1": "HK1"
        case "SEMESTER_2": "HK2"
        case "SEMESTER_3": "HK3"
        default: rawSem
        }
        if year.isEmpty { return sem }
        return sem.isEmpty ? year : "\(sem) (\(year))"
    }

    private func parseTrainingDayRecord(from dict: [String: Any], fallbackIndex: Int) -> TrainingDayRecord {
        let eventDict = JSONExtract.object(dict, keys: ["event", "activity"])
        let termDict = JSONExtract.object(dict, keys: ["academicTerm", "term"])
            ?? eventDict.flatMap { JSONExtract.object($0, keys: ["academicTerm", "term"]) }
        let title = JSONExtract.string(dict, keys: ["title", "eventTitle", "activityName", "name", "reason"])
            ?? eventDict.flatMap { JSONExtract.string($0, keys: ["title", "name"]) }
            ?? "Hoạt động rèn luyện #\(fallbackIndex + 1)"
        let days = JSONExtract.double(dict, keys: ["points", "earnedPoints", "pointsPerAttendance", "days", "trainingDays", "awardedDays", "amount", "value"])
            ?? eventDict.flatMap { JSONExtract.double($0, keys: ["pointsPerAttendance", "trainingDays", "days", "points"]) }
            ?? 0
        let termLabel: String? = JSONExtract.string(dict, keys: ["termName", "semesterName"])
            ?? termDict.map(formatNRLTermLabel).flatMap { $0.isEmpty ? nil : $0 }
        let dateStr = JSONExtract.string(dict, keys: ["checkinAt", "awardedAt", "checkedInAt", "createdAt", "date", "startAt"])
            ?? eventDict.flatMap { JSONExtract.string($0, keys: ["startAt", "date"]) }
        return TrainingDayRecord(
            id: JSONExtract.string(dict, keys: ["id"]) ?? "rec-\(fallbackIndex)",
            title: title,
            days: days,
            termLabel: termLabel,
            termID: JSONExtract.string(dict, keys: ["academicTermId", "termId"])
                ?? eventDict.flatMap { JSONExtract.string($0, keys: ["academicTermId"]) }
                ?? termDict.flatMap { JSONExtract.string($0, keys: ["id"]) },
            category: JSONExtract.string(dict, keys: ["category", "type", "source"]),
            location: JSONExtract.string(dict, keys: ["location"]) ?? eventDict.flatMap { JSONExtract.string($0, keys: ["location"]) },
            dateText: dateStr,
            status: JSONExtract.string(dict, keys: ["status"]),
            checkedInAt: JSONExtract.date(dict, keys: ["checkinAt", "checkedInAt"]),
            checkedOutAt: JSONExtract.date(dict, keys: ["checkoutAt", "checkedOutAt"])
        )
    }

    private func parseNRLRegistrationInfo(from dict: [String: Any]) -> TrainingEventRegistrationInfo {
        var sessionIDs = (dict["registeredSessionIds"] as? [String])
            ?? (dict["sessionIds"] as? [String])
            ?? []
        if sessionIDs.isEmpty, let regSessions = JSONExtract.objectArray(dict, keys: ["sessions", "registrationSessions"]) {
            sessionIDs = regSessions.compactMap {
                JSONExtract.string($0, keys: ["sessionId", "eventSessionId", "id"])
            }
        }
        let rawAttendances = JSONExtract.objectArray(dict, keys: ["attendances"]) ?? []
        let attendances = rawAttendances.compactMap { a -> TrainingSessionAttendance? in
            guard let sid = JSONExtract.string(a, keys: ["sessionId", "eventSessionId", "id"]) else { return nil }
            return TrainingSessionAttendance(
                sessionID: sid,
                checkinAt: JSONExtract.date(a, keys: ["checkinAt", "checkedInAt"]),
                checkoutAt: JSONExtract.date(a, keys: ["checkoutAt", "checkedOutAt"])
            )
        }
        return TrainingEventRegistrationInfo(
            id: JSONExtract.string(dict, keys: ["id", "registrationId"]),
            registeredSessionIDs: sessionIDs,
            attendances: attendances
        )
    }

    private func parseNRLEvent(
        from dict: [String: Any],
        fallbackID: String,
        forceRegistered: Bool = false,
        myRegistration: TrainingEventRegistrationInfo? = nil
    ) -> TrainingEventItem {
        let countObj = JSONExtract.object(dict, keys: ["_count", "counts"])
        let termObj = JSONExtract.object(dict, keys: ["academicTerm", "term"])
        let rawImage = JSONExtract.string(dict, keys: ["imageUrl", "bannerUrl", "coverUrl"])
        let imageURL: URL? = rawImage.flatMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
                return URL(string: trimmed)
            }
            return URL(string: trimmed, relativeTo: environment.trainingDaysBaseURL)?.absoluteURL
        }
        let rawSessions = JSONExtract.objectArray(dict, keys: ["sessions"]) ?? []
        let sessions = rawSessions.enumerated().map { idx, s in
            TrainingEventSession(
                id: JSONExtract.string(s, keys: ["id"]) ?? "session-\(idx)",
                sessionSlot: JSONExtract.int(s, keys: ["sessionSlot", "slot"]) ?? (idx + 1),
                date: JSONExtract.date(s, keys: ["date"]),
                startTime: JSONExtract.date(s, keys: ["startTime", "startAt"]),
                endTime: JSONExtract.date(s, keys: ["endTime", "endAt"]),
                capacity: JSONExtract.int(s, keys: ["capacity"]),
                registrationCount: JSONExtract.int(s, keys: ["registrationCount", "registeredCount"]) ?? 0
            )
        }
        let capacity = JSONExtract.int(dict, keys: ["capacity", "maxParticipants", "slots"])
        let regCount = JSONExtract.int(dict, keys: ["registrationCount", "registeredCount", "registrationsCount"])
            ?? countObj.flatMap { JSONExtract.int($0, keys: ["registrations"]) }
        let isFull = JSONExtract.bool(dict, keys: ["isFull"])
            ?? {
                if let capacity, capacity > 0, let regCount { return regCount >= capacity }
                return false
            }()

        return TrainingEventItem(
            id: JSONExtract.string(dict, keys: ["id"]) ?? fallbackID,
            title: JSONExtract.string(dict, keys: ["title", "name"]) ?? "Sự kiện rèn luyện",
            description: JSONExtract.string(dict, keys: ["description", "summary"]).map(PortalHTMLCleaner.stripToPlainText),
            imageURL: imageURL,
            location: JSONExtract.string(dict, keys: ["location", "venue"]),
            registrationOpenAt: JSONExtract.date(dict, keys: ["registrationOpenAt"]),
            registrationCloseAt: JSONExtract.date(dict, keys: ["registrationCloseAt"]),
            startAt: JSONExtract.date(dict, keys: ["startAt", "startDate", "date"]),
            endAt: JSONExtract.date(dict, keys: ["endAt", "endDate"]),
            status: JSONExtract.string(dict, keys: ["status"]) ?? "OPEN",
            displayStatus: JSONExtract.string(dict, keys: ["displayStatus"]),
            trainingDays: JSONExtract.double(dict, keys: ["pointsPerAttendance", "trainingDays", "days", "awardedDays", "pointValue"]),
            capacity: capacity,
            registeredCount: regCount,
            isFull: isFull,
            canRegister: JSONExtract.bool(dict, keys: ["canRegister"]) ?? (!isFull && (JSONExtract.string(dict, keys: ["status"])?.uppercased() == "OPEN")),
            requiresCheckout: JSONExtract.bool(dict, keys: ["requiresCheckout"]) ?? false,
            oneSessionPerStudent: JSONExtract.bool(dict, keys: ["oneSessionPerStudent"]) ?? false,
            academicTermID: JSONExtract.string(dict, keys: ["academicTermId"]) ?? termObj.flatMap { JSONExtract.string($0, keys: ["id"]) },
            academicTermLabel: termObj.map(formatNRLTermLabel).flatMap { $0.isEmpty ? nil : $0 },
            isRegistered: forceRegistered || myRegistration != nil || (JSONExtract.bool(dict, keys: ["isRegistered"]) ?? false),
            sessions: sessions,
            myRegistration: myRegistration
        )
    }

    // MARK: - 2. Tra cứu văn bằng (vbcc.vau.edu.vn)

    public func fetchDegreeLookupCaptcha() async throws -> DegreeLookupCaptchaSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        guard let storage = session.configuration.httpCookieStorage else {
            throw HTTPError.invalidResponse("Không khởi tạo được phiên tra cứu")
        }

        // 1. Load index page to establish PHPSESSID.
        var pageReq = URLRequest(url: environment.degreeLookupURL)
        pageReq.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        _ = try await session.data(for: pageReq)

        // 2. Fetch server CAPTCHA image tied to that exact PHPSESSID so the human user can read & enter it.
        guard let host = environment.degreeLookupURL.host,
              let captchaURL = URL(string: "https://\(host)/Public/random_image.php?v=\(Int.random(in: 1000...999999))")
        else {
            throw HTTPError.invalidURL("captcha")
        }
        var imgReq = URLRequest(url: captchaURL)
        imgReq.setValue("image/*", forHTTPHeaderField: "Accept")
        let (imgData, imgRaw) = try await session.data(for: imgReq)
        guard let imgResp = imgRaw as? HTTPURLResponse,
              (200..<300).contains(imgResp.statusCode),
              !imgData.isEmpty
        else {
            throw HTTPError.invalidResponse("Không tải được ảnh mã bảo vệ")
        }

        let cookieHeader = (storage.cookies(for: environment.degreeLookupURL) ?? storage.cookies ?? [])
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")

        return DegreeLookupCaptchaSession(cookieHeader: cookieHeader, imageData: imgData)
    }

    public func submitDegreeLookup(
        documentType: String,
        query: String,
        birthDate: String,
        captchaCode: String,
        cookieHeader: String
    ) async throws -> DegreeLookupResult {
        let body = HTTPRequest.formURLEncodedBody([
            ("tracuu[hinhthuc]", documentType),
            ("tracuu[machungchi]", query.trimmingCharacters(in: .whitespacesAndNewlines)),
            ("tracuu[ngaysinh]", birthDate.trimmingCharacters(in: .whitespacesAndNewlines)),
            ("tracuu[mabaove]", captchaCode.trimmingCharacters(in: .whitespacesAndNewlines)),
        ])

        var headers: [String: String] = [
            "Content-Type": "application/x-www-form-urlencoded",
            "Accept": "text/html,application/xhtml+xml",
            "Referer": environment.degreeLookupURL.absoluteString,
        ]
        if let scheme = environment.degreeLookupURL.scheme,
           let host = environment.degreeLookupURL.host
        {
            headers["Origin"] = "\(scheme)://\(host)"
        }
        let trimmedCookie = cookieHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCookie.isEmpty {
            headers["Cookie"] = trimmedCookie
        }
        let req = HTTPRequest(
            url: environment.degreeLookupURL,
            method: .post,
            headers: headers,
            body: body,
            timeoutInterval: 20,
            followRedirects: true
        )
        let resp = try await client.execute(req)
        let html = String(data: resp.body, encoding: .utf8) ?? ""
        return Self.parseVBCCResultHTML(html)
    }

    static func parseVBCCResultHTML(_ html: String) -> DegreeLookupResult {
        // 1. Check alert/error banners first (wrong captcha, validation failure, etc.).
        let alertPattern = #/<div[^>]*class=["'][^"']*(?:alert-danger|alert-warning|tracuu-alert|error)[^"']*["'][^>]*>([\s\S]*?)</div>/#.ignoresCase()
        var serverMessage: String?
        if let m = html.firstMatch(of: alertPattern) {
            let withoutCloseButtons = String(m.output.1)
                .replacingOccurrences(of: #"<button[^>]*>[\s\S]*?</button>"#, with: "", options: .regularExpression)
            let cleaned = PortalHTMLCleaner.stripToPlainText(withoutCloseButtons)
                .trimmingCharacters(in: CharacterSet(charactersIn: "×").union(.whitespacesAndNewlines))
            if !cleaned.isEmpty {
                serverMessage = cleaned
            }
        }

        // 2. Parse HTML results table inside tracuu-table-wrap (or first <table> with rows).
        let tablePattern = #/<table[^>]*>([\s\S]*?)</table>/#.ignoresCase()
        guard let tableMatch = html.firstMatch(of: tablePattern) else {
            if serverMessage == nil {
                let emptyPattern = #/<div[^>]*class=["'][^"']*tracuu-empty[^"']*["'][^>]*>([\s\S]*?)</div>/#.ignoresCase()
                if let em = html.firstMatch(of: emptyPattern) {
                    let msg = PortalHTMLCleaner.stripToPlainText(String(em.output.1))
                    if !msg.isEmpty { serverMessage = msg }
                }
            }
            return DegreeLookupResult(records: [], serverMessage: serverMessage)
        }

        let tableHTML = String(tableMatch.output.1)
        let thPattern = #/<th[^>]*>([\s\S]*?)</th>/#.ignoresCase()
        let headers = tableHTML.matches(of: thPattern).map {
            PortalHTMLCleaner.stripToPlainText(String($0.output.1))
        }

        let trPattern = #/<tr[^>]*>([\s\S]*?)</tr>/#.ignoresCase()
        let tdPattern = #/<td[^>]*>([\s\S]*?)</td>/#.ignoresCase()
        var records: [DegreeLookupRecord] = []

        for (rowIdx, trMatch) in tableHTML.matches(of: trPattern).enumerated() {
            let rowHTML = String(trMatch.output.1)
            let cells = rowHTML.matches(of: tdPattern).map {
                PortalHTMLCleaner.stripToPlainText(String($0.output.1))
            }
            guard !cells.isEmpty else { continue }
            var fields: [DegreeLookupRecord.DegreeField] = []
            for (colIdx, value) in cells.enumerated() where !value.isEmpty {
                let label = colIdx < headers.count && !headers[colIdx].isEmpty
                    ? headers[colIdx]
                    : "Thông tin \(colIdx + 1)"
                if label.lowercased() == "stt" || label == "#" { continue }
                fields.append(.init(label: label, value: value))
            }
            if !fields.isEmpty {
                records.append(DegreeLookupRecord(id: "vbcc-\(rowIdx)", fields: fields))
            }
        }

        return DegreeLookupResult(records: records, serverMessage: serverMessage)
    }

    // MARK: - 3. Dịch vụ sinh viên (dichvusinhvien.vau.edu.vn)

    private var studentServicesBaseURL: URL {
        URL(string: "https://\(environment.studentServicesURL.host ?? "dichvusinhvien.vau.edu.vn")")!
    }

    public func fetchStudentServiceCatalog(language: AppLanguage = .vi) async throws -> [StudentServiceGroup] {
        let req = try HTTPRequest.make(
            baseURL: studentServicesBaseURL,
            path: "/api/public/service-catalog",
            queryItems: [URLQueryItem(name: "locale", value: language.rawValue)],
            headers: ["Accept": "application/json", "x-locale": language.rawValue]
        )
        let resp = try await client.execute(req)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: resp.body)
        guard let rawGroups = payload as? [[String: Any]] else {
            return []
        }

        return rawGroups.compactMap { groupDict -> StudentServiceGroup? in
            guard let id = JSONExtract.string(groupDict, keys: ["id"]) else { return nil }
            let slug = JSONExtract.string(groupDict, keys: ["slug", "code"]) ?? id
            let name = extractLocalizedText(groupDict["name"]) ?? slug
            let desc = extractLocalizedText(groupDict["description"])
            let children = JSONExtract.objectArray(groupDict, keys: ["children"]) ?? []
            let services = children.compactMap(parseStudentServiceItem)
            return StudentServiceGroup(id: id, slug: slug, name: name, description: desc, services: services)
        }
    }

    public func fetchStudentServiceFormSchema(
        codeOrSlug: String,
        language: AppLanguage = .vi
    ) async -> StudentServiceFormSchema {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = codeOrSlug.addingPercentEncoding(withAllowedCharacters: allowed) ?? codeOrSlug
        let path = "/api/public/service-catalog/services/\(encoded)/form-schema"
        let queryItems = [URLQueryItem(name: "locale", value: language.rawValue)]
        let previewURL = studentServicesBaseURL.appending(
            path: "api/public/service-catalog/services/\(encoded)/print-template/preview-pdf"
        )

        func requestSchema(forceRefresh: Bool) async -> [String: Any]? {
            var headers: [String: String] = [
                "Accept": "application/json",
                "x-locale": language.rawValue,
            ]
            if let provider = cookieProvider,
               let cookie = try? await provider(.studentServices, forceRefresh),
               !cookie.isEmpty
            {
                headers["Cookie"] = cookie
            }
            guard let req = try? HTTPRequest.make(
                baseURL: studentServicesBaseURL,
                path: path,
                queryItems: queryItems,
                headers: headers
            ),
                let resp = try? await client.executeRaw(req),
                resp.isSuccess,
                let (payload, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: resp.body),
                let dict = payload as? [String: Any]
            else {
                return nil
            }
            return dict
        }

        guard var dict = await requestSchema(forceRefresh: false) else {
            return StudentServiceFormSchema(previewTemplateURL: previewURL)
        }

        // DVSV returns HTTP 200 with submitBlockReason="AUTHENTICATION_REQUIRED" when session cookie is stale.
        // Refresh the portal SSO cookie once and retry automatically so logged-in students can submit directly.
        if cookieProvider != nil,
           JSONExtract.string(dict, keys: ["submitBlockReason"])?.uppercased() == "AUTHENTICATION_REQUIRED",
           let refreshedDict = await requestSchema(forceRefresh: true)
        {
            dict = refreshedDict
        }

        let formObj = JSONExtract.object(dict, keys: ["form"]) ?? dict
        let rawFields = JSONExtract.objectArray(formObj, keys: ["fields", "schema", "items", "sections"]) ?? []
        let fields: [StudentServiceFormField] = rawFields.enumerated().map { idx, f in
            let name = JSONExtract.string(f, keys: ["name", "key", "fieldName", "id"]) ?? "field-\(idx)"
            let label = extractLocalizedText(f["label"], preferredLanguage: language)
                ?? extractLocalizedText(f["title"], preferredLanguage: language)
                ?? JSONExtract.string(f, keys: ["label", "title"])
                ?? name
            let options = (f["options"] as? [[String: Any]])?.compactMap {
                extractLocalizedText($0["label"], preferredLanguage: language) ?? JSONExtract.string($0, keys: ["label", "value"])
            } ?? (f["options"] as? [String]) ?? []
            return StudentServiceFormField(
                id: name,
                name: name,
                label: label,
                type: JSONExtract.string(f, keys: ["type", "inputType"]) ?? "text",
                required: JSONExtract.bool(f, keys: ["required", "isRequired"]) ?? false,
                placeholder: extractLocalizedText(f["placeholder"], preferredLanguage: language)
                    ?? JSONExtract.string(f, keys: ["placeholder"]),
                options: options,
                minValue: JSONExtract.int(f, keys: ["min"]),
                maxValue: JSONExtract.int(f, keys: ["max"])
            )
        }

        let deliveryObj = JSONExtract.object(dict, keys: ["delivery"])
        let rawDeliveryOpts = deliveryObj.flatMap { JSONExtract.objectArray($0, keys: ["options"]) } ?? []
        let deliveryOptions: [StudentServiceDeliveryOption] = rawDeliveryOpts.compactMap { opt in
            guard let code = JSONExtract.string(opt, keys: ["code", "value"]) else { return nil }
            let label = extractLocalizedText(opt["label"], preferredLanguage: language)
                ?? extractLocalizedText(opt["name"], preferredLanguage: language)
                ?? defaultDeliveryLabel(code: code, language: language)
            return StudentServiceDeliveryOption(code: code, label: label)
        }

        let submission = JSONExtract.object(dict, keys: ["submission"])
        let reqFiles = submission.flatMap { JSONExtract.object($0, keys: ["requestFiles"]) }
        let idFiles = submission.flatMap { JSONExtract.object($0, keys: ["identityProofFiles"]) }

        let rawGuide = extractLocalizedText(dict["guide"], preferredLanguage: language)
        let cleanedGuide = rawGuide.map(PortalHTMLCleaner.stripToPlainText).flatMap { $0.isEmpty ? nil : $0 }

        return StudentServiceFormSchema(
            guideText: cleanedGuide,
            fields: fields,
            deliveryDefault: deliveryObj.flatMap { JSONExtract.string($0, keys: ["default"]) } ?? deliveryOptions.first?.code,
            deliveryField: deliveryObj.flatMap { JSONExtract.string($0, keys: ["field"]) } ?? "deliveryMethod",
            deliveryOptions: deliveryOptions,
            lockerSelection: deliveryObj.flatMap { JSONExtract.bool($0, keys: ["lockerSelection"]) } ?? false,
            requestFilesEnabled: reqFiles.flatMap { JSONExtract.bool($0, keys: ["enabled"]) } ?? false,
            requestFilesRequired: reqFiles.flatMap { JSONExtract.bool($0, keys: ["required"]) }
                ?? (JSONExtract.bool(dict, keys: ["requestFormRequired"]) ?? false),
            requestFilesMaxCount: reqFiles.flatMap { JSONExtract.int($0, keys: ["maxCount"]) } ?? 5,
            identityProofEnabled: idFiles.flatMap { JSONExtract.bool($0, keys: ["enabled"]) } ?? false,
            identityProofRequired: idFiles.flatMap { JSONExtract.bool($0, keys: ["required"]) } ?? false,
            identityProofMaxCount: idFiles.flatMap { JSONExtract.int($0, keys: ["maxCount"]) } ?? 5,
            canSubmit: JSONExtract.bool(dict, keys: ["canSubmit"]) ?? true,
            submitBlockReason: extractLocalizedText(dict["submitBlockReason"], preferredLanguage: language)
                ?? JSONExtract.string(dict, keys: ["submitBlockReason"]),
            previewTemplateURL: (JSONExtract.bool(dict, keys: ["requestFormRequired"]) ?? false) ? previewURL : nil
        )
    }

    public func fetchStudentServiceProfilePrefill() async -> StudentServiceProfilePrefill? {
        guard let resp = try? await executePortalRequest(
            scope: .studentServices,
            baseURL: studentServicesBaseURL,
            path: "/api/public/student-profile/me",
            method: .get
        ),
            resp.isSuccess,
            let (payload, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: resp.body),
            let root = payload as? [String: Any]
        else {
            return nil
        }
        let prof = JSONExtract.object(root, keys: ["studentProfile", "profile"]) ?? root
        return StudentServiceProfilePrefill(
            fullName: JSONExtract.string(prof, keys: ["fullName", "name"]) ?? "",
            studentCode: JSONExtract.string(prof, keys: ["studentCode", "username"]) ?? "",
            nationalID: JSONExtract.string(prof, keys: ["nationalId", "citizenId"]),
            dateOfBirth: JSONExtract.string(prof, keys: ["dateOfBirth"]),
            email: JSONExtract.string(prof, keys: ["email"]) ?? "",
            phoneNumber: JSONExtract.string(prof, keys: ["phoneNumber", "phone"]),
            className: JSONExtract.string(prof, keys: ["className"]),
            majorID: JSONExtract.string(prof, keys: ["majorId"]),
            facultyName: JSONExtract.string(prof, keys: ["facultyName"])
        )
    }

    public func fetchStudentDocumentLockers() async -> [StudentDocumentLocker] {
        guard let req = try? HTTPRequest.make(
            baseURL: studentServicesBaseURL,
            path: "/api/public/document-lockers",
            headers: ["Accept": "application/json"]
        ),
            let resp = try? await client.execute(req),
            let (payload, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: resp.body),
            let arr = payload as? [[String: Any]]
        else {
            return []
        }

        return arr.compactMap { item in
            guard let id = JSONExtract.string(item, keys: ["id"]),
                  let name = JSONExtract.string(item, keys: ["name"])
            else { return nil }
            let faculties = (JSONExtract.objectArray(item, keys: ["faculties"]) ?? [])
                .compactMap { JSONExtract.string($0, keys: ["facultyName", "name"]) }
            return StudentDocumentLocker(
                id: id,
                code: JSONExtract.string(item, keys: ["code"]) ?? id,
                name: name,
                pickupSchedule: JSONExtract.string(item, keys: ["pickupSchedule"]),
                facultyNames: faculties,
                note: JSONExtract.string(item, keys: ["instructions", "note", "description"])
            )
        }
    }

    public func fetchMyServiceApplications() async throws -> [StudentServiceApplication] {
        let resp = try await executePortalRequest(
            scope: .studentServices,
            baseURL: studentServicesBaseURL,
            path: "/api/public/my-applications",
            method: .get
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg, body: resp.body)
        }
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: resp.body)
        let rawList: [[String: Any]] = if let arr = payload as? [[String: Any]] {
            arr
        } else if let dict = payload as? [String: Any] {
            JSONExtract.objectArray(dict, keys: ["items", "applications", "data", "results"]) ?? []
        } else {
            []
        }

        return rawList.enumerated().map { idx, item in
            parseStudentServiceApplication(from: item, fallbackIndex: idx)
        }
    }

    public func fetchServiceApplicationDetail(code: String) async throws -> StudentServiceApplication {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = code.addingPercentEncoding(withAllowedCharacters: allowed) ?? code

        async let detailTask = executePortalRequest(
            scope: .studentServices,
            baseURL: studentServicesBaseURL,
            path: "/api/public/my-applications/\(encoded)",
            method: .get
        )
        async let msgTask: HTTPResponse? = try? await executePortalRequest(
            scope: .studentServices,
            baseURL: studentServicesBaseURL,
            path: "/api/public/service-requests/\(encoded)/messages",
            method: .get
        )

        let resp = try await detailTask
        let msgResp = await msgTask

        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg, body: resp.body)
        }
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: resp.body)
        guard let dict = payload as? [String: Any] else {
            throw HTTPError.invalidResponse("Không đọc được chi tiết hồ sơ")
        }

        var messages: [StudentServiceApplicationMessage] = []
        if let msgResp, msgResp.isSuccess,
           let (msgPayload, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: msgResp.body)
        {
            let rawMsgs: [[String: Any]] = if let arr = msgPayload as? [[String: Any]] {
                arr
            } else if let d = msgPayload as? [String: Any] {
                JSONExtract.objectArray(d, keys: ["items", "messages", "data"]) ?? []
            } else {
                []
            }
            messages = rawMsgs.enumerated().map { idx, m in
                parseServiceApplicationMessage(from: m, fallbackIndex: idx)
            }
        }
        return parseStudentServiceApplication(from: dict, fallbackIndex: 0, messages: messages)
    }

    public func uploadStudentServiceFile(
        data: Data,
        filename: String,
        mimeType: String,
        purpose: String = "REQUEST_FORM",
        draftID: String
    ) async throws -> String {
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()
        func appendField(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }
        appendField("module", "SERVICE_REQUEST")
        appendField("purpose", purpose)
        appendField("draftId", draftID)
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        let resp = try await executePortalRequest(
            scope: .studentServices,
            baseURL: studentServicesBaseURL,
            path: "/api/files",
            method: .post,
            body: body,
            contentType: "multipart/form-data; boundary=\(boundary)"
        )
        guard resp.isSuccess,
              let (payload, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: resp.body),
              let dict = payload as? [String: Any],
              let fileID = JSONExtract.string(dict, keys: ["id", "fileId"])
        else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Không thể tải tệp lên", body: resp.body)
        }
        return fileID
    }

    public func submitStudentServiceRequest(
        serviceCode: String,
        profile: StudentServiceProfilePrefill,
        purpose: String?,
        notes: String?,
        payloadJSON: String?,
        requestFileIDs: [String] = [],
        identityProofFileIDs: [String] = []
    ) async throws -> StudentServiceApplication {
        let payload: [String: Any] = [
            "serviceCode": serviceCode,
            "intakeId": NSNull(),
            "fullName": profile.fullName.trimmingCharacters(in: .whitespacesAndNewlines),
            "studentCode": profile.studentCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? NSNull() : profile.studentCode.trimmingCharacters(in: .whitespacesAndNewlines),
            "nationalId": profile.nationalID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? profile.nationalID! : NSNull(),
            "dateOfBirth": profile.dateOfBirth?.isEmpty == false ? profile.dateOfBirth! : NSNull(),
            "email": profile.email.trimmingCharacters(in: .whitespacesAndNewlines),
            "phoneNumber": profile.phoneNumber?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? profile.phoneNumber! : NSNull(),
            "className": profile.className?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? profile.className! : NSNull(),
            "majorId": profile.majorID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? profile.majorID! : NSNull(),
            "courseName": NSNull(),
            "purpose": purpose?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? purpose! : NSNull(),
            "notes": notes?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? notes! : NSNull(),
            "payloadJson": payloadJSON ?? NSNull(),
            "requestFileIds": requestFileIDs,
            "identityProofFileIds": identityProofFileIDs,
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let resp = try await executePortalRequest(
            scope: .studentServices,
            baseURL: studentServicesBaseURL,
            path: "/api/public/service-requests",
            method: .post,
            body: body
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Gửi hồ sơ thất bại", body: resp.body)
        }
        if let (unwrapped, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: resp.body),
           let dict = unwrapped as? [String: Any]
        {
            return parseStudentServiceApplication(from: dict, fallbackIndex: 0)
        }
        return StudentServiceApplication(id: UUID().uuidString, code: "NEW", serviceCode: serviceCode, serviceName: serviceCode, status: "SUBMITTED")
    }

    public func cancelStudentServiceRequest(code: String, reason: String? = nil) async throws {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = code.addingPercentEncoding(withAllowedCharacters: allowed) ?? code
        let trimmed = reason?.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload: [String: Any] = ["reason": (trimmed?.isEmpty == false ? trimmed! : NSNull())]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let resp = try await executePortalRequest(
            scope: .studentServices,
            baseURL: studentServicesBaseURL,
            path: "/api/public/service-requests/\(encoded)/cancel",
            method: .post,
            body: body
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Không thể hủy hồ sơ", body: resp.body)
        }
    }

    public func sendStudentServiceMessage(code: String, message: String) async throws -> StudentServiceApplicationMessage {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = code.addingPercentEncoding(withAllowedCharacters: allowed) ?? code
        let body = try JSONSerialization.data(withJSONObject: ["message": message.trimmingCharacters(in: .whitespacesAndNewlines)])
        let resp = try await executePortalRequest(
            scope: .studentServices,
            baseURL: studentServicesBaseURL,
            path: "/api/public/service-requests/\(encoded)/messages",
            method: .post,
            body: body
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Gửi tin nhắn thất bại", body: resp.body)
        }
        if let (unwrapped, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: resp.body),
           let dict = unwrapped as? [String: Any]
        {
            return parseServiceApplicationMessage(from: dict, fallbackIndex: 0)
        }
        return StudentServiceApplicationMessage(id: UUID().uuidString, senderName: "Bạn", content: message, createdAt: Date(), isStaff: false)
    }

    public func fetchStudentServicePaymentQR(code: String) async throws -> StudentServicePaymentQR {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = code.addingPercentEncoding(withAllowedCharacters: allowed) ?? code
        let body = try JSONSerialization.data(withJSONObject: ["preferredBankCode": NSNull()])
        let resp = try await executePortalRequest(
            scope: .studentServices,
            baseURL: studentServicesBaseURL,
            path: "/api/public/service-requests/\(encoded)/payment/qr",
            method: .post,
            body: body
        )
        guard resp.isSuccess,
              let (unwrapped, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: resp.body),
              let dict = unwrapped as? [String: Any]
        else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Chưa tạo được mã QR thanh toán", body: resp.body)
        }
        let rawQRURL = JSONExtract.string(dict, keys: ["qrImageUrl", "qrUrl", "qrDataUrl"])
        return StudentServicePaymentQR(
            qrImageURL: rawQRURL.flatMap { URL(string: $0, relativeTo: studentServicesBaseURL)?.absoluteURL },
            qrContent: JSONExtract.string(dict, keys: ["qrCode", "qrContent", "emvQr"]),
            bankName: JSONExtract.string(dict, keys: ["bankName", "bankCode"]),
            accountNumber: JSONExtract.string(dict, keys: ["accountNumber", "bankAccount"]),
            accountName: JSONExtract.string(dict, keys: ["accountName", "beneficiaryName"]),
            amount: JSONExtract.double(dict, keys: ["amount", "feeAmount"]),
            transferContent: JSONExtract.string(dict, keys: ["transferContent", "description", "paymentReference"])
        )
    }

    private func parseStudentServiceApplication(
        from item: [String: Any],
        fallbackIndex: Int,
        messages: [StudentServiceApplicationMessage] = []
    ) -> StudentServiceApplication {
        let serviceObj = JSONExtract.object(item, keys: ["service", "serviceCatalog"])
        let serviceName = extractLocalizedText(item["serviceName"])
            ?? serviceObj.flatMap { extractLocalizedText($0["name"]) }
            ?? JSONExtract.string(item, keys: ["serviceName", "applicationType", "title"])
            ?? "Hồ sơ dịch vụ"
        return StudentServiceApplication(
            id: JSONExtract.string(item, keys: ["id"]) ?? "app-\(fallbackIndex)",
            code: JSONExtract.string(item, keys: ["requestCode", "code", "applicationCode", "referenceCode"]) ?? "#\(fallbackIndex + 1)",
            serviceCode: JSONExtract.string(item, keys: ["serviceCode"]) ?? serviceObj.flatMap { JSONExtract.string($0, keys: ["code"]) },
            serviceName: serviceName,
            status: JSONExtract.string(item, keys: ["statusCode", "status", "state"]) ?? "SUBMITTED",
            deliveryMethod: JSONExtract.string(item, keys: ["deliveryMethod"]),
            feeAmount: JSONExtract.double(item, keys: ["feeAmount", "amount"]) ?? 0,
            paymentRequired: JSONExtract.bool(item, keys: ["paymentRequired"]) ?? false,
            paymentStatus: JSONExtract.string(item, keys: ["paymentStatus"]),
            createdAt: JSONExtract.date(item, keys: ["createdAtUtc", "createdAt", "submittedAt"]),
            updatedAt: JSONExtract.date(item, keys: ["updatedAtUtc", "updatedAt"]),
            note: JSONExtract.string(item, keys: ["note", "notes", "rejectionReason", "resultNote", "summary"]),
            messages: messages
        )
    }

    private func parseServiceApplicationMessage(from m: [String: Any], fallbackIndex: Int) -> StudentServiceApplicationMessage {
        let role = JSONExtract.string(m, keys: ["senderRole", "role"])?.uppercased() ?? ""
        let isStaff = JSONExtract.bool(m, keys: ["isStaff", "isFromStaff"])
            ?? (!role.isEmpty && role != "STUDENT" && role != "USER" && role != "APPLICANT")
        return StudentServiceApplicationMessage(
            id: JSONExtract.string(m, keys: ["id"]) ?? "dvsv-msg-\(fallbackIndex)",
            senderName: JSONExtract.string(m, keys: ["senderName", "authorName"]) ?? (isStaff ? "Chuyên viên" : "Sinh viên"),
            content: PortalHTMLCleaner.stripToPlainText(JSONExtract.string(m, keys: ["message", "content", "body"]) ?? ""),
            createdAt: JSONExtract.date(m, keys: ["createdAtUtc", "createdAt"]),
            isStaff: isStaff
        )
    }

    private func defaultDeliveryLabel(code: String, language: AppLanguage) -> String {
        switch code.lowercased() {
        case "in_person": language == .en ? "In-person pickup" : "Nhận trực tiếp tại trường"
        case "locker": language == .en ? "Faculty locker pickup" : "Nhận tại tủ giấy tờ Khoa"
        case "email", "online": language == .en ? "Receive digitally via email" : "Nhận bản điện tử / email"
        default: code
        }
    }

    private func parseStudentServiceItem(from dict: [String: Any]) -> StudentServiceItem? {
        guard let id = JSONExtract.string(dict, keys: ["id"]) else { return nil }
        let code = JSONExtract.string(dict, keys: ["code"]) ?? id
        let slug = JSONExtract.string(dict, keys: ["slug"]) ?? code
        let name = extractLocalizedText(dict["name"]) ?? slug
        let desc = extractLocalizedText(dict["description"])
        let submission = JSONExtract.object(dict, keys: ["submission"])
        let requestFiles = submission.flatMap { JSONExtract.object($0, keys: ["requestFiles"]) }
        let quota = submission.flatMap { JSONExtract.object($0, keys: ["quota"]) }
        let availability = JSONExtract.object(dict, keys: ["availability"])
        let reqFields = (submission?["requiredFields"] as? [String]) ?? []

        return StudentServiceItem(
            id: id,
            code: code,
            slug: slug,
            name: name,
            description: desc,
            iconName: JSONExtract.string(dict, keys: ["icon"]),
            feeAmount: JSONExtract.double(dict, keys: ["feeAmount"]) ?? 0,
            feeCurrency: JSONExtract.string(dict, keys: ["feeCurrency"]) ?? "VND",
            paymentRequired: JSONExtract.bool(dict, keys: ["paymentRequired"]) ?? false,
            canSubmit: JSONExtract.bool(dict, keys: ["canSubmit"]) ?? true,
            isOpen: availability.flatMap { JSONExtract.bool($0, keys: ["isOpen", "isActive"]) } ?? true,
            isComingSoon: JSONExtract.bool(dict, keys: ["isComingSoon"]) ?? false,
            requiresRequestFiles: requestFiles.flatMap { JSONExtract.bool($0, keys: ["required"]) }
                ?? (JSONExtract.bool(dict, keys: ["requestFormRequired"]) ?? false),
            requiredFields: reqFields,
            maxSubmissions: quota.flatMap { JSONExtract.int($0, keys: ["maxSubmissions"]) }
        )
    }

    private func extractLocalizedText(_ raw: Any?, preferredLanguage: AppLanguage = .vi) -> String? {
        if let str = raw as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let dict = raw as? [String: Any] {
            let keys = preferredLanguage == .en
                ? ["text", "en", "vi", "fallback", "value"]
                : ["text", "vi", "fallback", "en", "value"]
            return JSONExtract.string(dict, keys: keys)
        }
        return nil
    }

    // MARK: - 4. Sổ tay sinh viên (Heyzine direct PDF -> Native PDFKit)

    public func fetchStudentHandbookPDFFile() async throws -> URL {
        if let cached = await pdfDiskCache.cachedFileURL(forBookID: Self.handbookCacheKey) {
            return cached
        }

        // Resolve the active PDF URL from Heyzine flipbook HTML, falling back to the verified CDN PDF.
        var pdfURL = Self.fallbackHandbookPDFURL
        if let htmlResp = try? await client.execute(
            HTTPRequest(url: environment.handbookURL, headers: ["Accept": "text/html"], timeoutInterval: 12)
        ) {
            let html = String(data: htmlResp.body, encoding: .utf8) ?? ""
            let pdfPattern = #/https://cdnm\.heyzine\.com/files/uploaded/[A-Za-z0-9/_\-\.]+\.pdf/#
            if let match = html.firstMatch(of: pdfPattern),
               let discovered = URL(string: String(match.0))
            {
                pdfURL = discovered
            }
        }

        let pdfResp = try await client.execute(
            HTTPRequest(url: pdfURL, headers: ["Accept": "application/pdf"], timeoutInterval: 30)
        )
        return try await pdfDiskCache.storeData(pdfResp.body, forBookID: Self.handbookCacheKey)
    }

    // MARK: - 5. Tiếng nói của bạn (voice.vau.edu.vn)

    public func fetchVoiceSidebar() async -> VoiceSidebarSummary {
        guard let req = try? HTTPRequest.make(
            baseURL: environment.voiceBaseURL,
            path: "/api/feedback/forum/sidebar",
            headers: ["Accept": "application/json"]
        ),
            let resp = try? await client.execute(req),
            let root = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any]
        else {
            return VoiceSidebarSummary()
        }

        let week = JSONExtract.object(root, keys: ["week"]) ?? [:]
        let rawTrending = JSONExtract.objectArray(root, keys: ["trending"]) ?? []
        let trending = rawTrending.compactMap { item -> VoiceTrendingEntry? in
            guard let id = JSONExtract.string(item, keys: ["id"]),
                  let name = JSONExtract.string(item, keys: ["name"])
            else { return nil }
            return VoiceTrendingEntry(
                id: id,
                name: name,
                count: JSONExtract.int(item, keys: ["count"]) ?? 0,
                kind: JSONExtract.string(item, keys: ["kind"]) ?? "department"
            )
        }
        return VoiceSidebarSummary(
            weekNewCount: JSONExtract.int(week, keys: ["newCount"]) ?? 0,
            weekRespondedCount: JSONExtract.int(week, keys: ["respondedCount"]) ?? 0,
            weekResponseRate: JSONExtract.double(week, keys: ["responseRate"]) ?? 0,
            trending: trending
        )
    }

    public func fetchVoiceDepartments() async -> [PortalDepartment] {
        await fetchDepartmentsList(
            baseURL: environment.voiceBaseURL,
            queryItems: [URLQueryItem(name: "forFeedback", value: "true")]
        )
    }

    public func fetchVoiceTopics() async -> [VoiceFeedbackTopic] {
        guard let req = try? HTTPRequest.make(
            baseURL: environment.voiceBaseURL,
            path: "/api/feedback/topics",
            headers: ["Accept": "application/json"]
        ),
            let resp = try? await client.execute(req),
            let arr = try? JSONSerialization.jsonObject(with: resp.body) as? [[String: Any]]
        else {
            return []
        }

        return arr.compactMap { item in
            guard let id = JSONExtract.string(item, keys: ["id"]),
                  let name = JSONExtract.string(item, keys: ["name"])
            else { return nil }
            return VoiceFeedbackTopic(
                id: id,
                name: name,
                description: JSONExtract.string(item, keys: ["description"])
            )
        }
    }

    public func fetchVoiceForumPage(
        page: Int = 1,
        limit: Int = 20,
        query: String? = nil,
        departmentID: String? = nil,
        topicID: String? = nil,
        replyStatus: String? = nil
    ) async throws -> VoiceFeedbackPage {
        var queryItems = [
            URLQueryItem(name: "page", value: "\(max(1, page))"),
            URLQueryItem(name: "limit", value: "\(max(1, limit))"),
        ]
        if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            queryItems.append(URLQueryItem(name: "q", value: q))
        }
        if let departmentID, !departmentID.isEmpty {
            queryItems.append(URLQueryItem(name: "departmentId", value: departmentID))
        }
        if let topicID, !topicID.isEmpty {
            queryItems.append(URLQueryItem(name: "topicId", value: topicID))
        }
        if let replyStatus, !replyStatus.isEmpty {
            queryItems.append(URLQueryItem(name: "replyStatus", value: replyStatus))
        }

        let req = try HTTPRequest.make(
            baseURL: environment.voiceBaseURL,
            path: "/api/feedback/forum",
            queryItems: queryItems,
            headers: ["Accept": "application/json"]
        )
        let resp = try await client.execute(req)
        guard let root = try JSONSerialization.jsonObject(with: resp.body) as? [String: Any] else {
            return VoiceFeedbackPage(items: [], page: page, totalPages: 1, total: 0)
        }
        let rawItems = JSONExtract.objectArray(root, keys: ["items"]) ?? []
        let pagination = JSONExtract.object(root, keys: ["pagination"]) ?? [:]
        return VoiceFeedbackPage(
            items: rawItems.compactMap(parseVoicePost),
            page: JSONExtract.int(pagination, keys: ["page"]) ?? page,
            totalPages: JSONExtract.int(pagination, keys: ["totalPages"]) ?? 1,
            total: JSONExtract.int(pagination, keys: ["total"]) ?? rawItems.count
        )
    }

    public func fetchVoicePostDetail(id: String) async throws -> VoiceFeedbackPost {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
        let req = try HTTPRequest.make(
            baseURL: environment.voiceBaseURL,
            path: "/api/feedback/forum/\(encoded)",
            headers: ["Accept": "application/json"]
        )
        let resp = try await client.execute(req)
        guard let dict = try JSONSerialization.jsonObject(with: resp.body) as? [String: Any],
              let post = parseVoicePost(from: dict)
        else {
            throw HTTPError.invalidResponse("Không đọc được chi tiết góp ý")
        }
        return post
    }

    public func toggleVoiceReaction(
        postID: String,
        type: String = "LIKE"
    ) async throws -> (counts: [String: Int], total: Int, myReaction: String?) {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = postID.addingPercentEncoding(withAllowedCharacters: allowed) ?? postID
        let body = try JSONSerialization.data(withJSONObject: ["type": type])
        let resp = try await executeOptionalPortalRequest(
            scope: .voice,
            baseURL: environment.voiceBaseURL,
            path: "/api/feedback/forum/\(encoded)/reactions",
            method: .post,
            body: body
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg, body: resp.body)
        }
        let dict = (try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any]) ?? [:]
        let rawCounts = (dict["reactionCounts"] as? [String: Any]) ?? [:]
        var typedCounts: [String: Int] = [:]
        var total = 0
        for (key, val) in rawCounts {
            let n = (val as? Int) ?? (val as? NSNumber)?.intValue ?? 0
            if n > 0 { typedCounts[key.uppercased()] = n }
            total += n
        }
        let myReaction = JSONExtract.string(dict, keys: ["myReaction"])
        return (typedCounts, total, myReaction)
    }

    public func uploadVoiceFeedbackImage(
        data: Data,
        filename: String = "feedback.jpg",
        mimeType: String = "image/jpeg"
    ) async throws -> URL {
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        let resp = try await executeOptionalPortalRequest(
            scope: .voice,
            baseURL: environment.voiceBaseURL,
            path: "/api/upload/feedback",
            method: .post,
            body: body,
            contentType: "multipart/form-data; boundary=\(boundary)"
        )
        guard resp.isSuccess,
              let dict = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any],
              let rawURL = JSONExtract.string(dict, keys: ["url"]),
              let resolved = resolveVoiceAssetURL(rawURL)
        else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Không thể tải ảnh lên", body: resp.body)
        }
        return resolved
    }

    public func submitVoiceFeedback(
        content: String,
        departmentIDs: [String],
        topicIDs: [String],
        imageURLs: [URL] = []
    ) async throws {
        var finalContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        for imgURL in imageURLs {
            let src = imgURL.host == environment.voiceBaseURL.host ? imgURL.path : imgURL.absoluteString
            finalContent += "<img src=\"\(src)\" alt=\"\" />"
        }
        let payload: [String: Any] = [
            "content": finalContent,
            "departmentIds": departmentIDs,
            "topicIds": topicIDs,
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let resp = try await executeOptionalPortalRequest(
            scope: .voice,
            baseURL: environment.voiceBaseURL,
            path: "/api/feedback",
            method: .post,
            body: body
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg, body: resp.body)
        }
    }

    private func resolveVoiceAssetURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("http://voice.vau.edu.vn/") {
            return URL(string: "https://voice.vau.edu.vn/" + trimmed.dropFirst("http://voice.vau.edu.vn/".count))
        }
        if trimmed.hasPrefix("http://support.vau.edu.vn/") {
            return URL(string: "https://support.vau.edu.vn/" + trimmed.dropFirst("http://support.vau.edu.vn/".count))
        }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return URL(string: trimmed)
        }
        return URL(string: trimmed, relativeTo: environment.voiceBaseURL)?.absoluteURL
    }

    private func extractInlineImageURLs(from html: String) -> [URL] {
        let imgPattern = #/<img[^>]*src=["']([^"']+)["'][^>]*>/#.ignoresCase()
        var urls: [URL] = []
        for match in html.matches(of: imgPattern) {
            let raw = String(match.output.1)
            if let resolved = resolveVoiceAssetURL(raw) {
                urls.append(resolved)
            }
        }
        return urls
    }

    private func parseVoicePost(from dict: [String: Any]) -> VoiceFeedbackPost? {
        guard let id = JSONExtract.string(dict, keys: ["id"]) else { return nil }
        let rawContent = JSONExtract.string(dict, keys: ["content"]) ?? ""
        let postImages = extractInlineImageURLs(from: rawContent)
        let deptNames = (dict["departmentNames"] as? [String])
            ?? JSONExtract.string(dict, keys: ["departmentName"]).map { [$0] }
            ?? []
        let topicNames = (dict["topicNames"] as? [String])
            ?? JSONExtract.string(dict, keys: ["topicName"]).map { [$0] }
            ?? []
        let rawCounts = (dict["reactionCounts"] as? [String: Any]) ?? [:]
        var typedCounts: [String: Int] = [:]
        var totalReactions = 0
        for (key, val) in rawCounts {
            let n = (val as? Int) ?? (val as? NSNumber)?.intValue ?? 0
            if n > 0 { typedCounts[key.uppercased()] = n }
            totalReactions += n
        }
        let rawReplies = JSONExtract.objectArray(dict, keys: ["replies"]) ?? []
        let replies = rawReplies.enumerated().map { idx, rep in
            let repRaw = JSONExtract.string(rep, keys: ["content"]) ?? ""
            return VoiceFeedbackReply(
                id: JSONExtract.string(rep, keys: ["id"]) ?? "rep-\(idx)",
                authorLabel: JSONExtract.string(rep, keys: ["authorLabel", "authorName"]) ?? "Đơn vị phụ trách",
                content: PortalHTMLCleaner.stripToPlainText(repRaw),
                imageURLs: extractInlineImageURLs(from: repRaw),
                createdAt: JSONExtract.date(rep, keys: ["createdAt"]),
                isOfficialDepartment: JSONExtract.string(rep, keys: ["source"])?.uppercased() == "DEPARTMENT"
            )
        }

        return VoiceFeedbackPost(
            id: id,
            authorLabel: JSONExtract.string(dict, keys: ["authorLabel"]) ?? "Ẩn danh",
            content: PortalHTMLCleaner.stripToPlainText(rawContent),
            imageURLs: postImages,
            createdAt: JSONExtract.date(dict, keys: ["createdAt"]),
            departmentNames: deptNames,
            topicNames: topicNames,
            replyCount: max(JSONExtract.int(dict, keys: ["replyCount"]) ?? 0, replies.count),
            reactionCounts: typedCounts,
            totalReactions: totalReactions,
            myReaction: JSONExtract.string(dict, keys: ["myReaction"]),
            slaTone: JSONExtract.string(dict, keys: ["slaTone"]),
            slaLabel: JSONExtract.string(dict, keys: ["slaLabel"]),
            replies: replies
        )
    }

    // MARK: - 6. Trung tâm hỗ trợ (support.vau.edu.vn)

    public func fetchSupportDepartments() async -> [PortalDepartment] {
        await fetchDepartmentsList(baseURL: environment.supportBaseURL, queryItems: [])
    }

    public func fetchSupportTags(activeOnly: Bool = true) async -> [SupportTag] {
        var queryItems: [URLQueryItem] = []
        if activeOnly {
            queryItems.append(URLQueryItem(name: "activeOnly", value: "true"))
        }
        guard let req = try? HTTPRequest.make(
            baseURL: environment.supportBaseURL,
            path: "/api/tags",
            queryItems: queryItems,
            headers: ["Accept": "application/json"]
        ),
            let resp = try? await client.execute(req),
            let arr = try? JSONSerialization.jsonObject(with: resp.body) as? [[String: Any]]
        else {
            return []
        }
        return arr.compactMap { item in
            guard let id = JSONExtract.string(item, keys: ["id"]),
                  let name = JSONExtract.string(item, keys: ["name"])
            else { return nil }
            let deptObj = JSONExtract.object(item, keys: ["department"])
            return SupportTag(
                id: id,
                name: name,
                colorHex: JSONExtract.string(item, keys: ["color"]),
                departmentID: JSONExtract.string(item, keys: ["departmentId"])
                    ?? deptObj.flatMap { JSONExtract.string($0, keys: ["id"]) },
                departmentName: deptObj.flatMap { JSONExtract.string($0, keys: ["name"]) },
                isActive: JSONExtract.bool(item, keys: ["isActive"]) ?? true
            )
        }
    }

    public func fetchSupportAnnouncements() async -> [SupportAnnouncement] {
        guard let req = try? HTTPRequest.make(
            baseURL: environment.supportBaseURL,
            path: "/api/announcements",
            queryItems: [URLQueryItem(name: "activeOnly", value: "true")],
            headers: ["Accept": "application/json"]
        ),
            let resp = try? await client.execute(req),
            let arr = try? JSONSerialization.jsonObject(with: resp.body) as? [[String: Any]]
        else {
            return []
        }
        return arr.compactMap { item in
            guard let id = JSONExtract.string(item, keys: ["id"]),
                  let title = JSONExtract.string(item, keys: ["title"])
            else { return nil }
            return SupportAnnouncement(
                id: id,
                title: title,
                content: PortalHTMLCleaner.stripToPlainText(JSONExtract.string(item, keys: ["content", "message"]) ?? ""),
                type: JSONExtract.string(item, keys: ["type"]) ?? "INFO"
            )
        }
    }

    public func fetchMySupportTickets(status: String? = nil) async throws -> [SupportTicketItem] {
        var queryItems: [URLQueryItem] = []
        if let status, !status.isEmpty {
            queryItems.append(URLQueryItem(name: "status", value: status))
        }
        let effectiveResp = try await executePortalRequest(
            scope: .support,
            baseURL: environment.supportBaseURL,
            path: "/api/my-tickets",
            queryItems: queryItems,
            method: .get
        )
        guard effectiveResp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: effectiveResp.body)
            throw HTTPError.httpStatus(code: effectiveResp.statusCode, message: msg, body: effectiveResp.body)
        }
        guard let obj = try? JSONSerialization.jsonObject(with: effectiveResp.body) else {
            return []
        }
        let rawItems: [[String: Any]] = if let arr = obj as? [[String: Any]] {
            arr
        } else if let dict = obj as? [String: Any] {
            JSONExtract.objectArray(dict, keys: ["tickets", "items", "data", "results"]) ?? []
        } else {
            []
        }
        return rawItems.enumerated().map { idx, item in
            parseSupportTicket(from: item, fallbackIndex: idx)
        }
    }

    public func fetchSupportTicketDetail(id: String) async throws -> SupportTicketItem {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id

        async let detailRespTask = executePortalRequest(
            scope: .support,
            baseURL: environment.supportBaseURL,
            path: "/api/tickets/\(encoded)",
            method: .get
        )
        async let commentsRespTask: HTTPResponse? = try? await executePortalRequest(
            scope: .support,
            baseURL: environment.supportBaseURL,
            path: "/api/tickets/\(encoded)/comments",
            method: .get
        )

        let resp = try await detailRespTask
        let commentsResp = await commentsRespTask

        guard resp.isSuccess,
              let dict = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any]
        else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg, body: resp.body)
        }
        let inner = JSONExtract.object(dict, keys: ["ticket", "data"]) ?? dict
        var parsed = parseSupportTicket(from: inner, fallbackIndex: 0)

        if let commentsResp, commentsResp.isSuccess,
           let rawComments = try? JSONSerialization.jsonObject(with: commentsResp.body) as? [[String: Any]]
        {
            let fetchedMessages = rawComments.enumerated().map { idx, item in
                parseSupportComment(from: item, fallbackIndex: idx)
            }
            parsed = SupportTicketItem(
                id: parsed.id,
                ticketNumber: parsed.ticketNumber,
                code: parsed.code,
                title: parsed.title,
                description: parsed.description,
                status: parsed.status,
                priority: parsed.priority,
                tagID: parsed.tagID,
                tagName: parsed.tagName,
                tagColorHex: parsed.tagColorHex,
                departmentID: parsed.departmentID,
                departmentName: parsed.departmentName,
                assignedUserName: parsed.assignedUserName,
                creatorName: parsed.creatorName,
                imageURLs: parsed.imageURLs,
                createdAt: parsed.createdAt,
                updatedAt: parsed.updatedAt,
                messages: fetchedMessages,
                history: parsed.history
            )
        }

        // Mirror web portal: mark ticket notifications read asynchronously.
        let readPayload = try? JSONSerialization.data(withJSONObject: [
            "contextType": "TICKET",
            "parentId": id,
        ])
        if let readPayload {
            _ = try? await executePortalRequest(
                scope: .support,
                baseURL: environment.supportBaseURL,
                path: "/api/notifications/read",
                method: .patch,
                body: readPayload
            )
        }

        return parsed
    }

    public func createSupportTicket(
        title: String,
        description: String,
        tagID: String,
        priority: SupportTicketPriority = .normal,
        imageURLs: [URL] = []
    ) async throws -> SupportTicketItem {
        let payload: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespacesAndNewlines),
            "description": description.trimmingCharacters(in: .whitespacesAndNewlines),
            "tagId": tagID,
            "priority": priority.rawValue,
            "images": imageURLs.map(\.absoluteString),
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let resp = try await executePortalRequest(
            scope: .support,
            baseURL: environment.supportBaseURL,
            path: "/api/tickets",
            method: .post,
            body: body
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg, body: resp.body)
        }
        if let dict = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any] {
            let inner = JSONExtract.object(dict, keys: ["ticket", "data"]) ?? dict
            return parseSupportTicket(from: inner, fallbackIndex: 0)
        }
        return SupportTicketItem(id: UUID().uuidString, code: "NEW", title: title, description: description, status: "PENDING")
    }

    public func updateSupportTicket(
        id: String,
        title: String,
        description: String,
        tagID: String,
        priority: SupportTicketPriority = .normal,
        imageURLs: [URL] = []
    ) async throws -> SupportTicketItem {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
        let payload: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespacesAndNewlines),
            "description": description.trimmingCharacters(in: .whitespacesAndNewlines),
            "tagId": tagID,
            "priority": priority.rawValue,
            "images": imageURLs.map(\.absoluteString),
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let resp = try await executePortalRequest(
            scope: .support,
            baseURL: environment.supportBaseURL,
            path: "/api/tickets/\(encoded)",
            method: .put,
            body: body
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg, body: resp.body)
        }
        if let dict = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any] {
            let inner = JSONExtract.object(dict, keys: ["ticket", "data"]) ?? dict
            return parseSupportTicket(from: inner, fallbackIndex: 0)
        }
        return try await fetchSupportTicketDetail(id: id)
    }

    public func deleteSupportTicket(id: String) async throws {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
        let resp = try await executePortalRequest(
            scope: .support,
            baseURL: environment.supportBaseURL,
            path: "/api/tickets/\(encoded)",
            method: .delete
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg, body: resp.body)
        }
    }

    public func postSupportTicketComment(
        ticketID: String,
        comment: String,
        imageURLs: [URL] = []
    ) async throws -> SupportTicketMessage {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = ticketID.addingPercentEncoding(withAllowedCharacters: allowed) ?? ticketID
        let payload: [String: Any] = [
            "comment": comment.trimmingCharacters(in: .whitespacesAndNewlines),
            "images": imageURLs.map(\.absoluteString),
            "isInternal": false,
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let resp = try await executePortalRequest(
            scope: .support,
            baseURL: environment.supportBaseURL,
            path: "/api/tickets/\(encoded)/comments",
            method: .post,
            body: body
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg, body: resp.body)
        }
        if let dict = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any] {
            return parseSupportComment(from: dict, fallbackIndex: 0)
        }
        return SupportTicketMessage(
            id: UUID().uuidString,
            authorName: "Bạn",
            content: comment,
            imageURLs: imageURLs,
            createdAt: Date(),
            isStaff: false
        )
    }

    public func uploadSupportImage(
        data: Data,
        filename: String = "photo.jpg",
        mimeType: String = "image/jpeg"
    ) async throws -> URL {
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        let resp = try await executePortalRequest(
            scope: .support,
            baseURL: environment.supportBaseURL,
            path: "/api/upload",
            method: .post,
            body: body,
            contentType: "multipart/form-data; boundary=\(boundary)"
        )
        guard resp.isSuccess,
              let dict = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any],
              let rawURL = JSONExtract.string(dict, keys: ["url"]),
              let normalized = normalizeSupportAssetURL(rawURL)
        else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Không thể tải ảnh lên", body: resp.body)
        }
        return normalized
    }

    public func fetchSupportNotifications() async -> (unreadCount: Int, items: [SupportNotificationItem]) {
        guard let resp = try? await executePortalRequest(
            scope: .support,
            baseURL: environment.supportBaseURL,
            path: "/api/notifications",
            method: .get
        ),
            resp.isSuccess,
            let dict = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any]
        else {
            return (0, [])
        }
        let unread = JSONExtract.int(dict, keys: ["unreadCount"]) ?? 0
        let raw = JSONExtract.objectArray(dict, keys: ["notifications"]) ?? []
        let items = raw.enumerated().map { idx, n in
            SupportNotificationItem(
                id: JSONExtract.string(n, keys: ["id", "sourceId"]) ?? "notif-\(idx)",
                sourceType: JSONExtract.string(n, keys: ["sourceType"]) ?? "TICKET",
                sourceID: JSONExtract.string(n, keys: ["sourceId", "id"]) ?? "",
                title: JSONExtract.string(n, keys: ["title"]) ?? "Thông báo hỗ trợ",
                message: PortalHTMLCleaner.stripToPlainText(JSONExtract.string(n, keys: ["message", "body"]) ?? ""),
                href: JSONExtract.string(n, keys: ["href"]),
                createdAt: JSONExtract.date(n, keys: ["createdAt"])
            )
        }
        return (max(unread, items.count), items)
    }

    public func markSupportNotificationRead(sourceType: String? = nil, sourceID: String? = nil, all: Bool = false) async {
        var payload: [String: Any] = [:]
        if all {
            payload["all"] = true
        } else if let sourceType, let sourceID {
            payload["sourceType"] = sourceType
            payload["sourceId"] = sourceID
        } else {
            return
        }
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return }
        _ = try? await executePortalRequest(
            scope: .support,
            baseURL: environment.supportBaseURL,
            path: "/api/notifications/read",
            method: .patch,
            body: body
        )
    }

    public func fetchSupportHelpCategories(
        query: String? = nil
    ) async -> (categories: [SupportHelpCategory], searchResults: [SupportHelpArticleSummary]) {
        var queryItems: [URLQueryItem] = []
        if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            queryItems.append(URLQueryItem(name: "q", value: q))
        }
        guard let req = try? HTTPRequest.make(
            baseURL: environment.supportBaseURL,
            path: "/api/help/categories",
            queryItems: queryItems,
            headers: ["Accept": "application/json"]
        ),
            let resp = try? await client.execute(req),
            let dict = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any]
        else {
            return ([], [])
        }

        let rawCats = JSONExtract.objectArray(dict, keys: ["categories"]) ?? []
        let categories = rawCats.compactMap { c -> SupportHelpCategory? in
            guard let id = JSONExtract.string(c, keys: ["id"]),
                  let name = JSONExtract.string(c, keys: ["name"]),
                  let slug = JSONExtract.string(c, keys: ["slug"])
            else { return nil }
            let countObj = JSONExtract.object(c, keys: ["_count"])
            let rawArticles = JSONExtract.objectArray(c, keys: ["articles"]) ?? []
            let articles = rawArticles.compactMap { a -> SupportHelpArticleSummary? in
                guard let aid = JSONExtract.string(a, keys: ["id"]),
                      let title = JSONExtract.string(a, keys: ["title"]),
                      let aslug = JSONExtract.string(a, keys: ["slug"])
                else { return nil }
                return SupportHelpArticleSummary(
                    id: aid,
                    title: title,
                    slug: aslug,
                    categorySlug: slug,
                    categoryName: name,
                    locked: JSONExtract.bool(a, keys: ["locked"]) ?? false
                )
            }
            let rawUpcoming = JSONExtract.objectArray(c, keys: ["upcomingFeatures"]) ?? []
            let upcoming = rawUpcoming.compactMap { u -> SupportHelpUpcomingFeature? in
                guard let uid = JSONExtract.string(u, keys: ["id"]),
                      let uname = JSONExtract.string(u, keys: ["name"])
                else { return nil }
                return SupportHelpUpcomingFeature(
                    id: uid,
                    name: uname,
                    expectedDate: JSONExtract.date(u, keys: ["expectedDate"])
                )
            }
            return SupportHelpCategory(
                id: id,
                name: name,
                slug: slug,
                articleCount: countObj.flatMap { JSONExtract.int($0, keys: ["articles"]) } ?? articles.count,
                articles: articles,
                upcomingFeatures: upcoming
            )
        }

        let rawResults = JSONExtract.objectArray(dict, keys: ["searchResults"]) ?? []
        let searchResults = rawResults.compactMap { r -> SupportHelpArticleSummary? in
            guard let id = JSONExtract.string(r, keys: ["id"]),
                  let title = JSONExtract.string(r, keys: ["title"]),
                  let slug = JSONExtract.string(r, keys: ["slug"])
            else { return nil }
            let catObj = JSONExtract.object(r, keys: ["category"])
            return SupportHelpArticleSummary(
                id: id,
                title: title,
                slug: slug,
                categorySlug: catObj.flatMap { JSONExtract.string($0, keys: ["slug"]) } ?? "",
                categoryName: catObj.flatMap { JSONExtract.string($0, keys: ["name"]) } ?? "",
                locked: JSONExtract.bool(r, keys: ["locked"]) ?? false
            )
        }

        return (categories, searchResults)
    }

    public func fetchSupportHelpArticle(slug: String, categorySlug: String) async throws -> SupportHelpArticleDetail {
        let allowed = CharacterSet.urlPathAllowed
        let encodedSlug = slug.addingPercentEncoding(withAllowedCharacters: allowed) ?? slug
        let req = try HTTPRequest.make(
            baseURL: environment.supportBaseURL,
            path: "/api/help/articles/\(encodedSlug)",
            queryItems: [URLQueryItem(name: "categorySlug", value: categorySlug)],
            headers: ["Accept": "application/json"]
        )
        let resp = try await client.execute(req)
        guard let dict = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any] else {
            throw HTTPError.invalidResponse("Không đọc được nội dung hướng dẫn")
        }
        let catObj = JSONExtract.object(dict, keys: ["category"])
        let rawFiles = (dict["files"] as? [String]) ?? []
        let fileURLs = rawFiles.compactMap(normalizeSupportAssetURL)
        return SupportHelpArticleDetail(
            id: JSONExtract.string(dict, keys: ["id"]) ?? slug,
            title: JSONExtract.string(dict, keys: ["title"]) ?? slug,
            slug: JSONExtract.string(dict, keys: ["slug"]) ?? slug,
            categoryName: catObj.flatMap { JSONExtract.string($0, keys: ["name"]) } ?? "",
            categorySlug: catObj.flatMap { JSONExtract.string($0, keys: ["slug"]) } ?? categorySlug,
            content: PortalHTMLCleaner.stripToPlainText(JSONExtract.string(dict, keys: ["content"]) ?? ""),
            fileURLs: fileURLs,
            updatedAt: JSONExtract.date(dict, keys: ["updatedAt", "createdAt"])
        )
    }

    private func normalizeSupportAssetURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("http://support.vau.edu.vn/") {
            let upgraded = "https://support.vau.edu.vn/" + trimmed.dropFirst("http://support.vau.edu.vn/".count)
            return URL(string: upgraded)
        }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return URL(string: trimmed)
        }
        return URL(string: trimmed, relativeTo: environment.supportBaseURL)?.absoluteURL
    }

    private func parseSupportComment(from m: [String: Any], fallbackIndex: Int) -> SupportTicketMessage {
        let authorObj = JSONExtract.object(m, keys: ["user", "author"])
        let authorDept = authorObj.flatMap { JSONExtract.object($0, keys: ["department"]) }
        let role = authorObj.flatMap { JSONExtract.string($0, keys: ["role"]) }
            ?? JSONExtract.string(m, keys: ["senderRole"])
        let isStaff = JSONExtract.bool(m, keys: ["isStaff", "isFromStaff"])
            ?? {
                guard let role else { return false }
                let upper = role.uppercased()
                return upper != "USER" && upper != "STUDENT"
            }()
        let rawImages = (m["images"] as? [String]) ?? []
        return SupportTicketMessage(
            id: JSONExtract.string(m, keys: ["id"]) ?? "msg-\(fallbackIndex)",
            authorName: JSONExtract.string(m, keys: ["authorName", "senderName"])
                ?? authorObj.flatMap { JSONExtract.string($0, keys: ["fullName", "name", "email"]) }
                ?? (isStaff ? "Bộ phận hỗ trợ" : "Sinh viên"),
            authorRole: role,
            departmentName: authorDept.flatMap { JSONExtract.string($0, keys: ["name"]) },
            content: PortalHTMLCleaner.stripToPlainText(
                JSONExtract.string(m, keys: ["comment", "content", "message", "body"]) ?? ""
            ),
            imageURLs: rawImages.compactMap(normalizeSupportAssetURL),
            createdAt: JSONExtract.date(m, keys: ["createdAt"]),
            isStaff: isStaff,
            isInternal: JSONExtract.bool(m, keys: ["isInternal"]) ?? false
        )
    }

    private func parseSupportTicket(from dict: [String: Any], fallbackIndex: Int) -> SupportTicketItem {
        let deptObj = JSONExtract.object(dict, keys: ["department"])
        let tagObj = JSONExtract.object(dict, keys: ["tag"])
        let userObj = JSONExtract.object(dict, keys: ["user"])
        let assignedObj = JSONExtract.object(dict, keys: ["assignedUser"])

        let rawMessages = JSONExtract.objectArray(
            dict,
            keys: ["ticketComments", "comments", "messages", "replies"]
        ) ?? []
        let messages = rawMessages.enumerated().map { idx, m in
            parseSupportComment(from: m, fallbackIndex: idx)
        }

        let rawHistory = JSONExtract.objectArray(dict, keys: ["ticketHistory", "history"]) ?? []
        let history = rawHistory.enumerated().map { idx, h in
            let actorObj = JSONExtract.object(h, keys: ["user"])
            return SupportTicketHistoryEntry(
                id: JSONExtract.string(h, keys: ["id"]) ?? "hist-\(idx)",
                actorName: actorObj.flatMap { JSONExtract.string($0, keys: ["fullName", "name"]) } ?? "Hệ thống",
                oldStatus: JSONExtract.string(h, keys: ["oldStatus"]),
                newStatus: JSONExtract.string(h, keys: ["newStatus"]),
                notes: JSONExtract.string(h, keys: ["notes"]).map(PortalHTMLCleaner.stripToPlainText),
                createdAt: JSONExtract.date(h, keys: ["createdAt"])
            )
        }

        let ticketNumber = JSONExtract.int(dict, keys: ["ticketNumber"])
        let code: String = if let ticketNumber {
            "#\(ticketNumber)"
        } else {
            JSONExtract.string(dict, keys: ["code", "number"]) ?? "#\(fallbackIndex + 1)"
        }
        let rawImages = (dict["images"] as? [String]) ?? []

        return SupportTicketItem(
            id: JSONExtract.string(dict, keys: ["id"]) ?? "ticket-\(fallbackIndex)",
            ticketNumber: ticketNumber,
            code: code,
            title: JSONExtract.string(dict, keys: ["title", "subject"]) ?? "Yêu cầu hỗ trợ",
            description: JSONExtract.string(dict, keys: ["description", "content"]).map(PortalHTMLCleaner.stripToPlainText),
            status: JSONExtract.string(dict, keys: ["status"]) ?? "PENDING",
            priority: JSONExtract.string(dict, keys: ["priority"]),
            tagID: JSONExtract.string(dict, keys: ["tagId"]) ?? tagObj.flatMap { JSONExtract.string($0, keys: ["id"]) },
            tagName: tagObj.flatMap { JSONExtract.string($0, keys: ["name"]) },
            tagColorHex: tagObj.flatMap { JSONExtract.string($0, keys: ["color"]) },
            departmentID: JSONExtract.string(dict, keys: ["departmentId"]) ?? deptObj.flatMap { JSONExtract.string($0, keys: ["id"]) },
            departmentName: JSONExtract.string(dict, keys: ["departmentName"])
                ?? deptObj.flatMap { JSONExtract.string($0, keys: ["name"]) },
            assignedUserName: assignedObj.flatMap { JSONExtract.string($0, keys: ["fullName", "name"]) },
            creatorName: userObj.flatMap { JSONExtract.string($0, keys: ["fullName", "name"]) },
            imageURLs: rawImages.compactMap(normalizeSupportAssetURL),
            createdAt: JSONExtract.date(dict, keys: ["createdAt"]),
            updatedAt: JSONExtract.date(dict, keys: ["updatedAt"]),
            messages: messages,
            history: history
        )
    }

    // MARK: - 7. Cổng Thi VAU (thi.vau.edu.vn / thi-api.vau.edu.vn)

    public func fetchExamPortalOverview(
        academicYearID: String? = nil,
        semesterID: String? = nil
    ) async throws -> ExamPortalOverview {
        var regQuery: [URLQueryItem] = []
        if let academicYearID, !academicYearID.isEmpty {
            regQuery.append(URLQueryItem(name: "academicYearId", value: academicYearID))
        }
        if let semesterID, !semesterID.isEmpty {
            regQuery.append(URLQueryItem(name: "semesterId", value: semesterID))
        }

        async let regsTask = executeExamAPIRequest(
            path: "/students/me/exam-registrations",
            queryItems: regQuery,
            method: .get
        )
        async let scheduleTask: HTTPResponse? = try? await executeExamAPIRequest(
            path: "/students/me/exam-schedule",
            queryItems: regQuery,
            method: .get
        )
        async let nonMcqTask: HTTPResponse? = try? await executeExamAPIRequest(
            path: "/students/me/exam-registrations/non-online-mcq",
            method: .get
        )
        async let coursesTask: HTTPResponse? = try? await executeExamAPIRequest(
            path: "/students/me/available-exam-periods",
            queryItems: [URLQueryItem(name: "groupBy", value: "courseSection")],
            method: .get
        )
        async let allPeriodsTask: HTTPResponse? = try? await executeExamAPIRequest(
            path: "/students/me/available-exam-periods",
            method: .get
        )
        async let examResultsTask: HTTPResponse? = try? await executeExamAPIRequest(
            path: "/students/me/exam-results",
            method: .get
        )
        async let reviewableTask: HTTPResponse? = try? await executeExamAPIRequest(
            path: "/exam-review-requests/reviewable-results",
            method: .get
        )
        async let myReviewsTask: HTTPResponse? = try? await executeExamAPIRequest(
            path: "/exam-review-requests/my",
            queryItems: [URLQueryItem(name: "page", value: "1"), URLQueryItem(name: "pageSize", value: "50")],
            method: .get
        )
        async let yearsTask: HTTPResponse? = try? await executeExamAPIRequest(
            path: "/academic-years",
            queryItems: [URLQueryItem(name: "page", value: "1"), URLQueryItem(name: "pageSize", value: "20")],
            method: .get
        )
        async let semestersTask: HTTPResponse? = try? await executeExamAPIRequest(
            path: "/semesters",
            queryItems: [URLQueryItem(name: "page", value: "1"), URLQueryItem(name: "pageSize", value: "50")],
            method: .get
        )

        let regsResp = try await regsTask
        guard regsResp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: regsResp.body)
            throw HTTPError.httpStatus(code: regsResp.statusCode, message: msg ?? "Không tải được lịch thi", body: regsResp.body)
        }
        let (scheduleResp, nonMcqResp, coursesResp, allPeriodsResp, examResultsResp, reviewableResp, myReviewsResp, yearsResp, semestersResp) = await (
            scheduleTask, nonMcqTask, coursesTask, allPeriodsTask, examResultsTask, reviewableTask, myReviewsTask, yearsTask, semestersTask
        )

        var registrations = extractExamDataArray(from: regsResp.body).enumerated().map { idx, d in
            parseExamRegistration(from: d, fallbackIndex: idx, isNonOnlineMCQ: false)
        }
        var regIndexByID: [String: Int] = [:]
        for (idx, reg) in registrations.enumerated() {
            regIndexByID[reg.id] = idx
        }

        if let scheduleResp, scheduleResp.isSuccess {
            var schedIdx = 2000
            for group in extractExamDataArray(from: scheduleResp.body) {
                let nested = JSONExtract.objectArray(group, keys: ["schedules"]) ?? []
                for item in nested {
                    let parsed = parseExamRegistration(
                        from: item,
                        fallbackIndex: schedIdx,
                        isNonOnlineMCQ: false,
                        defaultUnreviewedIfMissing: true
                    )
                    schedIdx += 1
                    if let existingIdx = regIndexByID[parsed.id] {
                        registrations[existingIdx] = Self.mergeExamRegistration(
                            base: registrations[existingIdx],
                            scheduleOverlay: parsed
                        )
                    } else {
                        regIndexByID[parsed.id] = registrations.count
                        registrations.append(parsed)
                    }
                }
            }
        }
        if let nonMcqResp, nonMcqResp.isSuccess {
            let extras = extractExamDataArray(from: nonMcqResp.body).enumerated().map { idx, d in
                parseExamRegistration(from: d, fallbackIndex: idx + 1000, isNonOnlineMCQ: true)
            }
            for extra in extras where regIndexByID[extra.id] == nil {
                regIndexByID[extra.id] = registrations.count
                registrations.append(extra)
            }
        }

        // Sort schedules: upcoming / non-completed first (soonest exam date first), then completed newest-first.
        registrations.sort { lhs, rhs in
            if lhs.isCompletedSession != rhs.isCompletedSession {
                return !lhs.isCompletedSession
            }
            let ld = lhs.examDate ?? ""
            let rd = rhs.examDate ?? ""
            if ld != rd {
                return lhs.isCompletedSession ? ld > rd : ld < rd
            }
            return (lhs.examStartTime ?? "") < (rhs.examStartTime ?? "")
        }

        let courseGroups: [ExamCoursePeriodGroup] = (coursesResp?.isSuccess == true)
            ? extractExamDataArray(from: coursesResp!.body).compactMap(parseExamCoursePeriodGroup)
            : []
        let availablePeriods: [ExamAvailablePeriodItem] = (allPeriodsResp?.isSuccess == true)
            ? extractExamDataArray(from: allPeriodsResp!.body).compactMap(parseExamAvailablePeriod)
            : []

        let reviewableList: [ExamReviewableResultItem] = (reviewableResp?.isSuccess == true)
            ? extractExamDataArray(from: reviewableResp!.body).enumerated().map { idx, d in
                parseExamReviewableResult(from: d, fallbackIndex: idx)
            }
            : []
        let rawExamResults: [ExamReviewableResultItem] = (examResultsResp?.isSuccess == true)
            ? extractExamDataArray(from: examResultsResp!.body).enumerated().map { idx, d in
                parseExamReviewableResult(from: d, fallbackIndex: idx + 500)
            }
            : []
        let mergedResults = Self.mergeExamResults(reviewable: reviewableList, published: rawExamResults)

        let reviewRequests: [ExamReviewRequestItem] = (myReviewsResp?.isSuccess == true)
            ? extractExamDataArray(from: myReviewsResp!.body).enumerated().map { idx, d in
                parseExamReviewRequest(from: d, fallbackIndex: idx)
            }
            : []
        let academicYears: [ExamAcademicYearItem] = ((yearsResp?.isSuccess == true)
            ? extractExamDataArray(from: yearsResp!.body).compactMap { d -> ExamAcademicYearItem? in
                guard let id = JSONExtract.string(d, keys: ["id"]),
                      let name = JSONExtract.string(d, keys: ["name"])
                else { return nil }
                return ExamAcademicYearItem(
                    id: id,
                    name: name,
                    yearStart: JSONExtract.int(d, keys: ["yearStart"]),
                    yearEnd: JSONExtract.int(d, keys: ["yearEnd"])
                )
            }
            : [])
            .sorted { ($0.yearStart ?? 0) > ($1.yearStart ?? 0) }

        let semesters: [ExamSemesterItem] = ((semestersResp?.isSuccess == true)
            ? extractExamDataArray(from: semestersResp!.body).compactMap { d -> ExamSemesterItem? in
                guard let id = JSONExtract.string(d, keys: ["id"]),
                      let name = JSONExtract.string(d, keys: ["name"])
                else { return nil }
                let yrObj = JSONExtract.object(d, keys: ["academicYear"])
                return ExamSemesterItem(
                    id: id,
                    name: name,
                    academicYearID: JSONExtract.string(d, keys: ["academicYearId"]) ?? yrObj.flatMap { JSONExtract.string($0, keys: ["id"]) },
                    academicYearName: yrObj.flatMap { JSONExtract.string($0, keys: ["name"]) },
                    academicYearStart: yrObj.flatMap { JSONExtract.int($0, keys: ["yearStart"]) },
                    startDate: JSONExtract.date(d, keys: ["startDate"]),
                    endDate: JSONExtract.date(d, keys: ["endDate"]),
                    externalTermID: JSONExtract.int(d, keys: ["externalTermId"])
                )
            }
            : [])
            .sorted { lhs, rhs in
                let ly = lhs.academicYearStart ?? 0
                let ry = rhs.academicYearStart ?? 0
                if ly != ry { return ly > ry }
                if let ls = lhs.startDate, let rs = rhs.startDate, ls != rs {
                    return ls > rs
                }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedDescending
            }

        return ExamPortalOverview(
            registrations: registrations,
            courseGroups: courseGroups,
            availablePeriods: availablePeriods,
            reviewableResults: mergedResults,
            reviewRequests: reviewRequests,
            academicYears: academicYears,
            semesters: semesters
        )
    }

    public func fetchExamPeriodsForCourse(courseSectionID: String) async throws -> [ExamAvailablePeriodItem] {
        let resp = try await executeExamAPIRequest(
            path: "/students/me/available-exam-periods",
            queryItems: [URLQueryItem(name: "courseSectionId", value: courseSectionID)],
            method: .get
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Không tải được đợt thi", body: resp.body)
        }
        return extractExamDataArray(from: resp.body).compactMap(parseExamAvailablePeriod)
    }

    public func fetchExamPeriodDetail(
        examPeriodID: String,
        courseSectionID: String,
        examSkillCode: String? = nil
    ) async throws -> ExamAvailablePeriodItem? {
        let allowed = CharacterSet.urlPathAllowed
        let pID = examPeriodID.addingPercentEncoding(withAllowedCharacters: allowed) ?? examPeriodID
        let cID = courseSectionID.addingPercentEncoding(withAllowedCharacters: allowed) ?? courseSectionID
        var queryItems: [URLQueryItem] = []
        if let examSkillCode, !examSkillCode.isEmpty {
            queryItems.append(URLQueryItem(name: "examSkillCode", value: examSkillCode))
        }
        let resp = try await executeExamAPIRequest(
            path: "/students/me/available-exam-periods/\(pID)/\(cID)",
            queryItems: queryItems,
            method: .get
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Không tải được thông tin đợt thi", body: resp.body)
        }
        guard let root = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any],
              let data = (root["data"] as? [String: Any]) ?? root as [String: Any]?
        else { return nil }
        return parseExamAvailablePeriod(from: data)
    }

    public func fetchExamDatesForSlotBooking(
        courseSectionID: String,
        examPeriodID: String,
        examSkillCode: String? = nil,
        fromDate: String? = nil,
        toDate: String? = nil
    ) async throws -> [ExamAvailableDateGroup] {
        var queryItems = [
            URLQueryItem(name: "courseSectionIds", value: courseSectionID),
            URLQueryItem(name: "examPeriodId", value: examPeriodID),
        ]
        if let fromDate, !fromDate.isEmpty {
            queryItems.append(URLQueryItem(name: "filters[fromDate]", value: String(fromDate.prefix(10))))
        }
        if let toDate, !toDate.isEmpty {
            queryItems.append(URLQueryItem(name: "filters[toDate]", value: String(toDate.prefix(10))))
        }
        if let examSkillCode, !examSkillCode.isEmpty {
            queryItems.append(URLQueryItem(name: "examSkillCode", value: examSkillCode))
        }
        let resp = try await executeExamAPIRequest(
            path: "/students/me/exam-dates",
            queryItems: queryItems,
            method: .get
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Không tải được danh sách ca thi", body: resp.body)
        }
        return extractExamDataArray(from: resp.body).compactMap { dayDict in
            guard let examDate = JSONExtract.string(dayDict, keys: ["examDate", "date"]) else { return nil }
            let rawSlots = JSONExtract.objectArray(dayDict, keys: ["timeSlots", "slots"]) ?? []
            let slots = rawSlots.compactMap { s -> ExamAvailableDateSlot? in
                guard let slotID = JSONExtract.string(s, keys: ["examRegistrationSlotId", "id"]) else { return nil }
                return ExamAvailableDateSlot(
                    examRegistrationSlotID: slotID,
                    startTime: JSONExtract.string(s, keys: ["startTime", "examStartTime"]) ?? "",
                    endTime: JSONExtract.string(s, keys: ["endTime", "examEndTime"]) ?? "",
                    remainingCapacity: JSONExtract.int(s, keys: ["remainingCapacity", "availableSlots"]) ?? 0,
                    totalCapacity: JSONExtract.int(s, keys: ["capacity", "totalCapacity"]),
                    roomName: RoomCodeNormalizer.displayCode(
                        for: JSONExtract.string(s, keys: ["roomName", "roomCode"])
                    ),
                    note: JSONExtract.string(s, keys: ["note"])
                )
            }
            return ExamAvailableDateGroup(examDate: examDate, timeSlots: slots)
        }
    }

    @discardableResult
    public func createExamRegistration(
        courseSectionID: String,
        examPeriodID: String,
        examSkillCode: String? = nil,
        slotID: String,
        examDate: String,
        startTime: String,
        endTime: String
    ) async throws -> ExamRegistrationReceipt {
        var payload: [String: Any] = [
            "courseSectionId": courseSectionID,
            "examPeriodId": examPeriodID,
            "examRegistrationSlotId": slotID,
            "examDate": examDate,
            "startTime": startTime,
            "endTime": endTime,
        ]
        if let examSkillCode, !examSkillCode.isEmpty {
            payload["examSkillCode"] = examSkillCode
        }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let resp = try await executeExamAPIRequest(
            path: "/students/me/exam-registrations",
            method: .post,
            body: body
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Đăng ký ca thi thất bại", body: resp.body)
        }
        let root = (try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any]) ?? [:]
        let data = JSONExtract.object(root, keys: ["data"]) ?? root
        let roomObj = JSONExtract.object(data, keys: ["room"])
        let rawStatus = JSONExtract.string(data, keys: ["status", "examRegistrationStatus"])
        let rawRoom = roomObj.flatMap { JSONExtract.string($0, keys: ["name", "code"]) }
            ?? JSONExtract.string(data, keys: ["roomName", "roomCode"])
        return ExamRegistrationReceipt(
            id: JSONExtract.string(data, keys: ["id", "examRegistrationId"]),
            rawStatus: rawStatus,
            examDate: JSONExtract.string(data, keys: ["examDate"]) ?? examDate,
            roomName: RoomCodeNormalizer.displayCode(for: rawRoom),
            computerName: JSONExtract.string(data, keys: ["computerName", "computerCode"]),
            message: JSONExtract.string(root, keys: ["message"])
        )
    }

    public func submitExamReviewRequest(
        examReviewPeriodID: String,
        examResultID: String,
        reason: String
    ) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "examReviewPeriodId": examReviewPeriodID,
            "examResultId": examResultID,
            "reason": reason.trimmingCharacters(in: .whitespacesAndNewlines),
        ])
        let resp = try await executeExamAPIRequest(
            path: "/exam-review-requests",
            method: .post,
            body: body
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Đăng ký phúc khảo thất bại", body: resp.body)
        }
    }

    public func cancelExamReviewRequest(id: String) async throws {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed) ?? id
        let resp = try await executeExamAPIRequest(
            path: "/exam-review-requests/\(encoded)",
            method: .delete
        )
        guard resp.isSuccess else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg ?? "Không thể hủy đơn phúc khảo", body: resp.body)
        }
    }

    private func executeExamAPIRequest(
        path: String,
        queryItems: [URLQueryItem] = [],
        method: HTTPMethod,
        body: Data? = nil
    ) async throws -> HTTPResponse {
        guard let provider = cookieProvider else {
            throw HTTPError.httpStatus(code: 401, message: "Chưa kết nối phiên Cổng thi", body: Data())
        }
        func formatBearer(_ raw: String) -> String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.lowercased().hasPrefix("bearer ") ? trimmed : "Bearer \(trimmed)"
        }
        func send(tokenHeader: String) async throws -> HTTPResponse {
            var headers: [String: String] = [
                "Accept": "application/json",
                "Authorization": formatBearer(tokenHeader),
            ]
            if body != nil {
                headers["Content-Type"] = "application/json"
            }
            let req = try HTTPRequest.make(
                baseURL: environment.examPortalAPIBaseURL,
                path: path,
                method: method,
                queryItems: queryItems,
                headers: headers,
                body: body,
                timeoutInterval: 25,
                followRedirects: false
            )
            return try await client.executeRaw(req)
        }

        guard let initial = try await provider(.examPortal, false), !initial.isEmpty else {
            throw HTTPError.httpStatus(code: 401, message: "Không có phiên đăng nhập Cổng thi", body: Data())
        }
        let first = try await send(tokenHeader: initial)
        if first.statusCode != 401 {
            return first
        }
        guard let refreshed = try await provider(.examPortal, true), !refreshed.isEmpty else {
            return first
        }
        return try await send(tokenHeader: refreshed)
    }

    private func extractExamDataArray(from body: Data) -> [[String: Any]] {
        guard let root = try? JSONSerialization.jsonObject(with: body) else { return [] }
        if let arr = root as? [[String: Any]] { return arr }
        if let dict = root as? [String: Any] {
            if let direct = dict["data"] as? [[String: Any]] { return direct }
            if let nested = dict["data"] as? [String: Any] {
                return JSONExtract.objectArray(nested, keys: ["items", "records", "data", "results"]) ?? []
            }
            return JSONExtract.objectArray(dict, keys: ["items", "records", "results"]) ?? []
        }
        return []
    }

    private func parseExamRegistration(
        from d: [String: Any],
        fallbackIndex: Int,
        isNonOnlineMCQ: Bool,
        defaultUnreviewedIfMissing: Bool = false
    ) -> ExamRegistrationItem {
        let canExamInt = JSONExtract.int(d, keys: ["canExam"])
        let canExamBool = JSONExtract.bool(d, keys: ["canExam"]) ?? (canExamInt.map { $0 != 0 } ?? true)
        let eligibilityReviewed: Bool? = {
            if let b = JSONExtract.bool(d, keys: ["hasExamEligibilityReviewed"]) {
                return b
            }
            if let i = JSONExtract.int(d, keys: ["hasExamEligibilityReviewed"]) {
                return i != 0
            }
            if d["hasExamEligibilityReviewed"] != nil || defaultUnreviewedIfMissing {
                return false
            }
            return nil
        }()
        return ExamRegistrationItem(
            id: JSONExtract.string(d, keys: ["examRegistrationId", "id"]) ?? "exam-reg-\(fallbackIndex)",
            examPeriodID: JSONExtract.string(d, keys: ["examPeriodId"]),
            examPeriodName: JSONExtract.string(d, keys: ["examPeriodName"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Đợt thi",
            courseSectionID: JSONExtract.string(d, keys: ["courseSectionId"]),
            courseSectionCode: JSONExtract.string(d, keys: ["courseSectionCode", "subjectCode"]) ?? "",
            courseSectionName: JSONExtract.string(d, keys: ["courseSectionName", "subjectName"]) ?? "Môn thi",
            academicYearID: JSONExtract.string(d, keys: ["academicYearId"]),
            academicYearName: JSONExtract.string(d, keys: ["academicYearName"]),
            semesterID: JSONExtract.string(d, keys: ["semesterId"]),
            semesterName: JSONExtract.string(d, keys: ["semesterName"]),
            examDate: JSONExtract.string(d, keys: ["examDate"]),
            examStartTime: JSONExtract.string(d, keys: ["examStartTime", "examSessionStartTime"]),
            examEndTime: JSONExtract.string(d, keys: ["examEndTime", "examSessionEndTime"]),
            examDurationMinutes: JSONExtract.int(d, keys: ["examDurationMinutes", "durationMinutes"]),
            examFormat: JSONExtract.string(d, keys: ["examFormat"]),
            examFormatTitle: JSONExtract.string(d, keys: ["examFormatTitle"]),
            examSessionName: JSONExtract.string(d, keys: ["examSessionName"]),
            examSessionStatus: JSONExtract.string(d, keys: ["examSessionStatus", "status"]),
            examSessionType: JSONExtract.string(d, keys: ["examSessionType", "sessionType"]),
            sittingNumber: JSONExtract.int(d, keys: ["sittingNumber"]),
            subjectCredit: JSONExtract.int(d, keys: ["subjectCredit"]),
            examRegistrationStatus: JSONExtract.string(d, keys: ["examRegistrationStatus"]),
            roomName: RoomCodeNormalizer.displayCode(
                for: JSONExtract.string(d, keys: ["roomName", "roomCode"])
            ),
            computerName: JSONExtract.string(d, keys: ["computerName", "computerCode"]),
            documentNote: JSONExtract.string(d, keys: ["documentNote"]),
            note: JSONExtract.string(d, keys: ["note"]),
            canExam: canExamBool,
            canExamReason: JSONExtract.string(d, keys: ["canExamReason"]),
            hasExamEligibilityReviewed: eligibilityReviewed,
            isNonOnlineMCQ: isNonOnlineMCQ
        )
    }

    private static func mergeExamRegistration(
        base: ExamRegistrationItem,
        scheduleOverlay: ExamRegistrationItem
    ) -> ExamRegistrationItem {
        let mergedReviewed: Bool? = {
            if base.hasExamEligibilityReviewed == true || scheduleOverlay.hasExamEligibilityReviewed == true {
                return true
            }
            return scheduleOverlay.hasExamEligibilityReviewed ?? base.hasExamEligibilityReviewed
        }()
        let mergedCanExam = base.canExam && scheduleOverlay.canExam
        let mergedReason = scheduleOverlay.canExamReason?.isEmpty == false
            ? scheduleOverlay.canExamReason
            : base.canExamReason
        return ExamRegistrationItem(
            id: base.id,
            examPeriodID: scheduleOverlay.examPeriodID ?? base.examPeriodID,
            examPeriodName: scheduleOverlay.examPeriodName.isEmpty ? base.examPeriodName : scheduleOverlay.examPeriodName,
            courseSectionID: scheduleOverlay.courseSectionID ?? base.courseSectionID,
            courseSectionCode: scheduleOverlay.courseSectionCode.isEmpty ? base.courseSectionCode : scheduleOverlay.courseSectionCode,
            courseSectionName: scheduleOverlay.courseSectionName.isEmpty ? base.courseSectionName : scheduleOverlay.courseSectionName,
            academicYearID: scheduleOverlay.academicYearID ?? base.academicYearID,
            academicYearName: scheduleOverlay.academicYearName ?? base.academicYearName,
            semesterID: scheduleOverlay.semesterID ?? base.semesterID,
            semesterName: scheduleOverlay.semesterName ?? base.semesterName,
            examDate: scheduleOverlay.examDate ?? base.examDate,
            examStartTime: scheduleOverlay.examStartTime ?? base.examStartTime,
            examEndTime: scheduleOverlay.examEndTime ?? base.examEndTime,
            examDurationMinutes: scheduleOverlay.examDurationMinutes ?? base.examDurationMinutes,
            examFormat: scheduleOverlay.examFormat ?? base.examFormat,
            examFormatTitle: scheduleOverlay.examFormatTitle ?? base.examFormatTitle,
            examSessionName: scheduleOverlay.examSessionName ?? base.examSessionName,
            examSessionStatus: scheduleOverlay.examSessionStatus ?? base.examSessionStatus,
            examSessionType: scheduleOverlay.examSessionType ?? base.examSessionType,
            sittingNumber: scheduleOverlay.sittingNumber ?? base.sittingNumber,
            subjectCredit: scheduleOverlay.subjectCredit ?? base.subjectCredit,
            examRegistrationStatus: scheduleOverlay.examRegistrationStatus ?? base.examRegistrationStatus,
            roomName: scheduleOverlay.roomName ?? base.roomName,
            computerName: scheduleOverlay.computerName ?? base.computerName,
            documentNote: scheduleOverlay.documentNote ?? base.documentNote,
            note: scheduleOverlay.note ?? base.note,
            canExam: mergedCanExam,
            canExamReason: mergedReason,
            hasExamEligibilityReviewed: mergedReviewed,
            isNonOnlineMCQ: base.isNonOnlineMCQ && scheduleOverlay.isNonOnlineMCQ
        )
    }

    private func parseExamCoursePeriodGroup(from d: [String: Any]) -> ExamCoursePeriodGroup? {
        guard let courseID = JSONExtract.string(d, keys: ["courseSectionId", "id"]) else { return nil }
        let hasOpen = JSONExtract.bool(d, keys: ["hasOpenRegistration"])
            ?? ((JSONExtract.int(d, keys: ["hasOpenRegistration"]) ?? 0) != 0)
        return ExamCoursePeriodGroup(
            courseSectionID: courseID,
            courseSectionCode: JSONExtract.string(d, keys: ["courseSectionCode"]) ?? "",
            courseSectionName: JSONExtract.string(d, keys: ["courseSectionName", "subjectName"]) ?? "Học phần",
            subjectName: JSONExtract.string(d, keys: ["subjectName", "courseSectionName"]) ?? "Học phần",
            academicYearID: JSONExtract.string(d, keys: ["academicYearId"]),
            academicYearName: JSONExtract.string(d, keys: ["academicYearName"]),
            semesterID: JSONExtract.string(d, keys: ["semesterId"]),
            semesterName: JSONExtract.string(d, keys: ["semesterName"]),
            periodCount: JSONExtract.int(d, keys: ["periodCount"]) ?? 0,
            hasOpenRegistration: hasOpen,
            earliestExamStartDate: JSONExtract.date(d, keys: ["earliestExamStartDate"])
        )
    }

    private func parseExamAvailablePeriod(from d: [String: Any]) -> ExamAvailablePeriodItem? {
        let periodObj = JSONExtract.object(d, keys: ["examPeriod"]) ?? d
        let regInfo = JSONExtract.object(d, keys: ["registrationInfo"]) ?? [:]
        let myReg = JSONExtract.object(d, keys: ["myRegistration"])
        guard let courseID = JSONExtract.string(d, keys: ["courseSectionId"]),
              let periodID = JSONExtract.string(periodObj, keys: ["id", "examPeriodId"])
        else { return nil }

        let canExam = JSONExtract.bool(d, keys: ["canExam"])
            ?? ((JSONExtract.int(d, keys: ["canExam"]) ?? 1) != 0)
        let isRegistered = JSONExtract.bool(regInfo, keys: ["isRegistered"])
            ?? ((JSONExtract.int(regInfo, keys: ["isRegistered"]) ?? 0) != 0)
            || myReg != nil
        let canRegister = JSONExtract.bool(regInfo, keys: ["canRegister"])
            ?? ((JSONExtract.int(regInfo, keys: ["canRegister"]) ?? 0) != 0)
        let isLocked = JSONExtract.bool(regInfo, keys: ["isLocked"])
            ?? ((JSONExtract.int(regInfo, keys: ["isLocked"]) ?? 0) != 0)

        return ExamAvailablePeriodItem(
            courseSectionID: courseID,
            courseSectionCode: JSONExtract.string(d, keys: ["courseSectionCode"]) ?? "",
            courseSectionName: JSONExtract.string(d, keys: ["courseSectionName", "subjectName"]) ?? "Học phần",
            examPeriodID: periodID,
            examPeriodName: JSONExtract.string(periodObj, keys: ["name", "examPeriodName"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Đợt thi",
            academicYearID: JSONExtract.string(periodObj, keys: ["academicYearId"]) ?? JSONExtract.string(d, keys: ["academicYearId"]),
            academicYearName: JSONExtract.string(periodObj, keys: ["academicYearName"]) ?? JSONExtract.string(d, keys: ["academicYearName"]),
            semesterID: JSONExtract.string(periodObj, keys: ["semesterId"]) ?? JSONExtract.string(d, keys: ["semesterId"]),
            semesterName: JSONExtract.string(periodObj, keys: ["semesterName"]) ?? JSONExtract.string(d, keys: ["semesterName"]),
            sessionType: JSONExtract.string(periodObj, keys: ["sessionType", "examSessionType"]),
            sittingNumber: JSONExtract.int(periodObj, keys: ["sittingNumber"]),
            examSkillCode: JSONExtract.string(d, keys: ["examSkillCode"]),
            canExam: canExam,
            canExamReason: JSONExtract.string(d, keys: ["canExamReason"]),
            isRegistered: isRegistered,
            canRegister: canRegister,
            canRegisterReason: JSONExtract.string(regInfo, keys: ["canRegisterReason"]),
            isLocked: isLocked,
            startDate: JSONExtract.string(regInfo, keys: ["startDate"]),
            endDate: JSONExtract.string(regInfo, keys: ["endDate"]),
            registrationStartDate: JSONExtract.date(regInfo, keys: ["registrationStartDate"]),
            registrationEndDate: JSONExtract.date(regInfo, keys: ["registrationEndDate"]),
            bookedRegistrationID: myReg.flatMap { JSONExtract.string($0, keys: ["id", "examRegistrationId"]) },
            bookedRoomName: myReg.flatMap {
                RoomCodeNormalizer.displayCode(for: JSONExtract.string($0, keys: ["roomName", "roomCode"]))
            },
            bookedComputerName: myReg.flatMap { JSONExtract.string($0, keys: ["computerName", "computerCode"]) },
            bookedDate: myReg.flatMap { JSONExtract.string($0, keys: ["examDate"]) },
            bookedStartTime: myReg.flatMap { JSONExtract.string($0, keys: ["examSessionStartTime", "examStartTime"]) },
            bookedEndTime: myReg.flatMap { JSONExtract.string($0, keys: ["examSessionEndTime", "examEndTime"]) },
            bookedStatus: myReg.flatMap { JSONExtract.string($0, keys: ["status"]) },
            bookedNote: myReg.flatMap { JSONExtract.string($0, keys: ["note"]) }
        )
    }

    private func parseExamReviewableResult(from d: [String: Any], fallbackIndex: Int) -> ExamReviewableResultItem {
        let alreadyReq = JSONExtract.bool(d, keys: ["alreadyRequested"])
            ?? ((JSONExtract.int(d, keys: ["alreadyRequested"]) ?? 0) != 0)
        return ExamReviewableResultItem(
            examResultID: JSONExtract.string(d, keys: ["examResultId", "id"]) ?? "res-\(fallbackIndex)",
            examRegistrationID: JSONExtract.string(d, keys: ["examRegistrationId"]),
            courseSectionCode: JSONExtract.string(d, keys: ["courseSectionCode"]) ?? "",
            courseSectionName: JSONExtract.string(d, keys: ["courseSectionName", "subjectName"])
                ?? JSONExtract.string(d, keys: ["courseSectionCode"])
                ?? "Học phần",
            examPeriodName: JSONExtract.string(d, keys: ["examPeriodName"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Đợt thi",
            academicYearID: JSONExtract.string(d, keys: ["academicYearId"]),
            academicYearName: JSONExtract.string(d, keys: ["academicYearName"]),
            semesterID: JSONExtract.string(d, keys: ["semesterId"]),
            semesterName: JSONExtract.string(d, keys: ["semesterName"]),
            sessionType: JSONExtract.string(d, keys: ["sessionType", "examSessionType"]),
            examDate: JSONExtract.string(d, keys: ["examDate", "registeredExamDate"]),
            startTime: JSONExtract.string(d, keys: ["startTime", "examStartTime"]),
            endTime: JSONExtract.string(d, keys: ["endTime", "examEndTime"]),
            examSessionName: JSONExtract.string(d, keys: ["examSessionName"]),
            examFormat: JSONExtract.string(d, keys: ["examFormat"]),
            originalScore: JSONExtract.double(d, keys: ["originalScore", "score"]),
            finalScore: JSONExtract.double(d, keys: ["finalScore", "score"]),
            letterGrade: JSONExtract.string(d, keys: ["letterGrade"]),
            correctAnswers: JSONExtract.int(d, keys: ["correctAnswers"]),
            totalQuestions: JSONExtract.int(d, keys: ["totalQuestions"]),
            status: JSONExtract.string(d, keys: ["examResultStatus", "status"]),
            alreadyRequested: alreadyReq,
            examReviewPeriodID: JSONExtract.string(d, keys: ["examReviewPeriodId"]),
            examReviewPeriodName: JSONExtract.string(d, keys: ["examReviewPeriodName"]),
            fee: JSONExtract.double(d, keys: ["fee"])
        )
    }

    private static func mergeExamResults(
        reviewable: [ExamReviewableResultItem],
        published: [ExamReviewableResultItem]
    ) -> [ExamReviewableResultItem] {
        var byID: [String: ExamReviewableResultItem] = [:]
        var orderedIDs: [String] = []
        for item in reviewable {
            byID[item.examResultID] = item
            orderedIDs.append(item.examResultID)
        }
        for pub in published {
            if let existing = byID[pub.examResultID] {
                byID[pub.examResultID] = ExamReviewableResultItem(
                    examResultID: existing.examResultID,
                    examRegistrationID: existing.examRegistrationID ?? pub.examRegistrationID,
                    courseSectionCode: existing.courseSectionCode.isEmpty ? pub.courseSectionCode : existing.courseSectionCode,
                    courseSectionName: existing.courseSectionName.isEmpty ? pub.courseSectionName : existing.courseSectionName,
                    examPeriodName: existing.examPeriodName.isEmpty ? pub.examPeriodName : existing.examPeriodName,
                    academicYearID: existing.academicYearID ?? pub.academicYearID,
                    academicYearName: existing.academicYearName ?? pub.academicYearName,
                    semesterID: existing.semesterID ?? pub.semesterID,
                    semesterName: existing.semesterName ?? pub.semesterName,
                    sessionType: existing.sessionType ?? pub.sessionType,
                    examDate: existing.examDate ?? pub.examDate,
                    startTime: existing.startTime ?? pub.startTime,
                    endTime: existing.endTime ?? pub.endTime,
                    examSessionName: existing.examSessionName ?? pub.examSessionName,
                    examFormat: existing.examFormat ?? pub.examFormat,
                    originalScore: existing.originalScore ?? pub.originalScore,
                    finalScore: existing.finalScore ?? pub.finalScore,
                    letterGrade: existing.letterGrade ?? pub.letterGrade,
                    correctAnswers: existing.correctAnswers ?? pub.correctAnswers,
                    totalQuestions: existing.totalQuestions ?? pub.totalQuestions,
                    status: existing.status ?? pub.status,
                    alreadyRequested: existing.alreadyRequested || pub.alreadyRequested,
                    examReviewPeriodID: existing.examReviewPeriodID ?? pub.examReviewPeriodID,
                    examReviewPeriodName: existing.examReviewPeriodName ?? pub.examReviewPeriodName,
                    fee: existing.fee ?? pub.fee
                )
            } else {
                byID[pub.examResultID] = pub
                orderedIDs.append(pub.examResultID)
            }
        }
        return orderedIDs.compactMap { byID[$0] }.sorted { lhs, rhs in
            (lhs.examDate ?? "") > (rhs.examDate ?? "")
        }
    }

    private func parseExamReviewRequest(from d: [String: Any], fallbackIndex: Int) -> ExamReviewRequestItem {
        let feePaid = JSONExtract.bool(d, keys: ["feePaid"])
            ?? ((JSONExtract.int(d, keys: ["feePaid"]) ?? 0) != 0)
        return ExamReviewRequestItem(
            id: JSONExtract.string(d, keys: ["id"]) ?? "rev-\(fallbackIndex)",
            courseSectionCode: JSONExtract.string(d, keys: ["courseSectionCode"]) ?? "",
            courseSectionName: JSONExtract.string(d, keys: ["courseSectionName", "subjectName"]) ?? "Môn phúc khảo",
            examPeriodName: JSONExtract.string(d, keys: ["examPeriodName", "examReviewPeriodName"]),
            originalScore: JSONExtract.double(d, keys: ["originalScore"]),
            reviewedScore: JSONExtract.double(d, keys: ["reviewedScore", "finalScore"]),
            reason: JSONExtract.string(d, keys: ["reason"]),
            status: JSONExtract.string(d, keys: ["status"]) ?? "PENDING",
            createdAt: JSONExtract.date(d, keys: ["createdAt", "registeredAt"]),
            fee: JSONExtract.double(d, keys: ["fee"]),
            feePaid: feePaid
        )
    }

    // MARK: - Shared Helpers

    private func fetchDepartmentsList(baseURL: URL, queryItems: [URLQueryItem]) async -> [PortalDepartment] {
        guard let req = try? HTTPRequest.make(
            baseURL: baseURL,
            path: "/api/departments",
            queryItems: queryItems,
            headers: ["Accept": "application/json"]
        ),
            let resp = try? await client.execute(req),
            let arr = try? JSONSerialization.jsonObject(with: resp.body) as? [[String: Any]]
        else {
            return []
        }

        return arr.compactMap { item in
            guard let id = JSONExtract.string(item, keys: ["id"]),
                  let name = JSONExtract.string(item, keys: ["name"])
            else { return nil }
            return PortalDepartment(
                id: id,
                name: name,
                description: JSONExtract.string(item, keys: ["description"]),
                showOnFeedback: JSONExtract.bool(item, keys: ["showOnFeedback"]) ?? true
            )
        }
    }

    private func executePortalRequest(
        scope: NativePortalScope,
        baseURL: URL,
        path: String,
        queryItems: [URLQueryItem] = [],
        method: HTTPMethod,
        body: Data? = nil,
        contentType: String = "application/json"
    ) async throws -> HTTPResponse {
        guard let provider = cookieProvider else {
            throw HTTPError.httpStatus(code: 401, message: "Chưa kết nối phiên đăng nhập", body: Data())
        }
        let origin = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        func send(cookie: String) async throws -> HTTPResponse {
            var headers: [String: String] = [
                "Accept": "application/json",
                "Cookie": cookie,
                "Origin": origin,
                "Referer": "\(origin)/",
            ]
            if body != nil {
                headers["Content-Type"] = contentType
            }
            if method != .get, scope == .studentServices, let xsrf = extractCookieValue(named: "XSRF-TOKEN", from: cookie) {
                headers["X-XSRF-TOKEN"] = xsrf
            }
            let req = try HTTPRequest.make(
                baseURL: baseURL,
                path: path,
                method: method,
                queryItems: queryItems,
                headers: headers,
                body: body,
                timeoutInterval: 25,
                followRedirects: false
            )
            return try await client.executeRaw(req)
        }

        guard let initial = try await provider(scope, false), !initial.isEmpty else {
            throw HTTPError.httpStatus(code: 401, message: "Không có phiên đăng nhập", body: Data())
        }
        let first = try await send(cookie: initial)
        if first.statusCode != 401 && first.statusCode != 403 {
            return first
        }

        guard let refreshed = try await provider(scope, true), !refreshed.isEmpty else {
            return first
        }
        return try await send(cookie: refreshed)
    }

    private func executeOptionalPortalRequest(
        scope: NativePortalScope,
        baseURL: URL,
        path: String,
        method: HTTPMethod,
        body: Data? = nil,
        contentType: String = "application/json"
    ) async throws -> HTTPResponse {
        let origin = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var headers: [String: String] = [
            "Accept": "application/json",
            "Origin": origin,
            "Referer": "\(origin)/",
        ]
        if body != nil {
            headers["Content-Type"] = contentType
        }
        if let provider = cookieProvider, let cookie = try? await provider(scope, false), !cookie.isEmpty {
            headers["Cookie"] = cookie
        }
        let req = try HTTPRequest.make(
            baseURL: baseURL,
            path: path,
            method: method,
            headers: headers,
            body: body,
            timeoutInterval: 25,
            followRedirects: false
        )
        let first = try await client.executeRaw(req)
        if first.statusCode == 401,
           let provider = cookieProvider,
           let refreshed = try? await provider(scope, true),
           !refreshed.isEmpty
        {
            var retryHeaders = headers
            retryHeaders["Cookie"] = refreshed
            let retryReq = try HTTPRequest.make(
                baseURL: baseURL,
                path: path,
                method: method,
                headers: retryHeaders,
                body: body,
                timeoutInterval: 25,
                followRedirects: false
            )
            return try await client.executeRaw(retryReq)
        }
        return first
    }

    private func extractCookieValue(named name: String, from cookieHeader: String) -> String? {
        let prefix = "\(name)="
        for part in cookieHeader.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(prefix) {
                let raw = String(trimmed.dropFirst(prefix.count))
                let decoded = raw.removingPercentEncoding ?? raw
                return decoded.isEmpty ? nil : decoded
            }
        }
        return nil
    }
}

public enum PortalHTMLCleaner: Sendable {
    public static func stripToPlainText(_ html: String) -> String {
        guard html.contains("<") || html.contains("&") else {
            return html.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let stripped = html
            .replacingOccurrences(of: #"(?is)<(script|style)[^>]*>[\s\S]*?</\1>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"</(?:div|p|li|tr)>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let decoded = HTMLEntityDecoder.decode(stripped)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return decoded.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
