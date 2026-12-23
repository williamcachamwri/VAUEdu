import Foundation
import Testing
import VAUCore
import VAUNetworking
@testable import VAUFeatures

private actor BillingFixture: TuitionBillingService {
    private(set) var attempts = 0
    private(set) var cancellations = 0
    func schedule(for student: String) async throws -> TuitionBilling.Schedule {
        try JSONDecoder().decode(TuitionBilling.Schedule.self, from: Data("""
        {"student":{"studentCode":"\(student)"},"items":[
          {"key":"A","code":"A","amount":25,"isMandatory":true,"isCourse":false,"isOverdue":false},
          {"key":"B","code":"B","amount":15,"isMandatory":false,"isCourse":true,"isOverdue":false}
        ],"totalAmount":40,"pendingItemCount":2,
        "plan":{"eduSemesterId":20261,"termName":"HK 1","installments":[]}}
        """.utf8))
    }

    func debts(for student: String) async throws -> TuitionBilling.Debts {
        throw HTTPError.httpStatus(code: 401, message: "private", body: Data())
    }

    func history(for student: String, page: Int) async throws -> TuitionBilling.History {
        let info = try JSONDecoder().decode(TuitionBilling.Pagination.self, from: Data("""
        {"page":\(page),"pageSize":20,"totalItems":2,"totalPages":2,"hasNext":\(page == 1),"hasPrev":\(page > 1)}
        """.utf8))
        let ids = page == 1 ? ["A"] : ["A","B"]
        return try .init(items: ids.map { try item(student, $0) }, pagination: info)
    }

    private func item(_ student: String, _ id: String) throws -> TuitionBilling.Payment {
        try JSONDecoder().decode(TuitionBilling.Payment.self, from: Data("""
        {"studentCode":"\(student)","transId":"\(id)","amount":25,"createdAt":"2026-01-01T12:00:00Z",
        "status":"QrGenerated","expiresAt":"2026-01-01T12:01:00Z"}
        """.utf8))
    }

    func payment(for student: String, id: String) async throws -> TuitionBilling.Payment {
        try item(student, id)
    }

    func createPayment(for student: String, schedule: TuitionBilling.Schedule, selecting keys: Set<String>) async throws -> TuitionBilling.Payment {
        attempts += 1
        throw URLError(.timedOut)
    }

    func cancelPayment(for student: String, payment: TuitionBilling.Payment) async throws -> TuitionBilling.Payment {
        cancellations += 1
        throw URLError(.timedOut)
    }
}

@MainActor
struct TuitionBillingStoreTests {
    @Test func extensionsAreAvailableAlongsideTheThreeBillingScreens() {
        #expect(TuitionTab.allCases.map { $0.label(vi: true) } == ["Đợt đóng", "Gia hạn", "Công nợ", "Giao dịch"])
        #expect(TuitionTab.extensions.portal == nil)
        #expect(TuitionTab.allCases.compactMap(\.portal) == TuitionPortal.services)
    }

    @Test func ambiguousMutationRequiresFreshLoad() async {
        let api = BillingFixture()
        let store = TuitionBillingStore(repository: StubStudentRepository(tuitionBilling: api))
        await store.load(.installments)
        #expect(store.total == 25)
        store.selection.insert("B")
        #expect(store.total == 40)
        await store.create()
        await store.create()
        #expect(await api.attempts == 1)
        #expect(store.schedule == nil)
        #expect(store.error == "uncertain")
        await store.load(.installments)
        #expect(store.total == 25)
        #expect(store.error == nil)
    }

    @Test func historyDeduplicatesAndDeniedTabClearsOtherData() async {
        let store = TuitionBillingStore(repository: StubStudentRepository(tuitionBilling: BillingFixture()))
        await store.load(.transactions)
        await store.load(.transactions, more: true)
        await store.load(.transactions, more: true)
        #expect(store.history.map(\.id) == ["A","B"])
        #expect(store.paging?.page == 2)
        await store.load(.debt)
        #expect(store.error == "HTTP 401")
        #expect(store.history.isEmpty && store.paging == nil)
        await store.load(.installments)
        #expect(store.error == nil && store.schedule != nil)
    }

