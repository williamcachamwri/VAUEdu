import Foundation
import Testing
import VAUCore
import VAUNetworking
import VAUStorage

@Suite("LibraryEndpoints")
struct LibraryEndpointsTests {
    @Test func usesUnauthenticatedCatalogAndAuthenticatedNoRedirectRangePDFStreaming() async throws {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(accessToken: "oidc-access", refreshToken: "r1", expiresAt: Date().addingTimeInterval(600))
        )
        let publicMock = MockHTTPTransport()
        let mobileMock = MockHTTPTransport()
        let publicClient = HTTPClient(transport: publicMock)
        let mobileHTTP = HTTPClient(transport: mobileMock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: mobileHTTP))
        let endpoints = LibraryEndpoints(
            publicClient: publicClient,
            mobileClient: AuthenticatedHTTPClient(client: mobileHTTP, refreshCoordinator: coordinator)
        )

        await publicMock.enqueueJSON("""
        {
          "items": [
            {"id": "book-1", "title": "Khi dong luc hoc", "hasPdf": true, "pageCount": 120}
          ],
          "page": 1,
          "pageSize": 12,
          "totalCount": 1,
          "totalPages": 1
        }
        """)

        let page = try await endpoints.fetchBooks(page: 1, search: "Khi dong")
        #expect(page.items.count == 1)
        let publicReqs = await publicMock.requests()
        #expect(publicReqs[0].headers["Authorization"] == nil)
        #expect(publicReqs[0].url.query?.contains("pageSize=12") == true)
        #expect(publicReqs[0].url.query?.contains("onlyPublished=true") == true)

        await mobileMock.enqueueJSON("""
        {
          "success": true,
          "viewMode": "native",
          "sessionId": "read-sess-1",
          "fileUrl": "/api/mobile/books/book-1/file"
        }
        """)

        let session = try await endpoints.startReadSession(bookID: "book-1")
        #expect(session.isValidNativeSession)

        let fullPDF = Data("%PDF-1.4\nSample VAU PDF Payload!".utf8)
        let probeBytes = fullPDF.prefix(5)
        let restBytes = fullPDF.dropFirst(5)

        await mobileMock.enqueue(
            HTTPResponse(
                statusCode: 206,
                headers: [
                    "Content-Type": "application/pdf",
                    "Content-Range": "bytes 0-4/\(fullPDF.count)",
                ],
                body: Data(probeBytes)
            )
        )
        await mobileMock.enqueue(
            HTTPResponse(
                statusCode: 206,
                headers: [
                    "Content-Type": "application/pdf",
                    "Content-Range": "bytes 5-\(fullPDF.count - 1)/\(fullPDF.count)",
                ],
                body: Data(restBytes)
            )
        )

        let downloaded = try await endpoints.fetchPDFData(bookID: "book-1", session: session)
        #expect(downloaded == fullPDF)

        await mobileMock.enqueueJSON(#"{"source":"manual","items":[{"id":"c1","title":"Chuong 1","pageNumber":1}]}"#)
        let toc = try await endpoints.fetchTableOfContents(bookID: "book-1")
        #expect(toc.source == .manual)
        #expect(toc.items.count == 1)

        await mobileMock.enqueueJSON(#"{"success":true,"isUnique":true}"#)
        let isUnique = try await endpoints.endReadSession(bookID: "book-1", sessionID: "read-sess-1", durationSeconds: 180)
        #expect(isUnique == true)

        let mobileReqs = await mobileMock.requests()
        #expect(mobileReqs.allSatisfy { !$0.followRedirects })
        #expect(mobileReqs.allSatisfy { $0.headers["Authorization"] == "Bearer oidc-access" })
        #expect(mobileReqs[1].headers["Range"] == "bytes=0-4")

        await #expect(throws: LibraryEndpointError.invalidDuration(86_401)) {
            _ = try await endpoints.endReadSession(bookID: "book-1", sessionID: "read-sess-1", durationSeconds: 86_401)
        }
    }

    @Test func rejectsMismatchedFileUrlAndNonPDFMagicHeader() async throws {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(accessToken: "oidc-access", refreshToken: "r1", expiresAt: Date().addingTimeInterval(600))
        )
        let mobileMock = MockHTTPTransport()
        let mobileHTTP = HTTPClient(transport: mobileMock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: mobileHTTP))
        let endpoints = LibraryEndpoints(
            publicClient: HTTPClient(transport: MockHTTPTransport()),
            mobileClient: AuthenticatedHTTPClient(client: mobileHTTP, refreshCoordinator: coordinator)
        )

        await mobileMock.enqueueJSON("""
        {
          "success": true,
          "viewMode": "native",
          "sessionId": "sess-bad",
          "fileUrl": "https://evil.example/file.pdf"
        }
        """)

        await #expect(throws: LibraryEndpointError.invalidReadSession) {
            _ = try await endpoints.startReadSession(bookID: "book-1")
        }

        let validSession = LibraryReadSession(
            bookID: "book-1",
            sessionID: "sess-1",
            filePath: "/api/mobile/books/book-1/file"
        )
        await mobileMock.enqueue(
            HTTPResponse(
                statusCode: 206,
                headers: ["Content-Type": "application/pdf", "Content-Range": "bytes 0-4/20"],
                body: Data("<html>".utf8)
            )
        )
        await #expect(throws: LibraryEndpointError.invalidPDFPayload) {
            _ = try await endpoints.fetchPDFData(bookID: "book-1", session: validSession)
        }
    }
}
