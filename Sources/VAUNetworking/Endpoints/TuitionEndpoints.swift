import Foundation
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

    public let environment: AppEnvironment
    public let client: AuthenticatedHTTPClient

    public init(
        environment: AppEnvironment = .production,
        client: AuthenticatedHTTPClient
    ) {
        self.environment = environment
        self.client = client
    }

    public func fetchOverview(
        studentCode: String,
        semesterID: Int
    ) async throws -> TuitionOverview {
        let path = try extensionPath(forStudentCode: studentCode)
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: path,
            queryItems: [URLQueryItem(name: "semesterId", value: "\(semesterID)")],
            headers: ["Accept": "application/json"]
        )

        let response = try await client.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for tuition overview")
        }

        let sectionObjects = JSONExtract.objectArray(dict, keys: ["courseSections", "items"]) ?? []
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
            studentCode: JSONExtract.string(dict, keys: ["studentCode"]) ?? studentCode.trimmingCharacters(in: .whitespacesAndNewlines),
            externalTermID: JSONExtract.int(dict, keys: ["externalTermId"]) ?? semesterID,
            semesterID: JSONExtract.string(dict, keys: ["semesterId"]) ?? "\(semesterID)",
            semesterName: JSONExtract.string(dict, keys: ["semesterName"]) ?? "",
            hasTuitionExtension: JSONExtract.bool(dict, keys: ["hasTuitionExtension"]) ?? sections.contains(where: \.hasTuitionExtension),
            totalCourseSections: JSONExtract.int(dict, keys: ["totalCourseSections"]) ?? sections.count,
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
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: path,
            method: .put,
            headers: [
                "Content-Type": "application/json",
                "Accept": "application/json",
            ],
            body: encodedBody
        )

        let response = try await client.execute(request)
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
        guard !trimmed.isEmpty else {
            throw TuitionEndpointError.emptyStudentCode
        }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: Self.pathSegmentAllowed) ?? trimmed
        return "/bff/v1/integrations/students/by-code/\(encoded)/tuition-extension"
    }
}