    @Test func requiresVerifiedDetailAndStopsAtExpiry() async throws {
        let api = BillingFixture()
        let store = TuitionBillingStore(repository: StubStudentRepository(tuitionBilling: api))
        await store.load(.transactions)
        let payment = try #require(store.history.first)
        let expiry = try #require(payment.expiry)
        #expect(payment.canPay(at: expiry.addingTimeInterval(-1)))
        #expect(!payment.canPay(at: expiry))
        store.show(payment)
        await store.cancel()
        #expect(await api.cancellations == 0)
        await store.check(id: payment.id)
        #expect(store.detailVerified)
        await store.cancel()
        await store.cancel()
        #expect(await api.cancellations == 1)
        #expect(store.detailError == "uncertain")
    }
}

extension TuitionBillingStoreTests {
    @Test func deniedExtensionOnlyShowsSameTermReadOnlyPlan() async {
        let repo = StubStudentRepository(tuitionBilling: BillingFixture())
        await repo.setTuitionLoader { _ in throw HTTPError.httpStatus(code: 401, message: nil, body: Data()) }
        let store = TuitionStore(repository: repo)
        await store.load()
        #expect(store.accessDenied && store.overview == nil)
        #expect(store.paymentPlan?.eduSemesterId == 20261)
        await store.selectSemester(20252)
        #expect(store.paymentPlan == nil)
    }

    @Test func installmentLabelsDistinguishUnbilledPaidAndOutstanding() throws {
        func state(_ total: Int, _ due: Int, _ status: String? = nil, overdue: Bool = false) throws -> InstallmentState {
            let course = status.map {
                """
                {"registrationId":1,"code":"A","subjectName":"A","status":"\($0)",
                 "tuition":\(total),"remaining":\(due),"hasCustomDueDate":false}
                """
            } ?? ""
            let data = Data("""
            {"installmentNo":1,"total":\(total),"remaining":\(due),"isCurrent":false,
             "isOverdue":\(overdue),"courses":[\(course)]}
            """.utf8)
            return InstallmentState(try JSONDecoder().decode(TuitionBilling.Installment.self, from: data))
        }
        #expect(try state(0, 0) == .empty)
        #expect(try state(100, 0) == .settled)
        #expect(try state(100, 0, "Paid") == .paid)
        #expect(try state(100, 0, "Cancelled") == .settled)
        #expect(try state(100, 40) == .pending)
        #expect(try state(100, 10, overdue: true) == .overdue)
        #expect(try state(100, -1) == .surplus)
    }

    @Test func finalPaymentFlagsSupersedeStaleQRStatus() throws {
        let payment = try JSONDecoder().decode(TuitionBilling.Payment.self, from: Data("""
        {"transId":"REF","studentCode":"S","amount":100,"createdAt":"2026-12-23T16:00:00Z",
         "expiresAt":"2026-12-23T16:30:00Z","status":"QrGenerated","isPaid":true}
        """.utf8))
        let expiry = try #require(payment.expiry)
        #expect(BillingText.status(payment, vi: true, now: expiry) == "Đã thanh toán")
        #expect(!payment.canPay(at: expiry.addingTimeInterval(-1)))
    }

    @Test func historyUsesLocalCreationDayAndPreservesOrder() throws {
        let rows = try ["17:01","17:00","16:59"].map { time in
            try JSONDecoder().decode(TuitionBilling.Payment.self, from: Data("""
            {"transId":"\(time)","studentCode":"S","amount":100,"createdAt":"2026-12-23T\(time):00Z",
             "expiresAt":"2026-12-23T17:31:00Z","status":"QrGenerated"}
            """.utf8))
        }
        let groups = TuitionHistoryDay.groups(rows)
        #expect(groups.map(\.id) == ["24/12/2026","23/12/2026"])
        #expect(groups.first?.payments.map(\.id) == ["17:01","17:00"])
        #expect(BillingText.time(rows[0].createdAt) == "00:01")
        let expiry = try #require(rows[0].expiry)
        #expect(BillingText.status(rows[0], vi: true, now: expiry) == "QR hết hạn")
    }
}

