import Foundation
import Testing
import VAUCore
@testable import VAUNetworking
import VAUStorage

@Suite("Tuition billing")
struct TuitionBillingTests {
    private let items = """
    {"student":{"studentCode":"S"},"items":[
    {"key":"A","code":"A","amount":200,"isMandatory":true,"isCourse":false,"isOverdue":false},
    {"key":"B","code":"B","amount":100,"isMandatory":false,"isCourse":true,"isOverdue":true}],
    "totalAmount":300,"pendingItemCount":2}
    """
    private let payment = """
    {"transId":"PAY-01","studentCode":"S","amount":300.0,"createdAt":"2026-01-01T00:00:00.1234567Z",
    "expiresAt":"2099-01-01T01:00:00Z","status":"QrGenerated","qrString":"TEST"}
    """
    private func setup(_ mock: MockHTTPTransport) throws -> TuitionEndpoints {
        let vault = SessionVault(backend: MemoryKeychainBackend())
        let token = TokenBundle(accessToken: "fixture", refreshToken: "fixture", expiresAt: .now.addingTimeInterval(500))
        try vault.saveTokens(token)
        let auth = TokenRefreshCoordinator(sessionVault: vault, refreshHandler: { _ in token })
        return TuitionEndpoints(client: .init(client: .init(transport: mock), refreshCoordinator: auth))
    }

