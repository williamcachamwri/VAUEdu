import Foundation
import Testing
import VAUCore
import VAUNetworking

@Suite("SupportPortalEndpoints")
struct SupportPortalEndpointsTests {
    @Test func parsesLiveSupportTicketsCommentsHistoryAndUpgradesHTTPImageURLs() async throws {
        let mock = MockHTTPTransport()
        let endpoints = NativePortalEndpoints(
            client: HTTPClient(transport: mock),
            cookieProvider: { _, _ in "__Secure-authjs.session-token=mock-session" }
        )

        await mock.enqueueJSON("""
        [
          {
            "id": "ticket-uuid-1",
            "ticketNumber": 2711,
            "tagId": "tag-uuid-1",
            "departmentId": "dept-uuid-1",
            "title": "LMS Mobile Connection Issue",
            "description": "Cannot connect via mobile client.",
            "images": [
              "http://support.vau.edu.vn/uploads/tickets/shot-1.png"
            ],
            "status": "RESOLVED",
            "priority": "HIGH",
            "createdAt": "2026-10-20T09:21:07.235Z",
            "updatedAt": "2026-10-20T09:57:16.797Z",
            "tag": {
              "id": "tag-uuid-1",
              "name": "[SOFTWARE] Bug Report",
              "color": "#3B82F6",
              "departmentId": "dept-uuid-1",
              "isActive": true
            },
            "department": {
              "id": "dept-uuid-1",
              "name": "Digital R&D Center"
            }
          }
        ]
        """)

        let list = try await endpoints.fetchMySupportTickets()
        #expect(list.count == 1)
        #expect(list[0].code == "#2711")
        #expect(list[0].ticketNumber == 2711)
        #expect(list[0].tagID == "tag-uuid-1")
        #expect(list[0].tagName == "[SOFTWARE] Bug Report")
        #expect(list[0].departmentName == "Digital R&D Center")
        #expect(list[0].priority == "HIGH")
        #expect(list[0].imageURLs.first?.absoluteString == "https://support.vau.edu.vn/uploads/tickets/shot-1.png")

        let reqs = await mock.requests()
        #expect(reqs.first?.url.path == "/api/my-tickets")
    }

    @Test func parsesTicketDetailCommentsHistoryAndCreatesWithTagIDSchema() async throws {
        let mock = MockHTTPTransport()
        let endpoints = NativePortalEndpoints(
            client: HTTPClient(transport: mock),
            cookieProvider: { _, _ in "__Secure-authjs.session-token=mock-session" }
        )

        await mock.setHandler { req in
            switch (req.method, req.url.path) {
            case (.get, "/api/tickets/t-1"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "id": "t-1",
                      "ticketNumber": 2495,
                      "title": "Domain Email Support",
                      "description": "Verification issue",
                      "status": "PENDING",
                      "priority": "NORMAL",
                      "images": [],
                      "ticketHistory": [
                        {
                          "id": "h-1",
                          "oldStatus": null,
                          "newStatus": "PENDING",
                          "notes": "Initial submission",
                          "createdAt": "2026-10-05T03:32:43.619Z",
                          "user": { "fullName": "Student A" }
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.get, "/api/tickets/t-1/comments"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    [
                      {
                        "id": "c-1",
                        "comment": "Please sign in via web portal.",
                        "images": ["/uploads/tickets/reply.png"],
                        "isInternal": false,
                        "createdAt": "2026-10-20T09:57:13.703Z",
                        "user": {
                          "fullName": "Support Staff",
                          "role": "SUPERADMIN",
                          "department": { "name": "IT Support" }
                        }
                      }
                    ]
                    """.utf8)
                )
            case (.patch, "/api/notifications/read"):
                return HTTPResponse(statusCode: 200, body: Data("{}".utf8))
            case (.post, "/api/tickets"):
                let bodyObj = try #require(
                    try JSONSerialization.jsonObject(with: req.body ?? Data()) as? [String: Any]
                )
                #expect(bodyObj["tagId"] as? String == "tag-99")
                #expect(bodyObj["priority"] as? String == "URGENT")
                return HTTPResponse(
                    statusCode: 201,
                    body: Data("""
                    {
                      "id": "t-new",
                      "ticketNumber": 3001,
                      "title": "Need Help",
                      "status": "PENDING",
                      "priority": "URGENT",
                      "tagId": "tag-99"
                    }
                    """.utf8)
                )
            default:
                return HTTPResponse(statusCode: 404, body: Data())
            }
        }

        let detail = try await endpoints.fetchSupportTicketDetail(id: "t-1")
        #expect(detail.code == "#2495")
        #expect(detail.canEditOrDelete == true)
        #expect(detail.history.count == 1)
        #expect(detail.messages.count == 1)
        #expect(detail.messages[0].isStaff == true)
        #expect(detail.messages[0].content == "Please sign in via web portal.")
        #expect(detail.messages[0].imageURLs.first?.absoluteString == "https://support.vau.edu.vn/uploads/tickets/reply.png")

        let created = try await endpoints.createSupportTicket(
            title: "Need Help",
            description: "Details",
            tagID: "tag-99",
            priority: .urgent,
            imageURLs: []
        )
        #expect(created.code == "#3001")
    }

    @Test func parsesHelpCategoriesAndArticlePDFs() async throws {
        let mock = MockHTTPTransport()
        let endpoints = NativePortalEndpoints(client: HTTPClient(transport: mock))

        await mock.enqueueJSON("""
        {
          "categories": [
            {
              "id": "cat-1",
              "name": "Portal sinh viên",
              "slug": "portal-sinh-vien",
              "_count": { "articles": 1 },
              "articles": [
                {
                  "id": "art-1",
                  "title": "Hướng dẫn sử dụng portal sinh viên",
                  "slug": "huong-dan-su-dung-portal-sinh-vien",
                  "locked": false
                }
              ],
              "upcomingFeatures": []
            }
          ],
          "searchResults": []
        }
        """)

        let (cats, _) = await endpoints.fetchSupportHelpCategories()
        #expect(cats.count == 1)
        #expect(cats[0].articles.first?.slug == "huong-dan-su-dung-portal-sinh-vien")

        await mock.enqueueJSON("""
        {
          "id": "art-1",
          "title": "Hướng dẫn sử dụng portal sinh viên",
          "slug": "huong-dan-su-dung-portal-sinh-vien",
          "content": "Hướng dẫn chi tiết.",
          "files": ["/uploads/help/guide.pdf"],
          "category": { "name": "Portal sinh viên", "slug": "portal-sinh-vien" }
        }
        """)

        let art = try await endpoints.fetchSupportHelpArticle(
            slug: "huong-dan-su-dung-portal-sinh-vien",
            categorySlug: "portal-sinh-vien"
        )
        #expect(art.fileURLs.first?.absoluteString == "https://support.vau.edu.vn/uploads/help/guide.pdf")
    }
}
