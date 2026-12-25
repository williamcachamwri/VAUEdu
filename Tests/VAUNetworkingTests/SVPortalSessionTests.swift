import Foundation
import Testing
import VAUCore
@testable import VAUNetworking

@Suite("Student portal login")
struct SVPortalSessionTests {
    private let base = URL(string: "https://student.example")!

    private func store(_ headers: [String]) throws -> HTTPCookieStorage {
        let storage = try #require(URLSessionConfiguration.ephemeral.httpCookieStorage)
        for header in headers {
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": header], for: base)
            storage.setCookie(try #require(cookies.first))
        }
        return storage
    }

    private func moved(_ location: String) -> HTTPResponse {
        HTTPResponse(statusCode: 302, headers: ["location": location],
                     body: Data("<title>Object moved</title>Object moved to here.".utf8))
    }

    @Test(arguments: ["/dashboard.html", "https://student.example/dashboard.html"])
    func dashboardCompletesSession(location: String) async throws {
        let storage = try store(["ASP.NET_SessionId=session; Path=/", "SERVERID=node; Path=/"])
        let result = try await SVPortalSession.completeLogin(
            moved(location), baseURL: base, storage: storage
        ) { url in
            #expect(url.absoluteString == "https://student.example/dashboard.html")
            let ticket = try #require(HTTPCookie.cookies(
                withResponseHeaderFields: ["Set-Cookie": "ASC.AUTH=ticket; HttpOnly; Path=/"], for: url
            ).first)
            storage.setCookie(ticket)
            return HTTPResponse(statusCode: 200)
        }
        let header = try #require(result)
        #expect(header.contains("ASC.AUTH=ticket"))
        #expect(header.contains("ASP.NET_SessionId=session"))
        #expect(header.contains("SERVERID=node"))
    }

    @Test(arguments: ["/sinh-vien-dang-nhap.html", "//outside.example/dashboard.html",
                      "http://student.example/dashboard.html", "/unknown", ""])
    func rejectedRedirectNeverLeaksHTMLOrFollows(location: String) async throws {
        let storage = try store(["ASP.NET_SessionId=session; Path=/", "ASC.AUTH=ticket; Path=/"])
        do {
            _ = try await SVPortalSession.completeLogin(moved(location), baseURL: base, storage: storage) { _ in
                Issue.record("Unexpected redirect")
                return HTTPResponse(statusCode: 200)
            }
            Issue.record("Unexpected login success or retry")
        } catch {
            #expect(!error.localizedDescription.contains("Object moved"))
        }
    }

    @Test func dashboardCannotRedirectAgain() async throws {
        let storage = try store(["ASP.NET_SessionId=session; Path=/", "ASC.AUTH=ticket; Path=/"])
        await #expect(throws: AuthError.self) {
            try await SVPortalSession.completeLogin(moved("/dashboard.html"), baseURL: base, storage: storage) { _ in
                moved("/sinh-vien-dang-nhap.html")
            }
        }
    }

    @Test func directSuccessRequiresBothUsableCookies() async throws {
        let storage = try store(["ASP.NET_SessionId=session; Path=/", "ASC.AUTH=ticket; Path=/"])
        let result = try await SVPortalSession.completeLogin(
            HTTPResponse(statusCode: 200), baseURL: base, storage: storage
        ) { _ in
            Issue.record("Direct response should not request the dashboard")
            return HTTPResponse(statusCode: 200)
        }
        #expect(result?.contains("ASC.AUTH=ticket") == true)
        #expect(!SVPortalSession.isReusable("ASC.AUTH=deleted; ASP.NET_SessionId=session"))
        #expect(!SVPortalSession.isReusable("ASC.AUTH=ticket"))
    }

    @Test func dashboardWithoutTicketFails() async throws {
        let storage = try store(["ASP.NET_SessionId=session; Path=/", "ASC.AUTH=wrong; Path=/other"])
        await #expect(throws: AuthError.self) {
            try await SVPortalSession.completeLogin(moved("/dashboard.html"), baseURL: base, storage: storage) { _ in
                HTTPResponse(statusCode: 200)
            }
        }
    }

    @Test func loginFormIsNotAnAuthenticatedDashboard() async throws {
        let storage = try store(["ASP.NET_SessionId=session; Path=/", "ASC.AUTH=ticket; Path=/"])
        let form = #"<form id="form-login"><input name="UserName"></form>"#
        await #expect(throws: AuthError.self) {
            try await SVPortalSession.completeLogin(moved("/dashboard.html"), baseURL: base, storage: storage) { _ in
                HTTPResponse(statusCode: 200, body: Data(form.utf8))
            }
        }
    }

    @Test func formLabelAloneDoesNotTriggerResubmission() async throws {
        let storage = try store(["ASP.NET_SessionId=session; Path=/"])
        let response = HTTPResponse(statusCode: 200, body: Data("<label>Mã xác thực</label>".utf8))
        await #expect(throws: AuthError.self) {
            try await SVPortalSession.completeLogin(response, baseURL: base, storage: storage) { _ in
                Issue.record("Unexpected redirect")
                return HTTPResponse(statusCode: 200)
            }
        }
    }
}