    private func envelope(_ body: String) -> String { #"{"success":true,"data":\#(body)}"# }

    @Test func planSelectionAndPaymentLifecycle() async throws {
        let mock = MockHTTPTransport()
        let api = try setup(mock)
        await mock.enqueueJSON(envelope(items))
        let plan = try await api.schedule(for: "S")
        #expect(plan.selectedItems([]).map(\.key) == ["A"])
        await mock.enqueueJSON(envelope(payment))
        let created = try await api.createPayment(for: "S", schedule: plan, selecting: ["B"])
        #expect(created.canPay(at: .now))
        #expect(TuitionBilling.instant(created.createdAt) != nil)
        #expect(!created.canPay(at: try #require(created.expiry)))
        await mock.enqueueJSON(envelope(payment))
        let detail = try await api.payment(for: "S", id: created.id)
        #expect(detail.amount == 300)
        await mock.enqueueJSON(envelope(payment.replacingOccurrences(of: "QrGenerated", with: "Cancelled")))
        let result = try await api.cancelPayment(for: "S", payment: detail)
        #expect(!result.isOpen)
        let requests = await mock.requests()
        #expect(requests.map(\.method) == [.get, .post, .get, .post])
        #expect(requests.map(\.url.path) == [
            "/bff/v1/student/course-installment-payment",
            "/bff/v1/student/course-installment-payment/payments",
            "/bff/v1/student/tuition/payments/PAY-01",
            "/bff/v1/student/tuition/payments/PAY-01/cancel"
        ])
        #expect(requests.allSatisfy { !$0.handleCookies && !$0.followRedirects && $0.url.host == "portal.vau.edu.vn" && $0.headers["Cookie"] == nil })
        let data = try #require(requests[1].body)
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(fields["studentCode"] as? String == "S")
        #expect(fields["itemKeys"] as? [String] == ["A", "B"])
        #expect(fields.count == 2)
        #expect(requests[3].body == nil)
    }

    @Test func noRetriesOnAmbiguousWrites() async throws {
        let mock = MockHTTPTransport()
        let api = try setup(mock)
        let plan = try JSONDecoder().decode(TuitionBilling.Schedule.self, from: Data(items.utf8))
        let detail = try JSONDecoder().decode(TuitionBilling.Payment.self, from: Data(payment.utf8))
        await mock.enqueue(HTTPResponse(statusCode: 401))
        await mock.enqueue(HTTPResponse(statusCode: 401))
        await #expect(throws: HTTPError.self) { _ = try await api.createPayment(for: "S", schedule: plan, selecting: ["B"]) }
        await #expect(throws: HTTPError.self) { _ = try await api.cancelPayment(for: "S", payment: detail) }
        #expect(await mock.requests().count == 2)
    }

    @Test func rejectsUnsafeOrMismatchedRequests() async throws {
        let mock = MockHTTPTransport()
        let api = try setup(mock)
        let plan = try JSONDecoder().decode(TuitionBilling.Schedule.self, from: Data(items.utf8))
        await #expect(throws: BillingError.self) { _ = try await api.payment(for: "S", id: "../other") }
        await #expect(throws: BillingError.self) { _ = try await api.history(for: "S", page: 0) }
        await #expect(throws: BillingError.self) { _ = try await api.createPayment(for: "S", schedule: plan, selecting: ["unknown"]) }
        await #expect(throws: BillingError.self) { _ = try await api.createPayment(for: "Other", schedule: plan, selecting: ["A"]) }
        #expect(await mock.requests().isEmpty)
        await mock.enqueueJSON(envelope(payment))
        await #expect(throws: BillingError.self) { _ = try await api.payment(for: "S", id: "OTHER") }
        await mock.enqueueJSON(envelope(payment))
        await #expect(throws: BillingError.self) { _ = try await api.payment(for: "Other", id: "PAY-01") }
    }

    @Test func historyAndDebtsUseSeparateEndpoints() async throws {
        let mock = MockHTTPTransport()
        let api = try setup(mock)
        await mock.enqueueJSON("""
        {"success":true,"data":[\(payment)],"meta":{"pagination":{
        "page":2,"pageSize":20,"totalItems":21,"totalPages":2,"hasNext":false,"hasPrev":true}}}
        """)
        let history = try await api.history(for: "S", page: 2)
        #expect(history.items.count == 1 && !history.pagination.hasNext)
        await mock.enqueueJSON(envelope("""
        {"student":{"studentCode":"S"},"semesters":[{"id":1,"name":"Term"}],"courseFees":[],
        "otherFees":[{"name":"Fee","code":"F","amountRequired":25,"paidAmount":15,
        "debt":10,"isPaid":false,"refundAmount":0,"paidDate":"01/12/2026"}],
        "courseDebtTotal":0,"otherDebtTotal":10}
        """))
        let debt = try await api.debts(for: "S")
        #expect(debt.otherFees.first?.debt == 10)
        let requests = await mock.requests()
        #expect(requests[0].url.path == "/bff/v1/student/tuition/payments")
        #expect(requests[0].url.query == "page=2&pageSize=20")
        #expect(requests[1].url.path == "/bff/v1/student/tuition/debts")
        #expect(requests[1].url.query == nil)
    }

    @Test func openPaymentPreventsDuplicateEvenWithSelectedItems() async throws {
        let mock = MockHTTPTransport()
        let api = try setup(mock)
        let content = String(items.dropLast()) + ",\"openPayment\":" + payment + "}"
        await mock.enqueueJSON(envelope(content))
        let value = try await api.schedule(for: "S")
        #expect(value.openPayment != nil)
        await #expect(throws: BillingError.self) { _ = try await api.createPayment(for: "S", schedule: value, selecting: ["B"]) }
        #expect(await mock.requests().count == 1)
    }

    @Test func liveTuitionUsesTheConductSessionForBothSections() async throws {
        let mobile = MockHTTPTransport()
        let portal = MockHTTPTransport()
        let web = PortalWebClient(environment: .production, client: HTTPClient(transport: portal)) { refresh in
            refresh ? "fixture=renewed" : "fixture=current"
        }
        let repo = try LiveStudentRepository(authenticatedClient: setup(mobile).client, portalWeb: web)
        let service = try #require(repo.tuitionBilling)
        await portal.enqueue(HTTPResponse(statusCode: 401))
        await portal.enqueueJSON(envelope(items))
        let result = try await service.schedule(for: "S")
        #expect(result.totalAmount == 300)
        await portal.enqueueJSON(envelope(#"{"studentCode":"S","courseSections":[]}"#))
        let overview = try await repo.tuitionEndpoints.fetchOverview(studentCode: "S", semesterID: 1)
        #expect(overview.studentCode == "S")
        let requests = await portal.requests()
        #expect(requests.map { $0.headers["Cookie"] } == ["fixture=current","fixture=renewed","fixture=current"])
        #expect(requests.allSatisfy { !$0.followRedirects && !$0.handleCookies && $0.headers["Authorization"] == nil })
        #expect(await mobile.requests().isEmpty)
    }

    @Test func portalWritesAreNotReplayedOn401() async throws {
        let transport = MockHTTPTransport()
        let client = PortalWebClient(environment: .production, client: .init(transport: transport)) { refresh in
            #expect(!refresh)
            return "fixture=session"
        }
        let endpoints = try TuitionEndpoints(client: setup(MockHTTPTransport()).client, portalWeb: client)
        let schedule = try JSONDecoder().decode(TuitionBilling.Schedule.self, from: Data(items.utf8))
        let qr = try JSONDecoder().decode(TuitionBilling.Payment.self, from: Data(payment.utf8))
        for _ in 0..<3 { await transport.enqueue(HTTPResponse(statusCode: 401)) }
        await #expect(throws: HTTPError.self) {
            _ = try await endpoints.createPayment(for: "S", schedule: schedule, selecting: ["B"])
        }
        await #expect(throws: HTTPError.self) {
            _ = try await endpoints.cancelPayment(for: "S", payment: qr)
        }
        await #expect(throws: HTTPError.self) {
            _ = try await endpoints.updateExtensions(studentCode: "S", items: [
                TuitionExtensionUpdateItem(courseSectionCode: "CS", tuitionExtensionDate: .now)
            ])
        }
        let requests = await transport.requests()
        #expect(requests.map(\.method) == [.post, .post, .put])
        #expect(requests.allSatisfy { $0.headers["Cookie"] == "fixture=session" && $0.headers["Authorization"] == nil })
    }

    @Test func failedPortalLoginDoesNotSwitchAccountsOrFallBackToBearer() async throws {
        let mobile = MockHTTPTransport()
        let portal = MockHTTPTransport()
        let web = PortalWebClient(environment: .production, client: .init(transport: portal)) { _ in "fixture=session" }
        let api = try TuitionEndpoints(client: setup(mobile).client, portalWeb: web)
        for status in [401,401,403,302] { await portal.enqueue(HTTPResponse(statusCode: status)) }
        for _ in 0..<3 {
            await #expect(throws: HTTPError.self) { _ = try await api.debts(for: "S") }
        }
        #expect(await portal.requests().count == 4)
        #expect(await mobile.requests().isEmpty)
        let missing = PortalWebClient(environment: .production, client: .init(transport: portal)) { _ in nil }
        let unavailable = try TuitionEndpoints(client: setup(mobile).client, portalWeb: missing)
        await #expect(throws: AuthError.self) { _ = try await unavailable.history(for: "S", page: 1) }
        #expect(await portal.requests().count == 4)
        #expect(await mobile.requests().isEmpty)
    }
}

