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
        #expect(requests[0].url.host == "portal.vau.edu.vn")
        #expect(requests[0].url.query == "pageNumber=1&pageSize=10")
        #expect(requests[1].url.host == "portal.vau.edu.vn")
        #expect(requests[1].url.path == "/api/news/n1")
    }

    @Test func decodesLivePortalNewsCategoriesListDetailMediaAttachmentsAndHTMLEntities() async throws {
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
          "success": true,
          "message": "Thao tác thành công",
          "data": [
            {"id": 6, "name": "Thông báo", "cssClass": null, "displayOrder": 1, "parentId": null},
            {"id": 2, "name": "Biểu mẫu", "cssClass": null, "displayOrder": 5, "parentId": null},
            {"id": 2012, "name": "Quy định", "cssClass": null, "displayOrder": 6, "parentId": null}
          ]
        }
        """)
        let categories = try await endpoints.fetchCategories()
        #expect(categories.count == 3)
        #expect(categories[0].id == "6")
        #expect(categories[0].localizationKey == "news.cat_thong_bao")
        #expect(categories[1].id == "2")
        #expect(categories[1].localizationKey == "news.cat_bieu_mau")
        #expect(categories[2].fallbackTitle == "Quy định")

        await mock.enqueueJSON("""
        {
          "success": true,
          "message": "Thao tác thành công",
          "data": [
            {
              "totalCount": 41,
              "id": 12602,
              "title": "BIÊN BẢN BẦU BAN CÁN SỰ LỚP",
              "alias": "bien-ban-bau-ban-can-su-lop",
              "description": "Biểu mẫu &amp; hướng dẫn bầu BCS lớp",
              "content": null,
              "thumbnail": "Media/2_SVVAA/FolderFunc/202607/thumb.jpg",
              "displayDate": "2026-07-16T16:34:42.08",
              "createdDate": "2026-07-16T16:34:42.127",
              "categoryId": 2,
              "categoryName": "Biểu mẫu",
              "hasAttachment": true
            },
            {
              "totalCount": 41,
              "id": 13756,
              "title": "Thông báo học bổng STEM",
              "alias": "thong-bao-hoc-bong-stem",
              "description": null,
              "content": "<p>Ph&ograve;ng TS&amp;CTSV th&ocirc;ng b&aacute;o:&nbsp;học vi&ecirc;n ng&agrave;nh Kỹ thuật &lt;2026&gt; &#39;VAU&#39; &#x1ED9;p</p>",
              "thumbnail": null,
              "displayDate": "2026-12-16T00:00:00",
              "createdDate": "2026-12-16T12:35:23.01",
              "categoryId": 6,
              "categoryName": "Thông báo",
              "hasAttachment": true
            }
          ]
        }
        """)
        let page = try await endpoints.fetchNewsPage(pageNumber: 1, pageSize: 3, categoryID: "2")
        #expect(page.items.count == 2)
        #expect(page.totalItems == 41)
        #expect(page.totalPages == 14)
        #expect(page.hasNextPage == true)
        #expect(page.items[0].id == "12602")
        #expect(page.items[0].slug == "bien-ban-bau-ban-can-su-lop")
        #expect(page.items[0].excerpt == "Biểu mẫu & hướng dẫn bầu BCS lớp")
        #expect(page.items[0].thumbnailURL?.absoluteString == "https://media.vaa.edu.vn/Media/2_SVVAA/FolderFunc/202607/thumb.jpg")
        #expect(page.items[1].excerpt == "Phòng TS&CTSV thông báo: học viên ngành Kỹ thuật <2026> 'VAU' ộp")

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600)!
        #expect(calendar.component(.year, from: page.items[0].publishedAt) == 2026)
        #expect(calendar.component(.month, from: page.items[0].publishedAt) == 7)
        #expect(calendar.component(.day, from: page.items[0].publishedAt) == 16)
        #expect(calendar.component(.hour, from: page.items[0].publishedAt) == 16)

        await mock.enqueueJSON("""
        {
          "success": true,
          "message": "Thao tác thành công",
          "data": {
            "id": 12602,
            "title": "BIÊN BẢN BẦU BAN CÁN SỰ LỚP",
            "alias": "bien-ban-bau-ban-can-su-lop",
            "description": null,
            "content": "<p>Ph&ograve;ng &Eacute;t &amp; &quot;VAU&quot; &uacute;ng &iacute;t &yacute; &atilde; &egrave; &igrave; &ugrave; &oacute;</p>",
            "displayDate": "2026-07-16T16:34:42.08",
            "createdDate": "2026-07-16T16:34:42.127",
            "categoryId": 2,
            "categoryName": "Biểu mẫu",
            "attachments": [
              {
                "id": 111976,
                "fileName": "Biên bản bầu BCS lớp.docx",
                "fileType": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                "fileSize": 19113,
                "newFileName": "Media/2_SVVAA/FolderFunc/202607/Documents/bien-ban-bau-bcs-lop-20260716043421-e.docx"
              }
            ],
            "relatedNews": [
              {
                "totalCount": 40,
                "id": 11513,
                "title": "Đơn đăng ký xét tốt nghiệp",
                "alias": "don-dang-ky-xet-tot-nghiep",
                "displayDate": "2026-03-16T00:00:00",
                "categoryId": 2,
                "categoryName": "Biểu mẫu"
              }
            ]
          }
        }
        """)
        let detail = try await endpoints.fetchNewsDetail(articleID: "12602")
        #expect(detail.id == "12602")
        #expect(detail.plainTextContent == "Phòng Ét & \"VAU\" úng ít ý ã è ì ù ó")
        #expect(detail.attachments.count == 1)
        #expect(detail.attachments[0].id == "111976")
        #expect(detail.attachments[0].fileName == "Biên bản bầu BCS lớp.docx")
        #expect(detail.attachments[0].fileSizeBytes == 19_113)
        #expect(
            detail.attachments[0].mimeType
                == "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        )
        #expect(
            detail.attachments[0].fileURL.absoluteString
                == "https://media.vaa.edu.vn/Media/2_SVVAA/FolderFunc/202607/Documents/bien-ban-bau-bcs-lop-20260716043421-e.docx"
        )
        #expect(detail.relatedArticles.count == 1)
        #expect(detail.relatedArticles[0].slug == "don-dang-ky-xet-tot-nghiep")

        let requests = await mock.requests()
        #expect(requests.count == 3)
        #expect(requests.allSatisfy { $0.url.host == "portal.vau.edu.vn" })
        #expect(requests[0].url.path == "/api/news/category")
        #expect(requests[1].url.path == "/api/news")
        #expect(requests[2].url.path == "/api/news/12602")
    }

    @Test func fallsBackToPublicClientWhenUnauthenticated() async throws {
        let emptyVault = SessionVault(backend: MemoryKeychainBackend())
        let authMock = MockHTTPTransport()
        let publicMock = MockHTTPTransport()
        let authHTTP = HTTPClient(transport: authMock)
        let publicHTTP = HTTPClient(transport: publicMock)
        let coordinator = TokenRefreshCoordinator(sessionVault: emptyVault, oidcEndpoints: OIDCEndpoints(client: authHTTP))
        let endpoints = NewsEndpoints(
            client: AuthenticatedHTTPClient(client: authHTTP, refreshCoordinator: coordinator),
            publicClient: publicHTTP
        )

        await publicMock.enqueueJSON("""
        {
          "success": true,
          "data": [
            {"totalCount": 5, "id": 100, "title": "Public notice", "displayDate": "2026-12-20T08:00:00"}
          ]
        }
        """)

        let page = try await endpoints.fetchNewsPage(pageNumber: 1, pageSize: 5)
        #expect(page.items.count == 1)
        #expect(page.totalItems == 5)
        #expect((await authMock.requests()).isEmpty)
        let publicReqs = await publicMock.requests()
        #expect(publicReqs.count == 1)
        #expect(publicReqs[0].url.host == "portal.vau.edu.vn")
        #expect(publicReqs[0].headers["Authorization"] == nil)
    }
}