extension TuitionBillingStoreTests {
    @Test func ledgerDisplayUsesVietnamTimeAndPreservesSeconds() {
        let created = "2026-12-04T05:53:26Z"
        #expect(BillingText.receiptTime(created, relativeTo: created) == "12:53:26")
        #expect(BillingText.receiptTime("2026-12-04T12:54:33.91", relativeTo: created) == "12:54:33")
        #expect(BillingText.receiptTime("2026-12-04T12:54:34.44", relativeTo: created) == "12:54:34")
        #expect(BillingText.receiptTime("2026-12-04T23:28:04+05:00", relativeTo: created) == "01:28:04 · 05/12/2026")
        #expect(BillingText.receiptTime("2026-12-04 18:25:03", relativeTo: created) == "18:25:03")
        #expect(BillingText.receiptTime("bad", relativeTo: created) == "—")
        #expect(BillingText.date("2026-12-27") == "27/12/2026")
    }

    @Test func cancelledReceiptSeparatesCancellationFromOriginalExpiry() throws {
        let json = """
        {"transId":"A","studentCode":"S","amount":10,"createdAt":"2026-01-01T12:00:00Z",
        "status":"Cancelled","expiresAt":"2026-01-01T12:30:00Z","statusChangedAt":"2026-01-01T12:02:00Z"}
        """
        let payment = try JSONDecoder().decode(TuitionBilling.Payment.self, from: Data(json.utf8))
        let events = TuitionReceiptEvent.events(for: payment)
        #expect(events.map(\.id) == [.created, .cancelled, .originalExpiry])
        #expect(events.first(where: { $0.id == .cancelled })?.timestamp == payment.statusChangedAt)
    }

    @Test func paidReceiptOmitsUnusedExpiryAndIncludesClearing() throws {
        let json = """
        {"transId":"A","studentCode":"S","amount":10,"createdAt":"2026-01-01T12:00:00Z",
        "status":"Paid","expiresAt":"2026-01-01T12:30:00Z","paidAt":"2026-01-01T19:03:04.12",
        "clearedAt":"2026-01-01T19:03:05.35"}
        """
        let payment = try JSONDecoder().decode(TuitionBilling.Payment.self, from: Data(json.utf8))
        #expect(TuitionReceiptEvent.events(for: payment).map(\.id) == [.created, .paid, .cleared])
    }
}

extension TuitionBillingStoreTests {
    private func examplePayment(_ status: String = "Paid", breakdown: String = "null", cancelled: Bool = false) throws -> TuitionBilling.Payment {
        try JSONDecoder().decode(TuitionBilling.Payment.self, from: Data("""
        {"transId":"REF","studentCode":"S","createdAt":"2026-12-04T05:53:00Z","amount":100,
         "status":"\(status)","accountNumber":"REF","isCancelled":\(cancelled),"receipts":\(breakdown)}
        """.utf8))
    }

    @Test func receiptRequiresCompletedTransaction() throws {
        for status in ["Cancelled", "Expired", "QrGenerated", "Unknown"] {
            let item = try examplePayment(status)
            #expect(!item.isSuccessfulReceipt)
            #expect(TuitionReceiptExport(item, vi: true) == nil)
        }
        let conflict = try examplePayment(cancelled: true)
        #expect(!conflict.isSuccessfulReceipt)
        #expect(BillingText.status(conflict, vi: true) == "Đã hủy")
        let paid = try examplePayment("Cleared")
        #expect(paid.isSuccessfulReceipt)
        let export = try #require(TuitionReceiptExport(paid, vi: true))
        #expect(export.reference == nil)
    }

    @Test func breakdownOnlyShowsCompleteMatchingFees() throws {
        let paid = try examplePayment(breakdown: #"[{"items":[{"description":"A","amount":30},{"name":"B","amount":70}]}]"#)
        let lines = try #require(paid.receipts?.lines)
        #expect(TuitionBillingStore.matchedLines(lines, for: paid).map(\.name) == ["A","B"])
        #expect(TuitionBillingStore.matchedLines([lines[0]], for: paid).isEmpty)
        let incomplete = try examplePayment(breakdown: #"[{"name":"A","amount":100},{"unknown":50}]"#)
        #expect(incomplete.receipts?.lines.isEmpty == true)
        let other = try examplePayment(breakdown: #""other""#)
        #expect(other.receipts?.lines.isEmpty == true && other.isSuccessfulReceipt)
    }

    @Test func exportsPaymentSummaryAsPDFAndPNG() throws {
        let payment = try examplePayment()
        let export = try #require(TuitionReceiptExport(payment, vi: true))
        let pdf = try export.data(pdf: true)
        let image = try export.data(pdf: false)
        #expect(pdf.starts(with: Data("%PDF-".utf8)))
        #expect(image.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }
}
