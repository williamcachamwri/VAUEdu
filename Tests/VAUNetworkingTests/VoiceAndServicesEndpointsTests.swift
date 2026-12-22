import Foundation
import Testing
import VAUCore
import VAUNetworking

@Suite("VoiceAndServicesEndpoints")
struct VoiceAndServicesEndpointsTests {
    @Test func voiceExtractsInlineImagesHandlesSevenReactionsUploadsAndSubmits() async throws {
        let mock = MockHTTPTransport()
        let endpoints = NativePortalEndpoints(
            client: HTTPClient(transport: mock),
            cookieProvider: { _, _ in "voice_session=mock-cookie" }
        )

        await mock.setHandler { req in
            switch (req.method, req.url.path) {
            case (.get, "/api/feedback/forum"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "items": [
                        {
                          "id": "post-1",
                          "authorLabel": "Sinh viên ẩn danh",
                          "content": "<p>Đèn hành lang khu B bị hỏng</p><img src=\\"/uploads/feedback/img1.jpg\\" alt=\\"\\" />",
                          "createdAt": "2026-12-20T09:00:00.000Z",
                          "departmentNames": ["Phòng Quản trị"],
                          "topicNames": ["Cơ sở vật chất"],
                          "replyCount": 1,
                          "reactionCounts": { "LIKE": 4, "LOVE": 2, "WOW": 1 },
                          "myReaction": "LOVE",
                          "slaTone": "green",
                          "slaLabel": "Đã phản hồi",
                          "replies": [
                            {
                              "id": "rep-1",
                              "authorLabel": "Phòng Quản trị",
                              "source": "DEPARTMENT",
                              "content": "<p>Đã thay bóng đèn mới</p><img src=\\"/uploads/feedback/fixed.jpg\\" />",
                              "createdAt": "2026-12-21T08:00:00.000Z"
                            }
                          ]
                        }
                      ],
                      "pagination": { "page": 1, "totalPages": 1, "total": 1 }
                    }
                    """.utf8)
                )
            case (.post, "/api/feedback/forum/post-1/reactions"):
                let obj = try #require(try JSONSerialization.jsonObject(with: req.body ?? Data()) as? [String: Any])
                #expect(obj["type"] as? String == "CARE")
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "reactionCounts": { "LIKE": 4, "LOVE": 1, "WOW": 1, "CARE": 1 },
                      "myReaction": "CARE"
                    }
                    """.utf8)
                )
            case (.post, "/api/upload/feedback"):
                let contentType = req.headers["Content-Type"] ?? ""
                #expect(contentType.contains("multipart/form-data"))
                return HTTPResponse(
                    statusCode: 200,
                    body: Data(#"{"url":"/uploads/feedback/new-photo.jpg"}"#.utf8)
                )
            case (.post, "/api/feedback"):
                let obj = try #require(try JSONSerialization.jsonObject(with: req.body ?? Data()) as? [String: Any])
                let content = try #require(obj["content"] as? String)
                #expect(content.contains("Góp ý bãi giữ xe"))
                #expect(content.contains(#"<img src="/uploads/feedback/new-photo.jpg" alt="" />"#))
                return HTTPResponse(statusCode: 201, body: Data(#"{"id":"post-2"}"#.utf8))
            default:
                return HTTPResponse(statusCode: 404, body: Data())
            }
        }

        let page = try await endpoints.fetchVoiceForumPage(page: 1, topicID: "topic-1")
        #expect(page.items.count == 1)
        let post = try #require(page.items.first)
        #expect(post.imageURLs.map(\.absoluteString) == ["https://voice.vau.edu.vn/uploads/feedback/img1.jpg"])
        #expect(post.reactionCounts["LIKE"] == 4)
        #expect(post.reactionCounts["LOVE"] == 2)
        #expect(post.totalReactions == 7)
        #expect(post.myReaction == "LOVE")
        #expect(post.replies.first?.imageURLs.map(\.absoluteString) == ["https://voice.vau.edu.vn/uploads/feedback/fixed.jpg"])

        let reactionResult = try await endpoints.toggleVoiceReaction(postID: "post-1", type: "CARE")
        #expect(reactionResult.myReaction == "CARE")
        #expect(reactionResult.total == 7)
        #expect(reactionResult.counts["CARE"] == 1)

        let uploaded = try await endpoints.uploadVoiceFeedbackImage(
            data: Data([0xFF, 0xD8, 0xFF]),
            filename: "photo.jpg",
            mimeType: "image/jpeg"
        )
        #expect(uploaded.absoluteString == "https://voice.vau.edu.vn/uploads/feedback/new-photo.jpg")

        try await endpoints.submitVoiceFeedback(
            content: "Góp ý bãi giữ xe",
            departmentIDs: ["dept-1"],
            topicIDs: ["topic-1"],
            imageURLs: [uploaded]
        )
    }

    @Test func studentServicesDecodesNestedSchemaPrefillLockersAndInjectsXSRFHeader() async throws {
        let mock = MockHTTPTransport()
        let endpoints = NativePortalEndpoints(
            client: HTTPClient(transport: mock),
            cookieProvider: { _, _ in "vaa_psp_session=mock-session; XSRF-TOKEN=csrf-secret-123" }
        )

        await mock.setHandler { req in
            switch (req.method, req.url.path) {
            case (.get, "/api/public/service-catalog/services/xac-nhan-sinh-vien/form-schema"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": {
                        "canSubmit": true,
                        "requestFormRequired": true,
                        "guide": { "vi": "<p>Nộp đơn trực tuyến và nhận kết quả sau 2 ngày.</p>" },
                        "form": {
                          "fields": [
                            {
                              "name": "quantity",
                              "type": "integer",
                              "label": { "vi": "Số lượng bản sao", "en": "Copies" },
                              "required": true,
                              "min": 1,
                              "max": 5
                            }
                          ]
                        },
                        "delivery": {
                          "default": "locker",
                          "field": "deliveryMethod",
                          "lockerSelection": true,
                          "options": [
                            { "code": "in_person", "label": { "vi": "Nhận trực tiếp" } },
                            { "code": "locker", "label": { "vi": "Nhận tại tủ giấy tờ Khoa" } }
                          ]
                        },
                        "submission": {
                          "requestFiles": { "enabled": true, "required": true, "maxCount": 3 },
                          "identityProofFiles": { "enabled": true, "required": false, "maxCount": 2 }
                        }
                      }
                    }
                    """.utf8)
                )
            case (.get, "/api/public/student-profile/me"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": {
                        "studentProfile": {
                          "fullName": "Nguyễn Văn Mẫu",
                          "studentCode": "2200000001",
                          "email": "sample@vau.edu.vn",
                          "phoneNumber": "0900000001",
                          "className": "26IT001",
                          "facultyName": "Khoa Công nghệ thông tin"
                        }
                      }
                    }
                    """.utf8)
                )
            case (.get, "/api/public/document-lockers"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data("""
                    {
                      "data": [
                        {
                          "id": "lock-1",
                          "code": "T1-CNTT",
                          "name": "Tủ giấy tờ Khu F",
                          "pickupSchedule": "Thứ 2 - Thứ 6 (08:00 - 16:30)",
                          "instructions": "Xuất trình thẻ sinh viên khi nhận.",
                          "faculties": [{ "facultyName": "Khoa Công nghệ thông tin" }]
                        }
                      ]
                    }
                    """.utf8)
                )
            case (.post, "/api/files"):
                #expect(req.headers["X-XSRF-TOKEN"] == "csrf-secret-123")
                return HTTPResponse(statusCode: 200, body: Data(#"{"data":{"id":"file-uuid-1"}}"#.utf8))
            case (.post, "/api/public/service-requests"):
                #expect(req.headers["X-XSRF-TOKEN"] == "csrf-secret-123")
                let obj = try #require(try JSONSerialization.jsonObject(with: req.body ?? Data()) as? [String: Any])
                #expect(obj["serviceCode"] as? String == "XNSV")
                #expect(obj["requestFileIds"] as? [String] == ["file-uuid-1"])
                return HTTPResponse(
                    statusCode: 201,
                    body: Data(#"{"data":{"id":"req-1","requestCode":"DV-2026-001","serviceCode":"XNSV","serviceName":"Xác nhận sinh viên","statusCode":"SUBMITTED"}}"#.utf8)
                )
            case (.get, "/api/public/my-applications/DV-2026-001"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data(#"{"data":{"id":"req-1","requestCode":"DV-2026-001","serviceName":"Xác nhận sinh viên","statusCode":"SUBMITTED","feeAmount":20000,"paymentRequired":true}}"#.utf8)
                )
            case (.get, "/api/public/service-requests/DV-2026-001/messages"):
                return HTTPResponse(
                    statusCode: 200,
                    body: Data(#"{"data":[{"id":"m1","senderName":"Chuyên viên A","senderRole":"STAFF","message":"Vui lòng kiểm tra thông tin."}]}"#.utf8)
                )
            case (.post, "/api/public/service-requests/DV-2026-001/messages"):
                #expect(req.headers["X-XSRF-TOKEN"] == "csrf-secret-123")
                return HTTPResponse(
                    statusCode: 201,
                    body: Data(#"{"data":{"id":"m2","senderName":"Sinh viên","senderRole":"STUDENT","message":"Đã xác nhận ạ."}}"#.utf8)
                )
            case (.post, "/api/public/service-requests/DV-2026-001/payment/qr"):
                #expect(req.headers["X-XSRF-TOKEN"] == "csrf-secret-123")
                return HTTPResponse(
                    statusCode: 200,
                    body: Data(#"{"data":{"qrCode":"000201010212","bankName":"Vietcombank","accountNumber":"1010101010","amount":20000,"transferContent":"DV2026001"}}"#.utf8)
                )
            case (.post, "/api/public/service-requests/DV-2026-001/cancel"):
                #expect(req.headers["X-XSRF-TOKEN"] == "csrf-secret-123")
                return HTTPResponse(statusCode: 200, body: Data(#"{"data":{}}"#.utf8))
            default:
                return HTTPResponse(statusCode: 404, body: Data())
            }
        }

        let schema = await endpoints.fetchStudentServiceFormSchema(codeOrSlug: "xac-nhan-sinh-vien", language: .vi)
        #expect(schema.fields.count == 1)
        #expect(schema.fields[0].name == "quantity")
        #expect(schema.fields[0].minValue == 1)
        #expect(schema.fields[0].maxValue == 5)
        #expect(schema.deliveryOptions.count == 2)
        #expect(schema.lockerSelection == true)
        #expect(schema.requestFilesRequired == true)
        #expect(schema.guideText?.contains("2 ngày") == true)
        #expect(schema.previewTemplateURL?.absoluteString.contains("preview-pdf") == true)

        let prefill = try #require(await endpoints.fetchStudentServiceProfilePrefill())
        #expect(prefill.fullName == "Nguyễn Văn Mẫu")
        #expect(prefill.studentCode == "2200000001")

        let lockers = await endpoints.fetchStudentDocumentLockers()
        #expect(lockers.count == 1)
        #expect(lockers[0].code == "T1-CNTT")

        let fileID = try await endpoints.uploadStudentServiceFile(
            data: Data([1, 2, 3]),
            filename: "form.jpg",
            mimeType: "image/jpeg",
            purpose: "REQUEST_FORM",
            draftID: "draft-1"
        )
        #expect(fileID == "file-uuid-1")

        let created = try await endpoints.submitStudentServiceRequest(
            serviceCode: "XNSV",
            profile: prefill,
            purpose: "Học bổng",
            notes: nil,
            payloadJSON: #"{"quantity":2}"#,
            requestFileIDs: [fileID]
        )
        #expect(created.code == "DV-2026-001")

        let detail = try await endpoints.fetchServiceApplicationDetail(code: "DV-2026-001")
        #expect(detail.messages.count == 1)
        #expect(detail.messages[0].isStaff == true)

        let sentMsg = try await endpoints.sendStudentServiceMessage(code: "DV-2026-001", message: "Đã xác nhận ạ.")
        #expect(sentMsg.isStaff == false)

        let qr = try await endpoints.fetchStudentServicePaymentQR(code: "DV-2026-001")
        #expect(qr.bankName == "Vietcombank")
        #expect(qr.amount == 20000)

        try await endpoints.cancelStudentServiceRequest(code: "DV-2026-001", reason: "Đổi nhu cầu")
    }

    @Test func studentServiceFormSchemaSendsCookieAndRetriesOnAuthenticationRequired() async throws {
        let mock = MockHTTPTransport()
        actor RefreshCounter {
            var refreshCalls = 0
            func bump() -> Int { refreshCalls += 1; return refreshCalls }
        }
        let counter = RefreshCounter()

        let endpoints = NativePortalEndpoints(
            client: HTTPClient(transport: mock),
            cookieProvider: { _, forceRefresh in
                if forceRefresh {
                    _ = await counter.bump()
                    return "vaa_psp_session=fresh-token; XSRF-TOKEN=fresh-xsrf"
                }
                return "vaa_psp_session=stale-token"
            }
        )

        await mock.setHandler { req in
            guard req.url.path == "/api/public/service-catalog/services/transcript/form-schema" else {
                return HTTPResponse(statusCode: 404, body: Data())
            }
            if req.headers["Cookie"]?.contains("fresh-token") == true {
                return HTTPResponse(
                    statusCode: 200,
                    body: Data(#"{"data":{"canSubmit":true,"submitBlockReason":null,"form":{"fields":[]}}}"#.utf8)
                )
            }
            return HTTPResponse(
                statusCode: 200,
                body: Data(#"{"data":{"canSubmit":false,"submitBlockReason":"AUTHENTICATION_REQUIRED","form":{"fields":[]}}}"#.utf8)
            )
        }

        let schema = await endpoints.fetchStudentServiceFormSchema(codeOrSlug: "transcript", language: .vi)
        #expect(schema.canSubmit == true)
        #expect(schema.submitBlockReason == nil)
        #expect(await counter.refreshCalls == 1)
    }
}
