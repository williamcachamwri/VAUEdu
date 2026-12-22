import Foundation
import VAUCore

public struct AdmissionEndpoints: Sendable {
    public let environment: AppEnvironment
    public let client: AuthenticatedHTTPClient

    public init(
        environment: AppEnvironment = .production,
        client: AuthenticatedHTTPClient
    ) {
        self.environment = environment
        self.client = client
    }

    public func verifyEligibility(encryptedStudentCode: String) async throws -> Bool {
        let trimmed = encryptedStudentCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw HTTPError.invalidURL("Encrypted student code must not be empty")
        }

        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/student/admission",
            queryItems: [URLQueryItem(name: "code", value: trimmed)],
            headers: ["Accept": "application/json"]
        )

        let response: HTTPResponse
        do {
            response = try await client.execute(request)
        } catch let HTTPError.httpStatus(code, _, _) where code == 404 || code == 409 {
            // Backend returns 409 Admission.ProfileCodeConflict for non-freshman student codes
            // (not matching TT26%D%) and 404 Admission.StudentNotFound when no onboarding profile exists.
            return false
        }

        let payload: Any
        do {
            (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        } catch BFFDecodeError.serverRejected {
            return false
        } catch BFFDecodeError.missingDataField {
            return false
        }

        if let direct = payload as? Bool {
            return direct
        }
        if let dict = payload as? [String: Any] {
            if let explicit = JSONExtract.bool(
                dict,
                keys: ["isEligible", "eligible", "allowed", "canAccess", "hasAccess", "success"]
            ) {
                return explicit
            }
            // HTTP 200 with a populated student admission profile object confirms eligibility.
            return !dict.isEmpty
        }
        return false
    }
}
