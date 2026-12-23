import Foundation
import os
import VAUCore

public enum TuitionEndpointError: Error, LocalizedError, Equatable, Sendable {
    case emptyStudentCode
    case emptyItems

    public var errorDescription: String? {
        switch self {
        case .emptyStudentCode: "Không xác định được mã sinh viên."
        case .emptyItems: "Vui lòng chọn ít nhất một học phần để gia hạn."
        }
    }
}

public struct TuitionEndpoints: Sendable {
    private struct WireUpdatePayload: Encodable {
        struct WireItem: Encodable {
            let courseSectionCode: String
            let tuitionExtensionDate: String
        }
        let items: [WireItem]
    }

    private static let pathSegmentAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
    )

    // Shared by copies within a single authenticated repository, reset on a successful read.
    // Remember a successful negotiation for the extension endpoint only.
    // Payment, debt and history requests keep their portal web session.
    private let mobileExtension = OSAllocatedUnfairLock(initialState: false)
    private static let logger = Logger(subsystem: "com.vinhkhang.vau.edu", category: "TuitionExtension")
    private let overviewRejected = OSAllocatedUnfairLock(initialState: false)
    var isOverviewRejected: Bool { overviewRejected.withLock { $0 } }

    public let environment: AppEnvironment
    public let client: AuthenticatedHTTPClient
    private let portalWeb: PortalWebClient?

    public init(
        environment: AppEnvironment = .production,
        client: AuthenticatedHTTPClient,
        portalWeb: PortalWebClient? = nil
    ) {
        self.environment = environment
        self.client = client
        self.portalWeb = portalWeb
    }

    func executeTuition(_ request: HTTPRequest, refreshOnUnauthorized: Bool) async throws -> HTTPResponse {
        let mayRetry = request.method == .get && refreshOnUnauthorized
        if let portalWeb {
            return try await portalWeb.execute(request, retryUnauthorized: mayRetry)
        }
        // Repository configurations without a web bridge keep their mobile transport.
        return try await client.execute(request, refreshOnUnauthorized: mayRetry)
    }

    public func fetchOverview(
        studentCode: String,
        semesterID: Int
    ) async throws -> TuitionOverview {
        let path = try extensionPath(forStudentCode: studentCode)
        var request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: path,
            queryItems: [URLQueryItem(name: "semesterId", value: "\(semesterID)")],
            headers: ["Accept": "application/json"],
            followRedirects: false
        )

        request.handleCookies = false
        let canRefresh = !isOverviewRejected
        var mobile = portalWeb == nil || mobileExtension.withLock { $0 }
        do {
            let response: HTTPResponse
            if let portalWeb, !mobile {
                do {
                    response = try await portalWeb.execute(
                        request, retryUnauthorized: canRefresh, recognizeBearerChallenge: true
                    )
                } catch is PortalWebClient.BearerChallenge {
                    try Task.checkCancellation()
                    Self.logger.notice("Tuition extension GET requested Bearer authentication")
                    // Use the standard app client for this exact URL only. Never
                    // combine the two sessions or automatically replay a write.
                    mobile = true
                    response = try await client.execute(request, refreshOnUnauthorized: false)
                }
            } else {
                response = try await client.execute(request, refreshOnUnauthorized: canRefresh)
            }
            let overview = try decodeOverview(response, studentCode: studentCode, semesterID: semesterID)
            let usedMobile = mobile
            mobileExtension.withLock { $0 = usedMobile }
            overviewRejected.withLock { $0 = false }
            return overview
        } catch {
            if Self.isAccessDenial(error) {
                overviewRejected.withLock { $0 = true }
                let transport = mobile ? "app" : "portal"
                Self.logger.notice("Tuition extension GET denied, transport=\(transport, privacy: .public)")
            }
            throw error
        }
    }

    private func decodeOverview(_ response: HTTPResponse, studentCode: String, semesterID: Int) throws -> TuitionOverview {
        var (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        if let outer = payload as? [String: Any], outer["courseSections"] == nil,
           outer["items"] == nil, outer["data"] != nil {
            (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(
                from: JSONSerialization.data(withJSONObject: outer)
            )
        }
        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for tuition overview")
        }
        let code = studentCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if let returned = JSONExtract.string(dict, keys: ["studentCode"]),
           returned.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(code) != .orderedSame {
            throw BFFDecodeError.decodingFailed("Tuition account mismatch")
        }
        let total = JSONExtract.int(dict, keys: ["totalCourseSections"])
        let items = JSONExtract.objectArray(dict, keys: ["courseSections", "items"])
        guard items != nil || (total == 0 && dict["courseSections"] == nil && dict["items"] == nil) else {
            throw BFFDecodeError.decodingFailed("Missing tuition course list")
        }
        let sectionObjects = items ?? []
        let sections = sectionObjects.enumerated().map { index, item in
            let code = JSONExtract.string(item, keys: ["courseSectionCode"]) ?? ""
            return TuitionSectionItem(
                id: JSONExtract.string(item, keys: ["courseSectionId", "id"]) ?? (code.isEmpty ? "sec-\(index + 1)" : code),
                courseSectionCode: code,
                subjectCode: JSONExtract.string(item, keys: ["subjectCode"]) ?? "",
                subjectName: JSONExtract.string(item, keys: ["subjectName"]) ?? "",
                isPaid: JSONExtract.bool(item, keys: ["isPaid", "isTuitionPaid"]) ?? false,
                hasTuitionExtension: JSONExtract.bool(item, keys: ["hasTuitionExtension"]) ?? false,
                tuitionExtensionDate: JSONExtract.date(item, keys: ["tuitionExtensionDate"]),
                tuitionExtensionDeadline: JSONExtract.date(item, keys: ["tuitionExtensionDeadline"]),
                tuitionPaymentDeadline: JSONExtract.date(item, keys: ["tuitionPaymentDeadline"]),
                reasonText: JSONExtract.string(item, keys: ["reasonText", "newReasonText", "reason"])
            )
        }

        return TuitionOverview(
            studentCode: code,
            externalTermID: JSONExtract.int(dict, keys: ["externalTermId"]) ?? semesterID,
            semesterID: JSONExtract.string(dict, keys: ["semesterId"]) ?? "\(semesterID)",
            semesterName: JSONExtract.string(dict, keys: ["semesterName"]) ?? "",
            hasTuitionExtension: JSONExtract.bool(dict, keys: ["hasTuitionExtension"]) ?? sections.contains(where: \.hasTuitionExtension),
            totalCourseSections: total ?? sections.count,
            extendedCourseSectionCount: JSONExtract.int(dict, keys: ["extendedCourseSectionCount"]) ?? sections.filter(\.hasTuitionExtension).count,
            hasPaidAllTuition: JSONExtract.bool(dict, keys: ["hasPaidAllTuition"]) ?? sections.allSatisfy(\.isPaid),
            paidCourseSectionCount: JSONExtract.int(dict, keys: ["paidCourseSectionCount"]) ?? sections.filter(\.isPaid).count,
            courseSections: sections
        )
    }

    public func updateExtensions(
        studentCode: String,
        items: [TuitionExtensionUpdateItem]
    ) async throws -> TuitionExtensionUpdateResult {
        guard !items.isEmpty else {
            throw TuitionEndpointError.emptyItems
        }

        let path = try extensionPath(forStudentCode: studentCode)
        let wireBody = WireUpdatePayload(
            items: items.map { item in
                WireUpdatePayload.WireItem(
                    courseSectionCode: item.courseSectionCode.trimmingCharacters(in: .whitespacesAndNewlines),
                    tuitionExtensionDate: item.formattedSchoolISO8601Date()
                )
            }
        )
        let encodedBody = try HTTPRequest.jsonBody(wireBody)
        var request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: path,
            method: .put,
            headers: [
                "Content-Type": "application/json",
                "Accept": "application/json",
            ],
            body: encodedBody,
            followRedirects: false
        )

        // An extension is a user action. Do not automatically replay it on rejection.
        request.handleCookies = false
        let response: HTTPResponse
        if mobileExtension.withLock({ $0 }) {
            response = try await client.execute(request, refreshOnUnauthorized: false)
        } else {
            response = try await executeTuition(request, refreshOnUnauthorized: false)
        }
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for tuition update result")
        }

        let errors = (dict["errors"] as? [Any])?.compactMap { $0 as? String } ?? []
        return TuitionExtensionUpdateResult(
            totalItems: JSONExtract.int(dict, keys: ["totalItems"]) ?? items.count,
            updatedCount: JSONExtract.int(dict, keys: ["updatedCount"]) ?? 0,
            message: JSONExtract.string(dict, keys: ["message"]) ?? "",
            errors: errors
        )
    }

    private func extensionPath(forStudentCode raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "--" else {
            throw TuitionEndpointError.emptyStudentCode
        }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: Self.pathSegmentAllowed) ?? trimmed
        return "/bff/v1/integrations/students/by-code/\(encoded)/tuition-extension"
    }

    public static func isAccessDenial(_ error: Error) -> Bool {
        switch error {
        case HTTPError.httpStatus(let code, _, _): code == 401 || code == 403
        case BFFDecodeError.serverRejected(let code, _): code == 401 || code == 403
        default: false
        }
    }
}