extension TuitionBillingTests {
    @Test func explicitBearerChallengeOnlyAffectsExtensions() async throws {
        let mobile = MockHTTPTransport()
        let web = MockHTTPTransport()
        let portal = PortalWebClient(environment: .production, client: .init(transport: web)) { _ in "fixture=web" }
        let api = try TuitionEndpoints(client: setup(mobile).client, portalWeb: portal)
        await web.enqueue(HTTPResponse(statusCode: 401, headers: ["WWW-Authenticate": "Bearer realm=\"student\""]))
        await mobile.enqueueJSON(#"{"studentCode":"S","courseSections":[]}"#)
        _ = try await api.fetchOverview(studentCode: "S", semesterID: 1)
        await mobile.enqueueJSON(#"{"totalItems":1,"updatedCount":1}"#)
        _ = try await api.updateExtensions(studentCode: "S", items: [
            .init(courseSectionCode: "CS", tuitionExtensionDate: .now)
        ])
        await web.enqueueJSON(envelope(items))
        _ = try await api.schedule(for: "S")
        let appCalls = await mobile.requests()
        let portalCalls = await web.requests()
        #expect(appCalls.map(\.method) == [.get, .put])
        #expect(appCalls.first?.url == portalCalls.first?.url)
        #expect(appCalls.allSatisfy { !$0.handleCookies && !$0.followRedirects &&
            $0.headers["Authorization"] != nil && $0.headers["Cookie"] == nil })
        #expect(portalCalls.count == 2)
        #expect(portalCalls.last?.url.path == "/bff/v1/student/course-installment-payment")
    }

