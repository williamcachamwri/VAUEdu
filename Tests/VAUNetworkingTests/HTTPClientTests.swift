import Foundation
import Testing
import VAUNetworking

@Suite("HTTPClient")
struct HTTPClientTests {
    @Test func buildsRequestsWithHeadersQueryItemsAndFormBody() throws {
        let baseURL = try #require(URL(string: "https://bff.vau.edu.vn"))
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

        #expect(request.url.absoluteString == "https://bff.vau.edu.vn/api/news?pageNumber=1&filter=hoc%20bong")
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
        let request = HTTPRequest(url: try #require(URL(string: "https://bff.vau.edu.vn/api/user/profile")))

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
        }
    }
}
