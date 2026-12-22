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

    public func fetchTrainingDaysOverview() async throws -> TrainingDaysOverview {
        async let termsTask = fetchNRLTermsSafely()
        async let eventsTask = fetchNRLEventsSafely()
        async let authTask = fetchNRLAuthenticatedBundleSafely()

        let (terms, events, authBundle) = await (termsTask, eventsTask, authTask)
        let registeredIDs = Set(authBundle.registrations.map(\.id))
        let mergedEvents = events.map { event in
            TrainingEventItem(
                id: event.id,
                title: event.title,
                description: event.description,
                location: event.location,
                startAt: event.startAt,
                endAt: event.endAt,
                status: event.status,
                trainingDays: event.trainingDays,
                capacity: event.capacity,
                registeredCount: event.registeredCount,
                isRegistered: event.isRegistered || registeredIDs.contains(event.id)
            )
        }

        return TrainingDaysOverview(
            totalDays: authBundle.totalDays,
            requiredDays: authBundle.requiredDays,
            records: authBundle.records,
            registrations: authBundle.registrations,
            events: mergedEvents,
            terms: terms,
            isAuthenticated: authBundle.isAuthenticated
        )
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

    private func fetchNRLEventsSafely() async -> [TrainingEventItem] {
        guard let req = try? HTTPRequest.make(
            baseURL: environment.trainingDaysBaseURL,
            path: "/api/events",
            queryItems: [URLQueryItem(name: "limit", value: "40")],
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
        let requiredDays: Double
        let records: [TrainingDayRecord]
        let registrations: [TrainingEventItem]
        let isAuthenticated: Bool
    }

    private func fetchNRLAuthenticatedBundleSafely() async -> NRLAuthBundle {
        guard cookieProvider != nil else {
            return NRLAuthBundle(totalDays: 0, requiredDays: 15, records: [], registrations: [], isAuthenticated: false)
        }

        async let daysRespTask: HTTPResponse? = try? await executePortalRequest(
            scope: .trainingDays,
            baseURL: environment.trainingDaysBaseURL,
            path: "/api/my/training-days",
            method: .get
        )
        async let regsRespTask: HTTPResponse? = try? await executePortalRequest(
            scope: .trainingDays,
            baseURL: environment.trainingDaysBaseURL,
            path: "/api/my/registrations",
            method: .get
        )

        let (daysResp, regsResp) = await (daysRespTask, regsRespTask)
        var totalDays: Double = 0
        var requiredDays: Double = 15
        var records: [TrainingDayRecord] = []
        var isAuthenticated = false

        if let daysResp, daysResp.isSuccess,
           let obj = try? JSONSerialization.jsonObject(with: daysResp.body)
        {
            isAuthenticated = true
            if let dict = obj as? [String: Any] {
                let summary = JSONExtract.object(dict, keys: ["summary", "overview", "stats"]) ?? dict
                totalDays = JSONExtract.double(summary, keys: ["totalDays", "totalTrainingDays", "earnedDays", "days", "total"]) ?? 0
                requiredDays = JSONExtract.double(summary, keys: ["requiredDays", "targetDays", "goalDays", "maxDays"]) ?? 15

                let rawItems = JSONExtract.objectArray(
                    dict,
                    keys: ["records", "items", "trainingDays", "history", "activities", "logs", "entries", "data"]
                ) ?? []
                records = rawItems.enumerated().map { idx, item in
                    parseTrainingDayRecord(from: item, fallbackIndex: idx)
                }

                // Also inspect nested per-term breakdown if flat records were empty.
                if records.isEmpty, let byTerm = JSONExtract.objectArray(dict, keys: ["terms", "byTerm", "semesters"]) {
                    var idx = 0
                    for termDict in byTerm {
                        let termLabel = JSONExtract.string(termDict, keys: ["label", "name", "yearRange"])
                        let termID = JSONExtract.string(termDict, keys: ["id", "termId", "academicTermId"])
                        let nested = JSONExtract.objectArray(termDict, keys: ["records", "items", "activities", "events", "trainingDays"]) ?? []
                        for item in nested {
                            var rec = parseTrainingDayRecord(from: item, fallbackIndex: idx)
                            if rec.termLabel == nil && termLabel != nil {
                                rec = TrainingDayRecord(
                                    id: rec.id,
                                    title: rec.title,
                                    days: rec.days,
                                    termLabel: termLabel,
                                    termID: rec.termID ?? termID,
                                    category: rec.category,
                                    location: rec.location,
                                    dateText: rec.dateText,
                                    status: rec.status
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
            let rawRegs: [[String: Any]] = if let dict = obj as? [String: Any] {
                JSONExtract.objectArray(dict, keys: ["registrations", "items", "events", "data"]) ?? []
            } else if let arr = obj as? [[String: Any]] {
                arr
            } else {
                []
            }

            registrations = rawRegs.enumerated().map { idx, reg in
                let eventDict = JSONExtract.object(reg, keys: ["event"]) ?? reg
                let status = JSONExtract.string(reg, keys: ["status", "attendanceStatus", "checkInStatus"])
                    ?? JSONExtract.string(eventDict, keys: ["status"])
                    ?? "REGISTERED"
                var item = parseNRLEvent(from: eventDict, fallbackID: "nrl-reg-\(idx)")
                item = TrainingEventItem(
                    id: item.id,
                    title: item.title,
                    description: item.description,
                    location: item.location,
                    startAt: item.startAt,
                    endAt: item.endAt,
                    status: status,
                    trainingDays: item.trainingDays ?? JSONExtract.double(reg, keys: ["trainingDays", "days", "awardedDays"]),
                    capacity: item.capacity,
                    registeredCount: item.registeredCount,
                    isRegistered: true
                )
                return item
            }
        }

        return NRLAuthBundle(
            totalDays: totalDays,
            requiredDays: requiredDays,
            records: records,
            registrations: registrations,
            isAuthenticated: isAuthenticated
        )
    }

    private func parseTrainingDayRecord(from dict: [String: Any], fallbackIndex: Int) -> TrainingDayRecord {
        let eventDict = JSONExtract.object(dict, keys: ["event", "activity"])
        let termDict = JSONExtract.object(dict, keys: ["academicTerm", "term"])
        let title = JSONExtract.string(dict, keys: ["title", "eventTitle", "activityName", "name", "reason"])
            ?? eventDict.flatMap { JSONExtract.string($0, keys: ["title", "name"]) }
            ?? "Hoạt động rèn luyện #\(fallbackIndex + 1)"
        let days = JSONExtract.double(dict, keys: ["days", "trainingDays", "awardedDays", "amount", "points", "value"])
            ?? eventDict.flatMap { JSONExtract.double($0, keys: ["trainingDays", "days", "points"]) }
            ?? 0
        let termLabel: String? = JSONExtract.string(dict, keys: ["termName", "semesterName"])
            ?? termDict.flatMap { t in
                let year = JSONExtract.string(t, keys: ["yearRange", "year"]) ?? ""
                let sem = JSONExtract.string(t, keys: ["semester", "name"]) ?? ""
                return year.isEmpty ? sem : "\(sem) (\(year))"
            }
        let dateStr = JSONExtract.string(dict, keys: ["awardedAt", "checkedInAt", "createdAt", "date", "startAt"])
            ?? eventDict.flatMap { JSONExtract.string($0, keys: ["startAt", "date"]) }
        return TrainingDayRecord(
            id: JSONExtract.string(dict, keys: ["id"]) ?? "rec-\(fallbackIndex)",
            title: title,
            days: days,
            termLabel: termLabel,
            termID: JSONExtract.string(dict, keys: ["academicTermId", "termId"]) ?? termDict.flatMap { JSONExtract.string($0, keys: ["id"]) },
            category: JSONExtract.string(dict, keys: ["category", "type", "source"]),
            location: JSONExtract.string(dict, keys: ["location"]) ?? eventDict.flatMap { JSONExtract.string($0, keys: ["location"]) },
            dateText: dateStr,
            status: JSONExtract.string(dict, keys: ["status"])
        )
    }

    private func parseNRLEvent(from dict: [String: Any], fallbackID: String) -> TrainingEventItem {
        let countObj = JSONExtract.object(dict, keys: ["_count", "counts"])
        return TrainingEventItem(
            id: JSONExtract.string(dict, keys: ["id"]) ?? fallbackID,
            title: JSONExtract.string(dict, keys: ["title", "name"]) ?? "Sự kiện rèn luyện",
            description: JSONExtract.string(dict, keys: ["description", "summary"]).map(PortalHTMLCleaner.stripToPlainText),
            location: JSONExtract.string(dict, keys: ["location", "venue"]),
            startAt: JSONExtract.date(dict, keys: ["startAt", "startDate", "date"]),
            endAt: JSONExtract.date(dict, keys: ["endAt", "endDate"]),
            status: JSONExtract.string(dict, keys: ["status"]) ?? "OPEN",
            trainingDays: JSONExtract.double(dict, keys: ["trainingDays", "days", "awardedDays", "pointValue"]),
            capacity: JSONExtract.int(dict, keys: ["capacity", "maxParticipants", "slots"]),
            registeredCount: JSONExtract.int(dict, keys: ["registeredCount", "registrationsCount"])
                ?? countObj.flatMap { JSONExtract.int($0, keys: ["registrations"]) },
            isRegistered: JSONExtract.bool(dict, keys: ["isRegistered"]) ?? false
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
    ) async -> [StudentServiceFormField] {
        let allowed = CharacterSet.urlPathAllowed
        let encoded = codeOrSlug.addingPercentEncoding(withAllowedCharacters: allowed) ?? codeOrSlug
        guard let req = try? HTTPRequest.make(
            baseURL: studentServicesBaseURL,
            path: "/api/public/service-catalog/services/\(encoded)/form-schema",
            queryItems: [URLQueryItem(name: "locale", value: language.rawValue)],
            headers: ["Accept": "application/json", "x-locale": language.rawValue]
        ),
            let resp = try? await client.execute(req),
            let (payload, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: resp.body)
        else {
            return []
        }

        let rawFields: [[String: Any]] = if let dict = payload as? [String: Any] {
            JSONExtract.objectArray(dict, keys: ["fields", "schema", "items", "sections"]) ?? []
        } else if let arr = payload as? [[String: Any]] {
            arr
        } else {
            []
        }

        return rawFields.enumerated().compactMap { idx, f in
            let name = JSONExtract.string(f, keys: ["name", "key", "fieldName", "id"]) ?? "field-\(idx)"
            let label = extractLocalizedText(f["label"])
                ?? extractLocalizedText(f["title"])
                ?? JSONExtract.string(f, keys: ["label", "title"])
                ?? name
            let options = (f["options"] as? [[String: Any]])?.compactMap {
                extractLocalizedText($0["label"]) ?? JSONExtract.string($0, keys: ["label", "value"])
            } ?? (f["options"] as? [String]) ?? []
            return StudentServiceFormField(
                id: name,
                name: name,
                label: label,
                type: JSONExtract.string(f, keys: ["type", "inputType"]) ?? "text",
                required: JSONExtract.bool(f, keys: ["required", "isRequired"]) ?? false,
                placeholder: extractLocalizedText(f["placeholder"]) ?? JSONExtract.string(f, keys: ["placeholder"]),
                options: options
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
            let serviceObj = JSONExtract.object(item, keys: ["service", "serviceCatalog"])
            let serviceName = extractLocalizedText(item["serviceName"])
                ?? serviceObj.flatMap { extractLocalizedText($0["name"]) }
                ?? JSONExtract.string(item, keys: ["serviceName", "applicationType", "title"])
                ?? "Hồ sơ dịch vụ"
            return StudentServiceApplication(
                id: JSONExtract.string(item, keys: ["id"]) ?? "app-\(idx)",
                code: JSONExtract.string(item, keys: ["code", "applicationCode", "referenceCode"]) ?? "#\(idx + 1)",
                serviceName: serviceName,
                status: JSONExtract.string(item, keys: ["status", "state"]) ?? "SUBMITTED",
                createdAt: JSONExtract.date(item, keys: ["createdAt", "submittedAt"]),
                updatedAt: JSONExtract.date(item, keys: ["updatedAt"]),
                note: JSONExtract.string(item, keys: ["note", "rejectionReason", "resultNote", "summary"])
            )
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

    private func extractLocalizedText(_ raw: Any?) -> String? {
        if let str = raw as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let dict = raw as? [String: Any] {
            return JSONExtract.string(dict, keys: ["text", "fallback", "vi", "en", "value"])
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

    public func toggleVoiceReaction(postID: String, type: String = "LIKE") async throws -> (total: Int, myReaction: String?) {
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
        let counts = (dict["reactionCounts"] as? [String: Any]) ?? [:]
        let total = counts.values.reduce(0) { sum, val in
            sum + ((val as? Int) ?? (val as? NSNumber)?.intValue ?? 0)
        }
        let myReaction = JSONExtract.string(dict, keys: ["myReaction"])
        return (total, myReaction)
    }

    public func submitVoiceFeedback(
        content: String,
        departmentIDs: [String],
        topicIDs: [String]
    ) async throws {
        let payload: [String: Any] = [
            "content": content.trimmingCharacters(in: .whitespacesAndNewlines),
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

    private func parseVoicePost(from dict: [String: Any]) -> VoiceFeedbackPost? {
        guard let id = JSONExtract.string(dict, keys: ["id"]) else { return nil }
        let rawContent = JSONExtract.string(dict, keys: ["content"]) ?? ""
        let deptNames = (dict["departmentNames"] as? [String])
            ?? JSONExtract.string(dict, keys: ["departmentName"]).map { [$0] }
            ?? []
        let topicNames = (dict["topicNames"] as? [String])
            ?? JSONExtract.string(dict, keys: ["topicName"]).map { [$0] }
            ?? []
        let counts = (dict["reactionCounts"] as? [String: Any]) ?? [:]
        let totalReactions = counts.values.reduce(0) { sum, val in
            sum + ((val as? Int) ?? (val as? NSNumber)?.intValue ?? 0)
        }
        let rawReplies = JSONExtract.objectArray(dict, keys: ["replies"]) ?? []
        let replies = rawReplies.enumerated().map { idx, rep in
            VoiceFeedbackReply(
                id: JSONExtract.string(rep, keys: ["id"]) ?? "rep-\(idx)",
                authorLabel: JSONExtract.string(rep, keys: ["authorLabel", "authorName"]) ?? "Đơn vị phụ trách",
                content: PortalHTMLCleaner.stripToPlainText(JSONExtract.string(rep, keys: ["content"]) ?? ""),
                createdAt: JSONExtract.date(rep, keys: ["createdAt"]),
                isOfficialDepartment: JSONExtract.string(rep, keys: ["source"])?.uppercased() == "DEPARTMENT"
            )
        }

        return VoiceFeedbackPost(
            id: id,
            authorLabel: JSONExtract.string(dict, keys: ["authorLabel"]) ?? "Ẩn danh",
            content: PortalHTMLCleaner.stripToPlainText(rawContent),
            createdAt: JSONExtract.date(dict, keys: ["createdAt"]),
            departmentNames: deptNames,
            topicNames: topicNames,
            replyCount: max(JSONExtract.int(dict, keys: ["replyCount"]) ?? 0, replies.count),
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

    public func fetchSupportTags() async -> [SupportTag] {
        guard let req = try? HTTPRequest.make(
            baseURL: environment.supportBaseURL,
            path: "/api/tags",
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
            return SupportTag(
                id: id,
                name: name,
                colorHex: JSONExtract.string(item, keys: ["color"]),
                departmentID: JSONExtract.string(item, keys: ["departmentId"])
            )
        }
    }

    public func fetchMySupportTickets() async throws -> [SupportTicketItem] {
        // Next.js routes /api/tickets/[id] with a UUID lookup, so /api/tickets/my triggers HTTP 500.
        let effectiveResp = try await executePortalRequest(
            scope: .support,
            baseURL: environment.supportBaseURL,
            path: "/api/tickets",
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
        let resp = try await executePortalRequest(
            scope: .support,
            baseURL: environment.supportBaseURL,
            path: "/api/tickets/\(encoded)",
            method: .get
        )
        guard resp.isSuccess,
              let dict = try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any]
        else {
            let msg = HTTPClient.extractServerMessage(from: resp.body)
            throw HTTPError.httpStatus(code: resp.statusCode, message: msg, body: resp.body)
        }
        let inner = JSONExtract.object(dict, keys: ["ticket", "data"]) ?? dict
        return parseSupportTicket(from: inner, fallbackIndex: 0)
    }

    public func createSupportTicket(
        title: String,
        description: String,
        departmentID: String,
        tagIDs: [String]
    ) async throws -> SupportTicketItem {
        var payload: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespacesAndNewlines),
            "description": description.trimmingCharacters(in: .whitespacesAndNewlines),
            "departmentId": departmentID,
        ]
        if !tagIDs.isEmpty {
            payload["tagIds"] = tagIDs
        }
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
        return SupportTicketItem(id: UUID().uuidString, code: "NEW", title: title, description: description, status: "OPEN")
    }

    private func parseSupportTicket(from dict: [String: Any], fallbackIndex: Int) -> SupportTicketItem {
        let deptObj = JSONExtract.object(dict, keys: ["department"])
        let rawMessages = JSONExtract.objectArray(dict, keys: ["messages", "comments", "replies"]) ?? []
        let messages = rawMessages.enumerated().map { idx, m in
            let authorObj = JSONExtract.object(m, keys: ["author", "user"])
            return SupportTicketMessage(
                id: JSONExtract.string(m, keys: ["id"]) ?? "msg-\(idx)",
                authorName: JSONExtract.string(m, keys: ["authorName", "senderName"])
                    ?? authorObj.flatMap { JSONExtract.string($0, keys: ["name", "fullName", "email"]) }
                    ?? "Hỗ trợ",
                content: PortalHTMLCleaner.stripToPlainText(JSONExtract.string(m, keys: ["content", "message", "body"]) ?? ""),
                createdAt: JSONExtract.date(m, keys: ["createdAt"]),
                isStaff: JSONExtract.bool(m, keys: ["isStaff", "isFromStaff"])
                    ?? (JSONExtract.string(m, keys: ["senderRole"])?.uppercased() != "STUDENT")
            )
        }

        return SupportTicketItem(
            id: JSONExtract.string(dict, keys: ["id"]) ?? "ticket-\(fallbackIndex)",
            code: JSONExtract.string(dict, keys: ["ticketNumber", "code", "number"]) ?? "#\(fallbackIndex + 1)",
            title: JSONExtract.string(dict, keys: ["title", "subject"]) ?? "Yêu cầu hỗ trợ",
            description: JSONExtract.string(dict, keys: ["description", "content"]).map(PortalHTMLCleaner.stripToPlainText),
            status: JSONExtract.string(dict, keys: ["status"]) ?? "OPEN",
            priority: JSONExtract.string(dict, keys: ["priority"]),
            departmentName: JSONExtract.string(dict, keys: ["departmentName"])
                ?? deptObj.flatMap { JSONExtract.string($0, keys: ["name"]) },
            createdAt: JSONExtract.date(dict, keys: ["createdAt"]),
            updatedAt: JSONExtract.date(dict, keys: ["updatedAt"]),
            messages: messages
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
        method: HTTPMethod,
        body: Data? = nil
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
                headers["Content-Type"] = "application/json"
            }
            let req = try HTTPRequest.make(
                baseURL: baseURL,
                path: path,
                method: method,
                headers: headers,
                body: body,
                timeoutInterval: 20,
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
        body: Data? = nil
    ) async throws -> HTTPResponse {
        let origin = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var headers: [String: String] = [
            "Accept": "application/json",
            "Origin": origin,
            "Referer": "\(origin)/",
        ]
        if body != nil {
            headers["Content-Type"] = "application/json"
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
            timeoutInterval: 20,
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
                timeoutInterval: 20,
                followRedirects: false
            )
            return try await client.executeRaw(retryReq)
        }
        return first
    }
}

public enum PortalHTMLCleaner: Sendable {
    public static func stripToPlainText(_ html: String) -> String {
        guard html.contains("<") || html.contains("&") else {
            return html.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var text = html
            .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"</(?:div|p|li|tr)>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let entities: [(String, String)] = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&times;", "×"),
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        text = text.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