    @Test func extensionDenialDoesNotSwitchTransportOrLoop() async throws {
        for headers in [[:], ["www-authenticate": "Bearer error=\"invalid_token\""], ["WWW-Authenticate": "Bearer scope=\"other\""]] {
            let mobile = MockHTTPTransport()
            let web = MockHTTPTransport()
            let portal = PortalWebClient(environment: .production, client: .init(transport: web)) { _ in "fixture=web" }
            let api = try TuitionEndpoints(client: setup(mobile).client, portalWeb: portal)
            for _ in 0..<3 { await web.enqueue(HTTPResponse(statusCode: 401, headers: headers)) }
            for _ in 0..<2 {
                await #expect(throws: HTTPError.self) { _ = try await api.fetchOverview(studentCode: "S", semesterID: 1) }
            }
            #expect(await web.requests().count == 3)
            #expect(await mobile.requests().isEmpty)
        }
    }

    @Test func portalCallbackCookieJarUnwrapsLiveTuitionExtensionEnvelope() async throws {
        let mobile = MockHTTPTransport()
        let web = MockHTTPTransport()
        let portal = PortalWebClient(environment: .production, client: .init(transport: web)) { _ in
            "accessToken=jwt-val; auth=session-val; portalUserType=student"
        }
        let api = try TuitionEndpoints(client: setup(mobile).client, portalWeb: portal)
        await web.enqueueJSON("""
        {
          "statusCode": 200,
          "metadata": null,
          "message": "Lấy thông tin gia hạn học phí thành công!",
          "data": {
            "studentCode": "S12345",
            "externalTermId": 50,
            "semesterId": "sem-uuid-50",
            "semesterName": "HK 2",
            "hasTuitionExtension": false,
            "totalCourseSections": 1,
            "extendedCourseSectionCount": 0,
            "hasPaidAllTuition": true,
            "paidCourseSectionCount": 1,
            "courseSections": [
              {
                "courseSectionId": "cs-1",
                "courseSectionCode": "010151100307",
                "subjectCode": "511003",
                "subjectName": "Kiến trúc máy tính",
                "hasTuitionExtension": false,
                "tuitionExtensionDate": null,
                "tuitionExtensionDeadline": null,
                "tuitionPaymentDeadline": null,
                "isPaid": true
              }
            ]
          }
        }
        """)
        let overview = try await api.fetchOverview(studentCode: "S12345", semesterID: 50)
        #expect(overview.studentCode == "S12345")
        #expect(overview.externalTermID == 50)
        #expect(overview.semesterName == "HK 2")
        #expect(overview.paidCourseSectionCount == 1)
        #expect(overview.courseSections.first?.subjectName == "Kiến trúc máy tính")
        let req = try #require(await web.requests().first)
        #expect(req.headers["Cookie"]?.contains("auth=session-val") == true)
        #expect(req.headers["Cookie"]?.contains("accessToken=jwt-val") == true)
        #expect(await mobile.requests().isEmpty)
    }
}
