import Foundation
import Testing
import VAUCore
import VAUNetworking
import VAUStorage

@Suite("NewsEndpoints")
struct NewsEndpointsTests {
    @Test func omitsBlankOptionalFiltersAndDecodesNewsPageDetailAndCategories() async throws {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        try vault.saveTokens(
            TokenBundle(accessToken: "token", refreshToken: "r1", expiresAt: Date().addingTimeInterval(600))
        )
        let mock = MockHTTPTransport()
        let http = HTTPClient(transport: mock)
        let coordinator = TokenRefreshCoordinator(sessionVault: vault, oidcEndpoints: OIDCEndpoints(client: http))
        let endpoints = NewsEndpoints(client: AuthenticatedHTTPClient(client: http, refreshCoordinator: coordinator))

        await mock.enqueueJSON("""
        {
          "data": {
            "items": [
              {"id": "n1", "title": "Thong bao hoc bong", "publishedAt": "22/12/2026", "categoryId": "hoc-bong"}
            ],
            "pageNumber": 1,
            "pageSize": 10,
            "totalItems": 1,
            "totalPages": 1
          }
        }
        """)

        let page = try await endpoints.fetchNewsPage(pageNumber: 1, pageSize: 10, categoryID: nil, search: "   ")
        #expect(page.items.count == 1)
        #expect(page.hasNextPage == false)

        await mock.enqueueJSON("""
        {
          "data": {
            "id": "n1",
            "title": "Thong bao hoc bong",
            "content": "<p>Noi dung <b>chi tiet</b></p>",
            "createdAt": "2026-12-22T09:00:00+07:00",
            "attachments": [
              {"id": "a1", "fileName": "guide.pdf", "fileUrl": "/files/guide.pdf", "fileSize": 1024}
            ]
          }
        }
        """)

        let detail = try await endpoints.fetchNewsDetail(articleID: "n1")
        #expect(detail.plainTextContent == "Noi dung chi tiet")
        #expect(detail.attachments.count == 1)
        #expect(detail.attachments[0].fileURL.absoluteString == "https://portal.vau.edu.vn/files/guide.pdf")

        let requests = await mock.requests()
        #expect(requests[0].url.query == "pageNumber=1&pageSize=10")
        #expect(requests[1].url.path == "/api/news/n1")
    }
}
