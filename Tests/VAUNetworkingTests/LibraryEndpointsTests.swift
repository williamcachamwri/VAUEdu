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

    @Test func decodesLiveLibraryBareArrayAndPaginatedCatalogPayloads() async throws {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        let publicMock = MockHTTPTransport()
        let mobileHTTP = HTTPClient(transport: MockHTTPTransport())
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: mobileHTTP))
        let endpoints = LibraryEndpoints(
            publicClient: HTTPClient(transport: publicMock),
            mobileClient: AuthenticatedHTTPClient(client: mobileHTTP, refreshCoordinator: coordinator)
        )

        // Bare array response shape observed on dev-library.vau.edu.vn/api/books?pageSize=2&onlyPublished=true.
        await publicMock.enqueueJSON("""
        [
          {
            "id": "f6fec4ed-f709-4353-b9a8-3088b63a7d61",
            "title": "Giáo trình tổng quan khách sạn",
            "author": "Ts. Vũ Thị Thu Huyền (c.b), Ts. Trần Thị Tuyết (c.b)",
            "isbn": null,
            "coverUrl": "/uploads/books/covers/1797579819050-09229d4449b2e7e1.jpg",
            "coverUrls": ["/uploads/books/covers/1797579819050-09229d4449b2e7e1.jpg"],
            "hasPdf": true,
            "description": null,
            "location": "Kho Mượn - Tầng 2",
            "publicationYear": 2026,
            "publisher": "Kinh Tế - Tài chính",
            "physicalDescription": "348 trang"
          }
        ]
        """)

        let barePage = try await endpoints.fetchBooks(page: 1, pageSize: 2)
        #expect(barePage.items.count == 1)
        #expect(barePage.totalCount == 1)
        #expect(barePage.totalPages == 1)
        let firstBook = barePage.items[0]
        #expect(firstBook.id == "f6fec4ed-f709-4353-b9a8-3088b63a7d61")
        #expect(firstBook.title == "Giáo trình tổng quan khách sạn")
        #expect(firstBook.publicationYear == 2026)
        #expect(firstBook.publisher == "Kinh Tế - Tài chính")
        #expect(firstBook.location == "Kho Mượn - Tầng 2")
        #expect(firstBook.hasPDF == true)
        #expect(firstBook.pageCount == 348)
        #expect(firstBook.description == "348 trang")
        #expect(
            firstBook.coverURL?.absoluteString
                == "https://dev-library.vau.edu.vn/uploads/books/covers/1797579819050-09229d4449b2e7e1.jpg"
        )

        // Paginated object response shape observed on dev-library.vau.edu.vn/api/books?page=1&pageSize=2&onlyPublished=true.
        await publicMock.enqueueJSON("""
        {
          "items": [
            {
              "id": "54f7764d-e534-4cfd-83c4-b0a2fe6efa20",
              "title": "Giáo trình ngữ pháp tiếng Hán hiện đại",
              "author": "Kaixin, Tô Cẩm Duy chủ biên",
              "coverUrl": null,
              "coverUrls": ["/uploads/books/covers/1797499207106-07945e2b14cf6990.png"],
              "hasPdf": true,
              "publicationYear": 2020,
              "publisher": "Hồng Đức",
              "physicalDescription": "324 trang"
            }
          ],
          "totalCount": 714,
          "page": 1,
          "pageSize": 2,
          "totalPages": 357
        }
        """)

        let paginated = try await endpoints.fetchBooks(page: 1, pageSize: 2)
        #expect(paginated.items.count == 1)
        #expect(paginated.totalCount == 714)
        #expect(paginated.totalPages == 357)
        #expect(paginated.hasNextPage == true)
        #expect(paginated.items[0].pageCount == 324)
        #expect(
            paginated.items[0].coverURL?.absoluteString
                == "https://dev-library.vau.edu.vn/uploads/books/covers/1797499207106-07945e2b14cf6990.png"
        )

        let requests = await publicMock.requests()
        #expect(requests.count == 2)
        #expect(requests.allSatisfy { $0.url.host == "dev-library.vau.edu.vn" })
        #expect(requests.allSatisfy { $0.url.path == "/api/books" })
    }
}
