import Foundation
import VAUCore

public struct DisciplineEndpoints: Sendable {
    public let environment: AppEnvironment
    public let client: HTTPClient
    public let cookieProvider: @Sendable (_ forceRefresh: Bool) async throws -> String?

    public init(
        environment: AppEnvironment = .production,
        client: HTTPClient = HTTPClient(),
        cookieProvider: @escaping @Sendable (_ forceRefresh: Bool) async throws -> String?
    ) {
        self.environment = environment
        self.client = client
        self.cookieProvider = cookieProvider
    }

    private func executeSAMS(
        path: String,
        method: HTTPMethod = .get,
        queryItems: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: Data? = nil
    ) async throws -> HTTPResponse {
        var forceRefresh = false
        for attempt in 0..<2 {
            guard let cookie = try await cookieProvider(forceRefresh), !cookie.isEmpty else {
                throw AuthError.sessionExpired("Vui lòng đăng nhập lại để xem Kết quả rèn luyện.")
            }
            var reqHeaders = headers
            reqHeaders["Cookie"] = cookie
            if reqHeaders["Accept"] == nil {
                reqHeaders["Accept"] = "application/json"
            }

            let request = try HTTPRequest.make(
                baseURL: environment.portalBaseURL,
                path: "/bff/sams/v1\(path)",
                method: method,
                queryItems: queryItems,
                headers: reqHeaders,
                body: body
            )
            do {
                return try await client.execute(request)
            } catch let HTTPError.httpStatus(code, _, _) where code == 401 && attempt == 0 {
                forceRefresh = true
                continue
            }
        }
        throw AuthError.sessionExpired("Phiên Kết quả rèn luyện đã hết hạn.")
    }

    public func fetchMyResults() async throws -> [DisciplineResultItem] {
        let response = try await executeSAMS(path: "/conduct/me/results")
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let list = payload as? [[String: Any]] else { return [] }
        return list.map(parseResultItem)
    }

    public func fetchMyTasks() async throws -> DisciplineTasksOverview {
        let response = try await executeSAMS(path: "/conduct/me/tasks")
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else { return DisciplineTasksOverview() }
        let taskList = (JSONExtract.objectArray(dict, keys: ["tasks"]) ?? []).enumerated().map { idx, t in
            let campaignID = JSONExtract.string(t, keys: ["campaignId"]) ?? "task-\(idx)"
            return DisciplineTaskItem(
                id: JSONExtract.string(t, keys: ["submissionId", "id"]) ?? "\(campaignID)-\(idx)",
                campaignID: campaignID,
                campaignName: JSONExtract.string(t, keys: ["campaignName", "name"]) ?? "Đợt đánh giá rèn luyện",
                semesterName: JSONExtract.string(t, keys: ["semesterName"]),
                creditClassID: JSONExtract.string(t, keys: ["creditClassId"]),
                creditClassName: JSONExtract.string(t, keys: ["creditClassName", "creditClassCode"]),
                submissionID: JSONExtract.string(t, keys: ["submissionId"]),
                step: JSONExtract.int(t, keys: ["step", "currentStep"]) ?? 1,
                status: JSONExtract.string(t, keys: ["status"]) ?? "open",
                endDate: JSONExtract.string(t, keys: ["endDate", "windowEndDate"])
            )
        }
        let guideURL = JSONExtract.string(dict, keys: ["guideUrl"]).flatMap(URL.init(string:))
        return DisciplineTasksOverview(
            requiresAction: JSONExtract.bool(dict, keys: ["requiresAction"]) ?? false,
            blocksOtherFeatures: JSONExtract.bool(dict, keys: ["blocksOtherFeatures"]) ?? false,
            blockingReason: JSONExtract.string(dict, keys: ["blockingReason"]),
            tasks: taskList,
            guideURL: guideURL
        )
    }

    public func fetchMyAppeals() async throws -> [DisciplineAppealSummary] {
        let response = try await executeSAMS(path: "/conduct/me/appeals")
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let list = payload as? [[String: Any]] else { return [] }
        return list.compactMap(parseAppealSummary)
    }

