import Foundation
import VAUCore

public struct SurveyEndpoints: Sendable {
    public let environment: AppEnvironment
    public let client: AuthenticatedHTTPClient

    public init(environment: AppEnvironment = .production, client: AuthenticatedHTTPClient) {
        self.environment = environment
        self.client = client
    }

    /// Lists student surveys (`GET /api/surveys/me?status=pending|completed`).
    public func fetchSurveys(status: SurveyListStatus) async throws -> [SurveySummary] {
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/surveys/me",
            queryItems: [URLQueryItem(name: "status", value: status.rawValue)],
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let list = payload as? [[String: Any]] else {
            return []
        }
        return list.compactMap { parseSummary(from: $0, fallbackStatus: status) }
    }

    /// Loads full survey sections, questions, options, and saved answers.
    /// Negative IDs map to campaign endpoints (`/api/surveys/me/campaigns/{abs(id)}`),
    /// matching VAU's web portal client.
    public func fetchSurveyDetail(id: Int, scopeID: Int? = nil) async throws -> SurveyDetail {
        let path: String
        var queryItems: [URLQueryItem] = []
        if id < 0 {
            path = "/api/surveys/me/campaigns/\(abs(id))"
            if let scopeID {
                queryItems.append(URLQueryItem(name: "scopeId", value: "\(scopeID)"))
            }
        } else {
            path = "/api/surveys/me/\(id)"
        }

        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: path,
            queryItems: queryItems,
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for survey detail")
        }
        return try parseDetail(from: dict, fallbackID: id)
    }

    /// Saves a draft (`POST /api/surveys/me/{id}/draft` or campaign variant).
    public func saveDraft(
        id: Int,
        scopeID: Int? = nil,
        answers: [SurveyAnswerInput]
    ) async throws {
        try await postAnswers(id: id, scopeID: scopeID, action: "draft", answers: answers)
    }

    /// Submits a completed survey (`POST /api/surveys/me/{id}/submit` or campaign variant).
    public func submitSurvey(
        id: Int,
        scopeID: Int? = nil,
        answers: [SurveyAnswerInput]
    ) async throws {
        try await postAnswers(id: id, scopeID: scopeID, action: "submit", answers: answers)
    }

    private func postAnswers(
        id: Int,
        scopeID: Int?,
        action: String,
        answers: [SurveyAnswerInput]
    ) async throws {
        let path: String
        var queryItems: [URLQueryItem] = []
        if id < 0 {
            path = "/api/surveys/me/campaigns/\(abs(id))/\(action)"
            if let scopeID {
                queryItems.append(URLQueryItem(name: "scopeId", value: "\(scopeID)"))
            }
        } else {
            path = "/api/surveys/me/\(id)/\(action)"
        }

        let body = try HTTPRequest.jsonBody(SurveySubmissionBody(answers: answers))
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: path,
            method: .post,
            queryItems: queryItems,
            headers: [
                "Accept": "application/json",
                "Content-Type": "application/json",
            ],
            body: body
        )
        let response = try await client.execute(request)
        // Check explicit success: false in BFF envelope if present.
        if !response.body.isEmpty,
           let raw = try? JSONSerialization.jsonObject(with: response.body) as? [String: Any],
           let success = raw["success"] as? Bool,
           !success
        {
            let message = JSONExtract.string(raw, keys: ["message", "error"]) ?? "Không thể gửi phiếu khảo sát."
            throw HTTPError.httpStatus(code: response.statusCode, message: message, body: response.body)
        }
    }

    private func parseSummary(
        from dict: [String: Any],
        fallbackStatus: SurveyListStatus
    ) -> SurveySummary? {
        guard let id = JSONExtract.int(dict, keys: ["id"]) else {
            return nil
        }
        let rawStatus = JSONExtract.string(dict, keys: ["status"])?.lowercased()
        let status = rawStatus.flatMap(SurveyListStatus.init(rawValue:)) ?? fallbackStatus

        return SurveySummary(
            id: id,
            formID: JSONExtract.int(dict, keys: ["formId", "formID"]),
            periodID: JSONExtract.int(dict, keys: ["periodId", "periodID"]),
            title: JSONExtract.string(dict, keys: ["title"]) ?? "Phiếu khảo sát",
            courseCode: JSONExtract.string(dict, keys: ["courseCode"]),
            courseName: JSONExtract.string(dict, keys: ["courseName"]),
            scopeLabel: JSONExtract.string(dict, keys: ["scopeLabel"]),
            mandatory: JSONExtract.bool(dict, keys: ["mandatory"]) ?? false,
            lecturerName: JSONExtract.string(dict, keys: ["lecturerName"]),
            status: status,
            startAt: JSONExtract.string(dict, keys: ["startAt"]),
            endAt: JSONExtract.string(dict, keys: ["endAt"]),
            canUpdate: JSONExtract.bool(dict, keys: ["canUpdate"]) ?? false,
            isDraft: JSONExtract.bool(dict, keys: ["isDraft"]) ?? false,
            scopeID: JSONExtract.int(dict, keys: ["scopeId", "scopeID"]),
            targetMode: JSONExtract.string(dict, keys: ["targetMode"]),
            audienceType: JSONExtract.string(dict, keys: ["audienceType"])
        )
    }

    private func parseDetail(from dict: [String: Any], fallbackID: Int) throws -> SurveyDetail {
        let metaDict = dict["meta"] as? [String: Any] ?? dict
        let meta = parseSummary(from: metaDict, fallbackStatus: .pending)
            ?? SurveySummary(id: fallbackID, title: "Phiếu khảo sát")

        let sectionObjects = JSONExtract.objectArray(dict, keys: ["sections"]) ?? []
        let sections: [SurveySection] = sectionObjects.enumerated().map { secIdx, sec in
            let sectionID = JSONExtract.int(sec, keys: ["id"]) ?? (secIdx + 1)
            let sortOrder = JSONExtract.int(sec, keys: ["sortOrder"]) ?? secIdx
            let title = JSONExtract.string(sec, keys: ["title"]) ?? ""
            let questionObjects = JSONExtract.objectArray(sec, keys: ["questions"]) ?? []

            let questions: [SurveyQuestion] = questionObjects.enumerated().map { qIdx, q in
                let qID = JSONExtract.int(q, keys: ["id"]) ?? (qIdx + 1)
                let qSort = JSONExtract.int(q, keys: ["sortOrder"]) ?? qIdx
                let qText = JSONExtract.string(q, keys: ["text"]) ?? ""
                let isOpenText = JSONExtract.bool(q, keys: ["isOpenText"]) ?? false
                let optionObjects = JSONExtract.objectArray(q, keys: ["options"]) ?? []
                let options: [SurveyOption] = optionObjects.enumerated().map { oIdx, opt in
                    SurveyOption(
                        id: JSONExtract.int(opt, keys: ["id"]) ?? (oIdx + 1),
                        text: JSONExtract.string(opt, keys: ["text"]) ?? "",
                        sortOrder: JSONExtract.int(opt, keys: ["sortOrder"]) ?? oIdx
                    )
                }
                .sorted {
                    if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
                    return $0.id < $1.id
                }

                return SurveyQuestion(
                    id: qID,
                    text: qText,
                    sortOrder: qSort,
                    isOpenText: isOpenText,
                    options: options,
                    selectedAnswerID: JSONExtract.int(q, keys: ["selectedAnswerId", "selectedAnswerID"]),
                    comment: JSONExtract.string(q, keys: ["comment"])
                )
            }
            .sorted {
                if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
                return $0.id < $1.id
            }

            return SurveySection(
                id: sectionID,
                title: title,
                sortOrder: sortOrder,
                questions: questions
            )
        }
        .sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.id < $1.id
        }

        let canSubmit = JSONExtract.bool(dict, keys: ["canSubmit"]) ?? (meta.status == .pending || meta.canUpdate)
        return SurveyDetail(
            meta: meta,
            header: JSONExtract.string(dict, keys: ["header"]),
            footer: JSONExtract.string(dict, keys: ["footer"]),
            canSubmit: canSubmit,
            sections: sections
        )
    }
}
