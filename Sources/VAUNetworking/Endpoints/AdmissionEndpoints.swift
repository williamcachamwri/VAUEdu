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

        let response = try await client.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)

        if let direct = payload as? Bool {
            return direct
        }
        if let dict = payload as? [String: Any] {
            return JSONExtract.bool(
                dict,
                keys: ["isEligible", "eligible", "allowed", "canAccess", "hasAccess", "success"]
            ) ?? false
        }
        return false
    }
}
