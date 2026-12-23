import Foundation
import VAUCore

public enum BillingError: Error, Sendable {
    case invalidAccount, invalidSelection, invalidPayment, invalidPage, rejected
}

extension LiveStudentRepository {
    public var tuitionBilling: (any TuitionBillingService)? { tuitionEndpoints }
}

extension TuitionEndpoints: TuitionBillingService {
    private struct Response<Value: Decodable>: Decodable {
        struct Meta: Decodable { let pagination: TuitionBilling.Pagination? }
        let success: Bool
        let data: Value?
        let meta: Meta?
    }

    private struct Selection: Encodable {
        let itemKeys: [String]
        let studentCode: String
    }

    private func request<Value: Decodable>(
        _ path: String, _ type: Value.Type, page: Int? = nil,
        method: HTTPMethod = .get, body: Data? = nil
    ) async throws -> (Value, TuitionBilling.Pagination?) {
        var headers = ["Accept": "application/json", "Cache-Control": "no-store"]
        if body != nil { headers["Content-Type"] = "application/json" }
        var request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL, path: "/bff/v1/student/" + path, method: method,
            queryItems: page.map { [URLQueryItem(name: "page", value: String($0)),
                                    URLQueryItem(name: "pageSize", value: "20")] } ?? [],
            headers: headers, body: body, followRedirects: false
        )
        // The scoped transport supplies identity. Never inherit a shared URLSession cookie.
        request.handleCookies = false
        // A lost response does not mean a write failed. Never replay either POST.
        let response = try await executeTuition(request, refreshOnUnauthorized: method == .get)
        let envelope = try JSONDecoder().decode(Response<Value>.self, from: response.body)
        guard envelope.success, let data = envelope.data else { throw BillingError.rejected }
        return (data, envelope.meta?.pagination)
    }

    private func match(_ returned: String, _ student: String) throws {
        guard !student.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              student != "--", returned == student else { throw BillingError.invalidAccount }
    }

    private func paymentPath(_ id: String) throws -> String {
        guard !id.isEmpty, id.utf8.count <= 200, id.allSatisfy({
            $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_")
        }) else { throw BillingError.invalidPayment }
        return "tuition/payments/" + id
    }

    public func schedule(for student: String) async throws -> TuitionBilling.Schedule {
        let (value, _) = try await request("course-installment-payment", TuitionBilling.Schedule.self)
        try match(value.student.studentCode, student)
        if let payment = value.openPayment { try match(payment.studentCode, student) }
        guard Set(value.items.map(\.key)).count == value.items.count else { throw BillingError.invalidSelection }
        return value
    }

    public func debts(for student: String) async throws -> TuitionBilling.Debts {
        let (value, _) = try await request("tuition/debts", TuitionBilling.Debts.self)
        try match(value.student.studentCode, student)
        return value
    }

    public func history(for student: String, page: Int) async throws -> TuitionBilling.History {
        guard page > 0 else { throw BillingError.invalidPage }
        let (items, info) = try await request("tuition/payments", [TuitionBilling.Payment].self, page: page)
        for item in items { try match(item.studentCode, student) }
        guard let info, info.page == page, !info.hasNext || (!items.isEmpty && page < Int.max)
        else { throw BillingError.invalidPage }
        return .init(items: items, pagination: info)
    }

    public func payment(for student: String, id: String) async throws -> TuitionBilling.Payment {
        let (result, _) = try await request(paymentPath(id), TuitionBilling.Payment.self)
        try match(result.studentCode, student)
        guard result.id == id else { throw BillingError.invalidPayment }
        return result
    }

    public func createPayment(for student: String, schedule: TuitionBilling.Schedule,
                              selecting keys: Set<String>) async throws -> TuitionBilling.Payment {
        try match(schedule.student.studentCode, student)
        let selected = schedule.selectedItems(keys)
        guard schedule.openPayment == nil, !selected.isEmpty, keys.isSubset(of: schedule.items.map(\.key)),
              selected.allSatisfy({ !$0.key.isEmpty }), Set(selected.map(\.key)).count == selected.count,
              selected.reduce(Decimal.zero, { $0 + $1.amount }) > 0
        else { throw BillingError.invalidSelection }
        let body = try HTTPRequest.jsonBody(Selection(itemKeys: selected.map(\.key), studentCode: student))
        let (result, _) = try await request("course-installment-payment/payments", TuitionBilling.Payment.self,
                                            method: .post, body: body)
        try match(result.studentCode, student)
        _ = try paymentPath(result.id)
        return result
    }

    public func cancelPayment(for student: String, payment: TuitionBilling.Payment) async throws -> TuitionBilling.Payment {
        try match(payment.studentCode, student)
        guard payment.isOpen else { throw BillingError.invalidPayment }
        let (result, _) = try await request(paymentPath(payment.id) + "/cancel", TuitionBilling.Payment.self,
                                            method: .post)
        try match(result.studentCode, student)
        guard result.id == payment.id else { throw BillingError.invalidPayment }
        return result
    }
}
