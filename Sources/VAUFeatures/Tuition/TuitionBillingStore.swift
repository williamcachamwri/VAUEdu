import Foundation
import Observation
import VAUCore
import VAUNetworking

@Observable
final class TuitionBillingStore {
    typealias Payment = TuitionBilling.Payment
    let repository: any StudentDataRepository
    private var student = ""
    private(set) var receiptProfile: StudentSummaryProfile?
    private var latestSelection: (id: String, student: String, lines: [TuitionBilling.ReceiptLine])?

    var receiptLines: [TuitionBilling.ReceiptLine] {
        guard detailVerified, let detail, student == detail.studentCode else { return [] }
        var lines = detail.receipts?.lines ?? []
        if lines.isEmpty, let latestSelection, latestSelection.id == detail.id,
           latestSelection.student == detail.studentCode {
            lines = latestSelection.lines
        }
        return Self.matchedLines(lines, for: detail)
    }

    static func matchedLines(_ lines: [TuitionBilling.ReceiptLine], for payment: Payment) -> [TuitionBilling.ReceiptLine] {
        guard payment.amount > 0, payment.actualAmount == nil || payment.actualAmount == payment.amount,
              lines.reduce(Decimal.zero, { $0 + $1.amount }) == payment.amount else { return [] }
        return lines
    }
    private var generation = 0
    private(set) var loading = false
    private(set) var writing = false
    private(set) var checking = false
    private(set) var error: String?
    private(set) var failedProfile = false
    private(set) var detailVerified = false
    private(set) var detailError: String?
    private(set) var schedule: TuitionBilling.Schedule?
    private(set) var debts: TuitionBilling.Debts?
    private(set) var historyDays: [TuitionHistoryDay] = []
    private(set) var history: [Payment] = [] {
        didSet { historyDays = TuitionHistoryDay.groups(history) }
    }
    private(set) var paging: TuitionBilling.Pagination?
    private(set) var detail: Payment?
    private(set) var service: TuitionPortal = .installments
    var selection: Set<String> = []

    init(repository: any StudentDataRepository) { self.repository = repository }

    var selected: [TuitionBilling.Item] { schedule?.selectedItems(selection) ?? [] }
    var total: Decimal { selected.reduce(0) { $0 + $1.amount } }

    func load(_ page: TuitionPortal, more: Bool = false) async {
        guard !writing else { return }
        if more {
            guard !loading, service == .transactions, page == service, paging?.hasNext == true else { return }
        }
        generation += 1
        let ticket = generation
        let changed = service != page
        service = page
        if changed { reset() }
        loading = true
        failedProfile = false
        error = nil
        defer { if generation == ticket { loading = false } }
        do {
            guard let api = repository.tuitionBilling else { throw BillingError.rejected }
            if student.isEmpty {
                let profile = try await repository.fetchSummaryProfile()
                guard ticket == generation, !Task.isCancelled else { return }
                let code = profile.value.studentCode.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !profile.isStale, !code.isEmpty, code != "--" else { throw BillingError.invalidAccount }
                student = code
                receiptProfile = profile.value
            }
            switch page {
            case .installments:
                let value = try await api.schedule(for: student)
                guard ticket == generation, !Task.isCancelled else { return }
                schedule = value
                selection = Set(value.items.filter(\.isMandatory).map(\.key))
            case .debt:
                let value = try await api.debts(for: student)
                guard ticket == generation, !Task.isCancelled else { return }
                debts = value
            case .transactions:
                let next = more ? (paging?.page ?? 0) + 1 : 1
                let value = try await api.history(for: student, page: next)
                guard ticket == generation, !Task.isCancelled else { return }
                var seen = Set(more ? history.map(\.id) : [])
                let additions = value.items.filter { seen.insert($0.id).inserted }
                history = (more ? history : []) + additions
                paging = value.pagination
            case .home: break
            }
        } catch {
            guard ticket == generation, !Task.isCancelled else { return }
            failedProfile = student.isEmpty
            if !more || Self.denied(error) { reset() }
            if case BillingError.invalidAccount = error {
                self.error = failedProfile ? "profile" : "mismatch"
            } else {
                self.error = TuitionStore.diagnostic(error)
            }
        }
    }

    private func reset() {
        schedule = nil
        selection = []
        debts = nil
        history = []
        paging = nil
        detail = nil
        detailError = nil
    }

    private static func denied(_ error: Error) -> Bool {
        if case BillingError.invalidAccount = error { return true }
        if case HTTPError.redirectBlocked = error { return true }
        return TuitionEndpoints.isAccessDenial(error) || error is AuthError
    }

    func create() async {
        guard let api = repository.tuitionBilling, let schedule, !loading, !writing,
              detail == nil, schedule.openPayment == nil, total > 0 else { return }
        writing = true
        error = nil
        defer { writing = false }
        do {
            let value = try await api.createPayment(for: student, schedule: schedule, selecting: selection)
            let lines = selected.map {
                TuitionBilling.ReceiptLine(name: $0.description ?? $0.feeTypeName ?? $0.code, amount: $0.amount)
            }
            latestSelection = (value.id, student, lines)
            self.schedule = nil
            selection = []
            detail = value
            detailVerified = true
            detailError = nil
        } catch {
            // Even a timeout can follow a successful write. Reconcile via a fresh GET.
            reset()
            self.error = Self.denied(error) ? TuitionStore.diagnostic(error) : "uncertain"
        }
    }

    func show(_ item: Payment) {
        guard !writing, !loading, detail == nil else { return }
        detail = item
        detailVerified = false
        detailError = nil
    }

    func check(id: String) async {
        guard let api = repository.tuitionBilling, !writing, !checking, detail?.id == id else { return }
        checking = true
        defer { checking = false }
        do {
            let value = try await api.payment(for: student, id: id)
            guard detail?.id == id, !Task.isCancelled else { return }
            detail = value
            detailVerified = true
            detailError = nil
        } catch {
            guard detail?.id == id, !Task.isCancelled else { return }
            detailVerified = false
            detailError = TuitionStore.diagnostic(error)
        }
    }

    func cancel() async {
        guard let api = repository.tuitionBilling, !writing, !checking, let item = detail,
              detailVerified, item.isOpen, detailError == nil else { return }
        writing = true
        defer { writing = false }
        do {
            detail = try await api.cancelPayment(for: student, payment: item)
            detailError = nil
        } catch {
            detailVerified = false
            detailError = Self.denied(error) ? TuitionStore.diagnostic(error) : "uncertain"
        }
    }

    func dismiss() {
        guard !writing else { return }
        detailVerified = false
        detail = nil
        detailError = nil
    }
}
