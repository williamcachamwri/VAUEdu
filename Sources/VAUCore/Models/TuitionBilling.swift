import Foundation

/// Student-scoped, ephemeral data. No session material or persisted payment QR.
public enum TuitionBilling {
    public struct Student: Decodable, Sendable {
        public let studentCode: String
        public let fullName, classCode, majorName, facultyName, majorCode, statusName, dateOfBirth: String?
    }

    public struct Credit: Decodable, Sendable {
        public let amount: Decimal
        public let owedToStudent: Bool
        public let note: String?
    }

    public struct Item: Decodable, Identifiable, Sendable {
        public var id: String { key }
        public let key, code: String
        public let feeTypeName, description, semesterName, dueDate: String?
        public let credits: Decimal?
        public let amount: Decimal
        public let isMandatory, isCourse, isOverdue: Bool
        public let installmentNo: Int?
    }

    public struct Course: Decodable, Identifiable, Sendable {
        public var id: Int { registrationId }
        public let registrationId: Int
        public let key, classStatusName, paidDate, dueDate: String?
        public let code, subjectName, status: String
        public let credits: Decimal?
        public let tuition, remaining: Decimal
        public let hasCustomDueDate: Bool
        public let lateDays: Int?
    }

    public struct Installment: Decodable, Identifiable, Sendable {
        public var id: Int { installmentNo }
        public let installmentNo: Int
        public let dueDate: String?
        public let total, remaining: Decimal
        public let isOverdue, isCurrent: Bool
        public let courses: [Course]
    }

    public struct Plan: Decodable, Sendable {
        public let eduSemesterId: Int
        public let termName: String
        public let installments: [Installment]
    }

    public struct Schedule: Decodable, Sendable {
        public let student: Student
        public let items: [Item]
        public let totalAmount: Decimal
        public let pendingItemCount: Int
        public let credit: Credit?
        public let openPayment: Payment?
        public let plan: Plan?

        public func selectedItems(_ keys: Set<String>) -> [Item] {
            items.filter { $0.isMandatory || keys.contains($0.key) }
        }
    }

    public struct Semester: Decodable, Identifiable, Sendable {
        public let id: Int
        public let name: String
    }

    public struct Fee: Decodable, Sendable {
        public let semesterId: Int?
        public let semesterName, schoolYear, courseSectionCode, registrationStatus: String?
        public let code, name: String
        public let credits, tuition, offsetIn, offsetOut: Decimal?
        public let amountRequired, paidAmount, debt, refundAmount: Decimal
        public let isPaid: Bool
        public let isMandatory: Bool?
        public let paidDate: String?
    }

    public struct Debts: Decodable, Sendable {
        public let student: Student
        public let semesters: [Semester]
        public let courseFees, otherFees: [Fee]
        public let courseDebtTotal, otherDebtTotal: Decimal
        public let credit: Credit?
    }

    public struct ReceiptLine: Sendable, Equatable {
        public let name: String
        public let amount: Decimal

        public init(name: String, amount: Decimal) {
            self.name = name
            self.amount = amount
        }
    }

    /// Optional detail. Never let an unfamiliar receipt format break payment verification.
    public struct ReceiptBreakdown: Decodable, Sendable {
        public let lines: [ReceiptLine]

        private struct Entry: Decodable {
            let description, name, subjectName, feeTypeName: String?
            let amount: Decimal?
            let items, details: [Entry]?

            func flattened() -> [ReceiptLine]? {
                if let children = items ?? details, !children.isEmpty {
                    return ReceiptBreakdown.flatten(children)
                }
                guard let title = [description, name, subjectName, feeTypeName].compactMap({
                    $0?.trimmingCharacters(in: .whitespacesAndNewlines)
                }).first(where: { !$0.isEmpty }), let amount else { return nil }
                return [ReceiptLine(name: title, amount: amount)]
            }
        }

        private static func flatten(_ entries: [Entry]) -> [ReceiptLine]? {
            var result: [ReceiptLine] = []
            for entry in entries {
                guard let lines = entry.flattened() else { return nil }
                result += lines
            }
            return result
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let list = try? container.decode([Entry].self) {
                lines = Self.flatten(list) ?? []
            } else {
                lines = (try? container.decode(Entry.self))?.flattened() ?? []
            }
        }
    }

    /// The list omits several fields that are available only on the detail endpoint.
    public struct Payment: Decodable, Identifiable, Sendable {
        public var id: String { transId }
        public let transId, studentCode, status, createdAt: String
        public let amount: Decimal
        public let actualAmount: Decimal?
        public let receipts: ReceiptBreakdown?
        public let bankCode, accountNumber, qrString, qrImageBase64: String?
        public let expiresAt, statusChangedAt, paidAt, clearedAt, receiptNumber: String?
        public let isPaid, isCleared, isCancelled: Bool?

        public var isOpen: Bool {
            status.lowercased() == "qrgenerated" && isCancelled != true && isPaid != true &&
                isCleared != true && paidAt == nil && clearedAt == nil
        }

        public var expiry: Date? { expiresAt.flatMap(TuitionBilling.instant) }
        public func canPay(at now: Date) -> Bool {
            isOpen && amount > 0 && (expiry.map { $0 > now } ?? false)
        }
    }

    public static func instant(_ value: String) -> Date? {
        (try? Date(value, strategy: .iso8601.time(includingFractionalSeconds: true)))
            ?? (try? Date(value, strategy: .iso8601))
    }

    public struct Pagination: Decodable, Sendable {
        public let page, pageSize, totalItems, totalPages: Int
        public let hasNext, hasPrev: Bool
    }

    public struct History: Sendable {
        public let items: [Payment]
        public let pagination: Pagination
        public init(items: [Payment], pagination: Pagination) {
            self.items = items
            self.pagination = pagination
        }
    }
}

public protocol TuitionBillingService: Sendable {
    func schedule(for student: String) async throws -> TuitionBilling.Schedule
    func debts(for student: String) async throws -> TuitionBilling.Debts
    func history(for student: String, page: Int) async throws -> TuitionBilling.History
    func payment(for student: String, id: String) async throws -> TuitionBilling.Payment
    func createPayment(for student: String, schedule: TuitionBilling.Schedule,
                       selecting keys: Set<String>) async throws -> TuitionBilling.Payment
    func cancelPayment(for student: String, payment: TuitionBilling.Payment) async throws -> TuitionBilling.Payment
}