    public func fetchSubmissionDetail(id: String) async throws -> DisciplineSubmissionDetail {
        let response = try await executeSAMS(path: "/conduct/submissions/\(id)")
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for conduct submission detail")
        }
        return parseSubmissionDetail(from: dict, fallbackID: id)
    }

    public func fetchSubmissionPDF(id: String) async throws -> Data {
        let response = try await executeSAMS(
            path: "/conduct/submissions/\(id)/pdf",
            headers: ["Accept": "application/pdf"]
        )
        guard response.body.starts(with: Data([0x25, 0x50, 0x44, 0x46, 0x2D])) else {
            throw BFFDecodeError.decodingFailed("Tệp PDF phiếu rèn luyện không hợp lệ.")
        }
        return response.body
    }

    public func saveSubmissionDraft(
        id: String,
        step: Int,
        lines: [DisciplineDraftLineInput]
    ) async throws -> DisciplineSubmissionDetail {
        let body = try HTTPRequest.jsonBody(DisciplineSubmissionSavePayload(step: step, lines: lines))
        let response = try await executeSAMS(
            path: "/conduct/submissions/\(id)/draft",
            method: .put,
            headers: ["Content-Type": "application/json"],
            body: body
        )
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        if let dict = payload as? [String: Any] {
            return parseSubmissionDetail(from: dict, fallbackID: id)
        }
        return try await fetchSubmissionDetail(id: id)
    }

    public func submitSubmission(
        id: String,
        step: Int,
        lines: [DisciplineDraftLineInput]
    ) async throws -> DisciplineSubmissionDetail {
        let body = try HTTPRequest.jsonBody(DisciplineSubmissionSavePayload(step: step, lines: lines))
        let response = try await executeSAMS(
            path: "/conduct/submissions/\(id)/submit",
            method: .post,
            headers: ["Content-Type": "application/json"],
            body: body
        )
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        if let dict = payload as? [String: Any] {
            return parseSubmissionDetail(from: dict, fallbackID: id)
        }
        return try await fetchSubmissionDetail(id: id)
    }

    public func ensureSubmission(campaignID: String, creditClassID: String) async throws -> DisciplineSubmissionDetail {
        let response = try await executeSAMS(
            path: "/conduct/campaigns/\(campaignID)/classes/\(creditClassID)/submissions/ensure",
            method: .post,
            headers: ["Content-Type": "application/json"],
            body: Data("{}".utf8)
        )
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        if let dict = payload as? [String: Any] {
            if let submissionID = JSONExtract.string(dict, keys: ["submissionId", "id"]),
               dict["criteria"] == nil
            {
                return try await fetchSubmissionDetail(id: submissionID)
            }
            return parseSubmissionDetail(from: dict, fallbackID: campaignID)
        }
        throw BFFDecodeError.decodingFailed("Không khởi tạo được phiếu đánh giá rèn luyện.")
    }

    public func uploadEvidenceFile(
        data: Data,
        fileName: String,
        mimeType: String
    ) async throws -> DisciplineFileAsset {
        let boundary = "VAUBoundary-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"module\"\r\n\r\nconduct\r\n".utf8))
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"purpose\"\r\n\r\nCONDUCT_EVIDENCE\r\n".utf8))
        body.append(Data("--\(boundary)--\r\n".utf8))

        let response = try await executeSAMS(
            path: "/files",
            method: .post,
            headers: ["Content-Type": "multipart/form-data; boundary=\(boundary)"],
            body: body
        )
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any],
              let id = JSONExtract.string(dict, keys: ["id", "fileAssetId"])
        else {
            throw BFFDecodeError.decodingFailed("Không tải lên được tệp minh chứng.")
        }
        return DisciplineFileAsset(
            id: id,
            fileName: JSONExtract.string(dict, keys: ["fileName", "originalFileName", "name"]) ?? fileName,
            contentType: JSONExtract.string(dict, keys: ["contentType", "mimeType"]) ?? mimeType,
            sizeBytes: JSONExtract.int(dict, keys: ["sizeBytes", "size"]) ?? data.count
        )
    }

    public func attachEvidence(
        submissionID: String,
        criterionID: String,
        fileAssetID: String,
        step: Int = 1
    ) async throws {
        struct AttachBody: Encodable {
            let fileAssetId: String
            let step: Int
        }
        let body = try HTTPRequest.jsonBody(AttachBody(fileAssetId: fileAssetID, step: step))
        _ = try await executeSAMS(
            path: "/conduct/submissions/\(submissionID)/criteria/\(criterionID)/files",
            method: .post,
            headers: ["Content-Type": "application/json"],
            body: body
        )
    }

    public func deleteEvidence(evidenceID: String) async throws {
        _ = try await executeSAMS(
            path: "/conduct/evidences/\(evidenceID)",
            method: .delete
        )
    }

    public func resubmitAppealSupplement(
        id: String,
        payload: DisciplineAppealSupplementPayload
    ) async throws -> DisciplineAppealDetail {
        let body = try HTTPRequest.jsonBody(payload)
        let response = try await executeSAMS(
            path: "/conduct/appeals/\(id)/resubmit-supplement",
            method: .post,
            headers: ["Content-Type": "application/json"],
            body: body
        )
        let (unwrapped, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        if let dict = unwrapped as? [String: Any] {
            return parseAppealDetail(from: dict, fallbackID: id)
        }
        return try await fetchAppealDetail(id: id)
    }

    public func fetchAppealDetail(id: String) async throws -> DisciplineAppealDetail {
        let response = try await executeSAMS(path: "/conduct/appeals/\(id)")
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for appeal detail")
        }
        return parseAppealDetail(from: dict, fallbackID: id)
    }

    public func submitAppeal(
        submissionID: String,
        payload: DisciplineAppealCreatePayload
    ) async throws -> DisciplineAppealSummary {
        let body = try HTTPRequest.jsonBody(payload)
        let response = try await executeSAMS(
            path: "/conduct/submissions/\(submissionID)/appeals",
            method: .post,
            headers: ["Content-Type": "application/json"],
            body: body
        )
        let (unwrapped, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        if let dict = unwrapped as? [String: Any], let parsed = parseAppealSummary(from: dict) {
            return parsed
        }
        return DisciplineAppealSummary(
            id: UUID().uuidString,
            code: "PK",
            submissionID: submissionID,
            appealType: payload.appealType,
            status: "PendingAdvisor",
            reason: payload.reason
        )
    }

    public func withdrawAppeal(id: String) async throws -> DisciplineAppealDetail {
        let response = try await executeSAMS(
            path: "/conduct/appeals/\(id)/withdraw",
            method: .post
        )
        let (unwrapped, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        if let dict = unwrapped as? [String: Any] {
            return parseAppealDetail(from: dict, fallbackID: id)
        }
        return try await fetchAppealDetail(id: id)
    }

    private func parseResultItem(from dict: [String: Any]) -> DisciplineResultItem {
        let periods = (JSONExtract.objectArray(dict, keys: ["openAppealPeriods"]) ?? []).compactMap(parseAppealPeriod)
        var appeals = (JSONExtract.objectArray(dict, keys: ["appeals"]) ?? []).compactMap(parseAppealSummary)
        if appeals.isEmpty, let latestID = JSONExtract.string(dict, keys: ["latestAppealId"]) {
            appeals.append(
                DisciplineAppealSummary(
                    id: latestID,
                    code: JSONExtract.string(dict, keys: ["latestAppealCode"]) ?? "",
                    submissionID: JSONExtract.string(dict, keys: ["submissionId"]),
                    semesterName: JSONExtract.string(dict, keys: ["semesterName"]),
                    status: JSONExtract.string(dict, keys: ["latestAppealStatus"]) ?? "PendingAdvisor",
                    rejectedAtStage: JSONExtract.string(dict, keys: ["latestAppealRejectedAtStage"])
                )
            )
        }

        return DisciplineResultItem(
            submissionID: JSONExtract.string(dict, keys: ["submissionId"]),
            campaignID: JSONExtract.string(dict, keys: ["campaignId"]),
            creditClassID: JSONExtract.string(dict, keys: ["creditClassId"]),
            studentCode: JSONExtract.string(dict, keys: ["studentCode"]),
            semesterID: JSONExtract.string(dict, keys: ["semesterId"]),
            semesterName: JSONExtract.string(dict, keys: ["semesterName"]) ?? "Học kỳ",
            academicYearName: JSONExtract.string(dict, keys: ["academicYearName"]),
            campaignName: JSONExtract.string(dict, keys: ["campaignName"]),
            conductScore: JSONExtract.double(dict, keys: ["conductScore"]) ?? 0,
            academicScore: JSONExtract.double(dict, keys: ["academicScore"]) ?? 0,
            totalScore: JSONExtract.double(dict, keys: ["totalScore", "finalTotalScore", "conductScore"]) ?? 0,
            rankCode: JSONExtract.string(dict, keys: ["rankCode"]),
            rankName: JSONExtract.string(dict, keys: ["rankName"]),
            resultOrigin: JSONExtract.string(dict, keys: ["resultOrigin"]) ?? "Native",
            canViewSubmission: JSONExtract.bool(dict, keys: ["canViewSubmission"]) ?? false,
            appealWindowOpen: JSONExtract.bool(dict, keys: ["appealWindowOpen"]) ?? false,
            appealOpenAtUtc: JSONExtract.string(dict, keys: ["appealOpenAtUtc"]),
            appealCloseAtUtc: JSONExtract.string(dict, keys: ["appealCloseAtUtc"]),
            canSubmitAppeal: JSONExtract.bool(dict, keys: ["canSubmitAppeal"]) ?? false,
            appeals: appeals,
            openAppealPeriods: periods
        )
    }

    private func parseAppealPeriod(from dict: [String: Any]) -> DisciplineAppealPeriod? {
        guard let id = JSONExtract.string(dict, keys: ["id"]) else { return nil }
        return DisciplineAppealPeriod(
            id: id,
            code: JSONExtract.string(dict, keys: ["code"]) ?? "",
            name: JSONExtract.string(dict, keys: ["name"]) ?? "Đợt phúc khảo",
            allowedAppealTypes: JSONExtract.string(dict, keys: ["allowedAppealTypes"]) ?? "Both",
            studentOpenAtUtc: JSONExtract.string(dict, keys: ["studentOpenAtUtc"]),
            studentCloseAtUtc: JSONExtract.string(dict, keys: ["studentCloseAtUtc"]),
            maxRoundsPerStudent: JSONExtract.int(dict, keys: ["maxRoundsPerStudent"]) ?? 1,
            usedRounds: JSONExtract.int(dict, keys: ["usedRounds"]) ?? 0,
            canSubmitComplaint: JSONExtract.bool(dict, keys: ["canSubmitComplaint"]) ?? false,
            canSubmitSupplement: JSONExtract.bool(dict, keys: ["canSubmitSupplement"]) ?? false,
            requireThreeTierApproval: JSONExtract.bool(dict, keys: ["requireThreeTierApproval"]) ?? true
        )
    }

    private func parseAppealSummary(from dict: [String: Any]) -> DisciplineAppealSummary? {
        guard let id = JSONExtract.string(dict, keys: ["id"]) else { return nil }
        return DisciplineAppealSummary(
            id: id,
            code: JSONExtract.string(dict, keys: ["code"]) ?? "",
            submissionID: JSONExtract.string(dict, keys: ["submissionId"]),
            semesterName: JSONExtract.string(dict, keys: ["semesterName"]),
            appealType: JSONExtract.string(dict, keys: ["appealType"]) ?? "Complaint",
            status: JSONExtract.string(dict, keys: ["status"]) ?? "PendingAdvisor",
            rejectedAtStage: JSONExtract.string(dict, keys: ["rejectedAtStage"]),
            roundNumber: JSONExtract.int(dict, keys: ["roundNumber"]) ?? 1,
            reason: JSONExtract.string(dict, keys: ["reason"]),
            createdAtUtc: JSONExtract.string(dict, keys: ["createdAtUtc"])
        )
    }

    private func parseSubmissionDetail(from dict: [String: Any], fallbackID: String) -> DisciplineSubmissionDetail {
        let sub = dict["submission"] as? [String: Any] ?? dict
        let campaign = dict["campaign"] as? [String: Any]
        let cls = dict["class"] as? [String: Any]
        let appealSummary = dict["appealSummary"] as? [String: Any]

        let stepTotals = (JSONExtract.objectArray(dict, keys: ["stepTotals"]) ?? []).compactMap { item -> DisciplineStepTotal? in
            guard let step = JSONExtract.int(item, keys: ["step"]) else { return nil }
            return DisciplineStepTotal(
                step: step,
                totalScore: JSONExtract.double(item, keys: ["totalScore"]) ?? 0,
                rankCode: JSONExtract.string(item, keys: ["rankCode"]),
                rankName: JSONExtract.string(item, keys: ["rankName"]),
                totalSource: JSONExtract.string(item, keys: ["totalSource"])
            )
        }.sorted { $0.step < $1.step }

        let stepSubmissions = (JSONExtract.objectArray(dict, keys: ["stepSubmissions"]) ?? []).compactMap { item -> DisciplineStepSubmission? in
            guard let step = JSONExtract.int(item, keys: ["step"]) else { return nil }
            return DisciplineStepSubmission(step: step, submittedAtUtc: JSONExtract.string(item, keys: ["submittedAtUtc"]))
        }.sorted { $0.step < $1.step }

        let criteria = (JSONExtract.objectArray(dict, keys: ["criteria"]) ?? []).compactMap { item -> DisciplineCriterion? in
            guard let id = JSONExtract.string(item, keys: ["id"]) else { return nil }
            return DisciplineCriterion(
                id: id,
                parentID: JSONExtract.string(item, keys: ["parentId"]),
                code: JSONExtract.string(item, keys: ["code"]) ?? "",
                content: JSONExtract.string(item, keys: ["content"]) ?? "",
                sortOrder: JSONExtract.int(item, keys: ["sortOrder"]) ?? 0,
                minScore: JSONExtract.double(item, keys: ["minScore"]) ?? 0,
                maxScore: JSONExtract.double(item, keys: ["maxScore"]) ?? 0,
                step: JSONExtract.double(item, keys: ["step"]) ?? 1,
                isGroup: JSONExtract.bool(item, keys: ["isGroup"]) ?? false,
                lockSelfScore: JSONExtract.bool(item, keys: ["lockSelfScore"]) ?? false,
                evidenceRequired: JSONExtract.bool(item, keys: ["evidenceRequired"]) ?? false,
                scoreDescription: JSONExtract.string(item, keys: ["scoreDescription"]),
                isAcademicScore: JSONExtract.bool(item, keys: ["isAcademicScore"]) ?? false,
                isLockedForAppeal: JSONExtract.bool(item, keys: ["isLockedForAppeal"]) ?? false,
                appealLockReason: JSONExtract.string(item, keys: ["appealLockReason"])
            )
        }.sorted { $0.sortOrder < $1.sortOrder }

        let scoreLines = (JSONExtract.objectArray(dict, keys: ["scoreLines"]) ?? []).compactMap { item -> DisciplineScoreLine? in
            guard let criterionID = JSONExtract.string(item, keys: ["criterionId"]),
                  let step = JSONExtract.int(item, keys: ["step"])
            else { return nil }
            return DisciplineScoreLine(
                id: JSONExtract.string(item, keys: ["id"]) ?? "\(criterionID)-\(step)",
                criterionID: criterionID,
                step: step,
                score: JSONExtract.double(item, keys: ["score"]) ?? 0,
                note: JSONExtract.string(item, keys: ["note"])
            )
        }

        var effectiveMap: [String: Double] = [:]
        for item in JSONExtract.objectArray(dict, keys: ["effectiveScores"]) ?? [] {
            if let criterionID = JSONExtract.string(item, keys: ["criterionId"]),
               let score = JSONExtract.double(item, keys: ["score"])
            {
                effectiveMap[criterionID] = score
            }
        }

        let evidences = (JSONExtract.objectArray(dict, keys: ["evidences"]) ?? []).compactMap { item -> DisciplineEvidence? in
            guard let id = JSONExtract.string(item, keys: ["id"]),
                  let criterionID = JSONExtract.string(item, keys: ["criterionId"])
            else { return nil }
            return DisciplineEvidence(
                id: id,
                criterionID: criterionID,
                fileAssetID: JSONExtract.string(item, keys: ["fileAssetId"]),
                fileName: JSONExtract.string(item, keys: ["fileName", "originalFileName"]) ?? "Minh chứng",
                contentType: JSONExtract.string(item, keys: ["contentType"])
            )
        }

        let openPeriods = (appealSummary.flatMap { JSONExtract.objectArray($0, keys: ["openAppealPeriods"]) } ?? [])
            .compactMap(parseAppealPeriod)

        return DisciplineSubmissionDetail(
            id: JSONExtract.string(sub, keys: ["id"]) ?? fallbackID,
            campaignID: JSONExtract.string(sub, keys: ["campaignId"]),
            campaignName: campaign.flatMap { JSONExtract.string($0, keys: ["name", "formName"]) },
            semesterName: campaign.flatMap { JSONExtract.string($0, keys: ["semesterName"]) },
            studentCode: JSONExtract.string(sub, keys: ["studentCode"]),
            studentName: JSONExtract.string(sub, keys: ["studentName"]),
            className: cls.flatMap { JSONExtract.string($0, keys: ["creditClassName", "creditClassCode"]) },
            currentStep: JSONExtract.int(sub, keys: ["currentStep"]) ?? 1,
            status: JSONExtract.string(sub, keys: ["status"]) ?? "submitted",
            totalScore: JSONExtract.double(sub, keys: ["totalScore"]) ?? 0,
            finalTotalScore: JSONExtract.double(dict, keys: ["finalTotalScore"])
                ?? JSONExtract.double(sub, keys: ["finalTotalScore", "totalScore"]) ?? 0,
            academicBonusScore: JSONExtract.double(dict, keys: ["academicBonusScore"])
                ?? JSONExtract.double(sub, keys: ["academicBonusScore"]),
            academicGpaScale4: JSONExtract.double(dict, keys: ["academicGpaScale4"])
                ?? JSONExtract.double(sub, keys: ["academicGpaScale4"]),
            rankCode: JSONExtract.string(sub, keys: ["rankCode"]),
            rankName: JSONExtract.string(sub, keys: ["rankName"]),
            isOfficial: JSONExtract.bool(sub, keys: ["isOfficial"]) ?? false,
            isPublished: JSONExtract.bool(sub, keys: ["isPublished"]) ?? false,
            editableStep: JSONExtract.int(dict, keys: ["editableStep"]),
            canActOnCurrentStep: JSONExtract.bool(dict, keys: ["canActOnCurrentStep"]) ?? false,
            stepTotals: stepTotals,
            stepSubmissions: stepSubmissions,
            criteria: criteria,
            scoreLines: scoreLines,
            effectiveScores: effectiveMap,
            evidences: evidences,
            openAppealPeriods: openPeriods,
            canSubmitAppeal: appealSummary.flatMap { JSONExtract.bool($0, keys: ["canSubmitAppeal"]) } ?? false,
            appealMaxRounds: appealSummary.flatMap { JSONExtract.int($0, keys: ["appealMaxRounds"]) } ?? 1,
            appealUsedRounds: appealSummary.flatMap { JSONExtract.int($0, keys: ["usedRounds"]) } ?? 0
        )
    }

    private func parseAppealDetail(from dict: [String: Any], fallbackID: String) -> DisciplineAppealDetail {
        let permissions = dict["permissions"] as? [String: Any]
        let items = (JSONExtract.objectArray(dict, keys: ["items"]) ?? []).enumerated().map { idx, item in
            DisciplineAppealItemDetail(
                id: JSONExtract.string(item, keys: ["id"]) ?? "item-\(idx)",
                criterionID: JSONExtract.string(item, keys: ["criterionId"]),
                criterionCode: JSONExtract.string(item, keys: ["criterionCode"]),
                criterionContent: JSONExtract.string(item, keys: ["criterionTitle", "criterionContent", "content"]),
                currentScore: JSONExtract.double(item, keys: ["scoreBefore", "currentScore"]),
                requestedScore: JSONExtract.double(item, keys: ["requestedScore"]),
                approvedScore: JSONExtract.double(item, keys: ["approvedScore"]),
                isAcademicScore: JSONExtract.bool(item, keys: ["isAcademicScore"]) ?? false,
                studentNote: JSONExtract.string(item, keys: ["studentNote", "note"]),
                reviewerNote: JSONExtract.string(item, keys: ["reviewerNote", "advisorNote"])
            )
        }
        let files = (JSONExtract.objectArray(dict, keys: ["files", "fileAssets", "evidences"]) ?? []).compactMap { f -> DisciplineFileAsset? in
            guard let id = JSONExtract.string(f, keys: ["id", "fileAssetId"]) else { return nil }
            return DisciplineFileAsset(
                id: id,
                fileName: JSONExtract.string(f, keys: ["fileName", "originalFileName", "name"]) ?? "Minh chứng",
                contentType: JSONExtract.string(f, keys: ["contentType"]),
                sizeBytes: JSONExtract.int(f, keys: ["sizeBytes", "size"])
            )
        }
        return DisciplineAppealDetail(
            id: JSONExtract.string(dict, keys: ["id"]) ?? fallbackID,
            code: JSONExtract.string(dict, keys: ["code"]) ?? "",
            submissionID: JSONExtract.string(dict, keys: ["submissionId"]),
            appealType: JSONExtract.string(dict, keys: ["appealType"]) ?? "Complaint",
            status: JSONExtract.string(dict, keys: ["status"]) ?? "PendingAdvisor",
            rejectedAtStage: JSONExtract.string(dict, keys: ["rejectedAtStage"]),
            reason: JSONExtract.string(dict, keys: ["reason"]),
            createdAtUtc: JSONExtract.string(dict, keys: ["createdAtUtc"]),
            updatedAtUtc: JSONExtract.string(dict, keys: ["updatedAtUtc"]),
            canWithdraw: permissions.flatMap { JSONExtract.bool($0, keys: ["canWithdraw"]) } ?? false,
            canResubmitSupplement: permissions.flatMap { JSONExtract.bool($0, keys: ["canResubmitSupplement"]) } ?? false,
            supplementCount: JSONExtract.int(dict, keys: ["supplementCount"]) ?? 0,
            supplementRequestedAtStage: JSONExtract.string(dict, keys: ["supplementRequestedAtStage"]),
            supplementRequestedByName: JSONExtract.string(dict, keys: ["supplementRequestedByName"]),
            supplementRequestNote: JSONExtract.string(dict, keys: ["supplementRequestNote"]),
            supplementResponseNote: JSONExtract.string(dict, keys: ["supplementResponseNote"]),
            advisorDecision: JSONExtract.string(dict, keys: ["advisorDecision"]),
            advisorDecisionNote: JSONExtract.string(dict, keys: ["advisorDecisionNote", "advisorComment"]),
            facultyDecision: JSONExtract.string(dict, keys: ["facultyDecision"]),
            facultyDecisionNote: JSONExtract.string(dict, keys: ["facultyDecisionNote"]),
            studentAffairsDecision: JSONExtract.string(dict, keys: ["studentAffairsDecision"]),
            studentAffairsNote: JSONExtract.string(dict, keys: ["studentAffairsNote", "finalDecisionNote"]),
            items: items,
            files: files
        )
    }
}
