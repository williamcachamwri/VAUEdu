import Foundation
import Testing
import VAUCore
import VAUNetworking
import VAUStorage

@Suite("HTTPClient")
struct HTTPClientTests {
    @Test func buildsRequestsWithHeadersQueryItemsAndFormBody() throws {
        let baseURL = try #require(URL(string: "https://portal.vau.edu.vn"))
        let request = try HTTPRequest.make(
            baseURL: baseURL,
            path: "/api/news",
            method: .get,
            queryItems: [
                URLQueryItem(name: "pageNumber", value: "1"),
                URLQueryItem(name: "filter", value: "hoc bong"),
            ],
            headers: ["Accept": "application/json"],
            followRedirects: false
        )

        #expect(request.url.absoluteString == "https://portal.vau.edu.vn/api/news?pageNumber=1&filter=hoc%20bong")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.followRedirects == false)

        let form = HTTPRequest.formURLEncodedBody([
            ("grant_type", "refresh_token"),
            ("token", "a+b/c=d&e"),
        ])
        #expect(String(data: form, encoding: .utf8) == "grant_type=refresh_token&token=a%2Bb%2Fc%3Dd%26e")
    }

    @Test func blocksRedirectsWhenFollowRedirectsIsDisabled() async throws {
        let mock = MockHTTPTransport()
        await mock.enqueue(
            HTTPResponse(
                statusCode: 302,
                headers: ["Location": "https://sso.vau.edu.vn/login"],
                body: Data()
            )
        )

        let client = HTTPClient(transport: mock)
        let request = HTTPRequest(
            url: try #require(URL(string: "https://dev-library.vau.edu.vn/api/mobile/books/1/file")),
            followRedirects: false
        )

        await #expect(
            throws: HTTPError.redirectBlocked(statusCode: 302, location: "https://sso.vau.edu.vn/login")
        ) {
            _ = try await client.execute(request)
        }
    }

    @Test func surfacesServerErrorMessageOnNon2xxResponses() async throws {
        let mock = MockHTTPTransport()
        await mock.enqueueJSON(#"{"message":"Forbidden access"}"#, statusCode: 403)

        let client = HTTPClient(transport: mock)
        let request = HTTPRequest(url: try #require(URL(string: "https://portal.vau.edu.vn/api/user/profile")))

        do {
            _ = try await client.execute(request)
            Issue.record("Expected HTTP 403 error")
        } catch let error as HTTPError {
            guard case let .httpStatus(code, message, _) = error else {
                Issue.record("Unexpected HTTPError case: \(error)")
                return
            }
            #expect(code == 403)
            #expect(message == "Forbidden access")
            #expect(error.localizedDescription == "HTTP 403: Forbidden access")
        }
    }

    @Test func authenticatedClientExtractsServerErrorMessageAndLocalizedDescriptions() async throws {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(accessToken: "valid-token", refreshToken: "r1", expiresAt: Date().addingTimeInterval(600))
        )
        let mock = MockHTTPTransport()
        await mock.enqueueJSON(#"{"title":"Resource not found"}"#, statusCode: 404)

        let http = HTTPClient(transport: mock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: http))
        let authed = AuthenticatedHTTPClient(client: http, refreshCoordinator: coordinator)
        let request = HTTPRequest(url: try #require(URL(string: "https://portal.vau.edu.vn/api/user/profile")))

        do {
            _ = try await authed.execute(request)
            Issue.record("Expected HTTP 404 error")
        } catch let error as HTTPError {
            guard case let .httpStatus(code, message, _) = error else {
                Issue.record("Unexpected HTTPError case: \(error)")
                return
            }
            #expect(code == 404)
            #expect(message == "Resource not found")
            #expect(error.localizedDescription == "HTTP 404: Resource not found")
        }

        let noMessage401 = HTTPError.httpStatus(code: 401, message: nil, body: Data())
        #expect(noMessage401.localizedDescription == "HTTP 401: Unauthorized")
        #expect(HTTPError.invalidURL("bad://url").localizedDescription == "Invalid URL: bad://url")
        #expect(HTTPError.invalidURL("").localizedDescription == "Invalid URL")
        #expect(HTTPError.transportError("Offline").localizedDescription == "Network error: Offline")
        #expect(HTTPError.nonHTTPResponse.localizedDescription == "Non-HTTP server response")
        #expect(
            HTTPError.redirectBlocked(statusCode: 302, location: "https://sso.vau.edu.vn").localizedDescription
                == "Blocked HTTP 302 redirect to https://sso.vau.edu.vn"
        )
        #expect(HTTPError.invalidResponse("Bad header").localizedDescription == "Invalid server response: Bad header")
    }
}
