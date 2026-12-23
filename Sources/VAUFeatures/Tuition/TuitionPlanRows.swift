import SwiftUI
import VAUCore
import VAUDesignSystem

/// Keep amounts, reference numbers and status phrases intact on narrow screens.
struct BillingPair<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                leading().fixedSize()
                Spacer(minLength: 0)
                trailing().fixedSize()
            }
            VStack(alignment: .leading, spacing: 5) {
                leading()
                trailing()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
    }
}

struct BillingDisclosure<Heading: View, Detail: View>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    let vi: Bool
    var expandable = true
    @ViewBuilder let heading: () -> Heading
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if expandable {
                Button {
                    withAnimation(reduceMotion ? nil : VAUAnimation.smooth) { expanded.toggle() }
                } label: {
                    HStack(spacing: 10) {
                        heading().frame(maxWidth: .infinity, alignment: .leading)
                        VAUIcon("chevron.right").font(.footnote.weight(.semibold))
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .foregroundStyle(palette.tertiaryInk).accessibilityHidden(true)
                    }
                    .padding(16).contentShape(Rectangle())
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityValue(expanded ? (vi ? "Đã mở" : "Expanded") : (vi ? "Thu gọn" : "Collapsed"))
                if expanded {
                    detail().padding(.horizontal, 16).padding(.bottom, 16).transition(.opacity)
                }
            } else {
                HStack(spacing: 10) {
                    heading().frame(maxWidth: .infinity, alignment: .leading)
                    VAUIcon("chevron.right").font(.footnote.weight(.semibold)).hidden().accessibilityHidden(true)
                }.padding(16)
            }
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(palette.primaryInk)
    }
}

enum InstallmentState: Equatable {
    case empty, paid, settled, pending, overdue, surplus

    init(_ part: TuitionBilling.Installment) {
        if part.remaining > 0 { self = part.isOverdue ? .overdue : .pending }
        else if part.remaining < 0 { self = .surplus }
        else if part.total == 0 && part.courses.isEmpty { self = .empty }
        else if part.total > 0 && !part.courses.isEmpty && part.courses.allSatisfy({ $0.status.lowercased() == "paid" }) { self = .paid }
        else { self = .settled }
    }

    func title(vi: Bool) -> String {
        switch self {
        case .empty: vi ? "Không có khoản thu" : "No charges"
        case .paid: vi ? "Đã đóng đủ" : "Paid in full"
        case .settled: vi ? "Không còn nợ" : "No balance due"
        case .pending: vi ? "Còn phải đóng" : "Amount due"
        case .overdue: vi ? "Quá hạn" : "Overdue"
        case .surplus: vi ? "Đóng dư" : "Overpayment"
        }
    }
}

struct TuitionPlanRows: View {
    @Environment(\.vauPalette) private var palette
    let plan: TuitionBilling.Plan
    let vi: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(vi ? "Lịch đóng học phí" : "Payment schedule").font(.headline)
                .foregroundStyle(palette.primaryInk).accessibilityAddTraits(.isHeader)
            ObsidianCard(padding: 0, cornerRadius: 22) {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        VAUIcon("calendar", role: .row)
                        Text(plan.termName).font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primaryInk).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 8)
                    TicketSeam()
                    ForEach(plan.installments) { part in
                        if part.id != plan.installments.first?.id { ObsidianDivider(inset: 16) }
                        BillingDisclosure(vi: vi, expandable: !part.courses.isEmpty) {
                            summary(part)
                        } detail: {
                            VStack(spacing: 12) {
                                ForEach(part.courses) { course in
                                    Divider()
                                    courseLine(course)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func summary(_ part: TuitionBilling.Installment) -> some View {
        let state = InstallmentState(part)
        let tint: Color = switch state {
        case .paid, .settled: palette.success
        case .empty: palette.secondaryInk
        case .overdue: palette.danger
        case .pending: palette.accentCopper
        case .surplus: palette.accentBlue
        }
        return VStack(alignment: .leading, spacing: 7) {
            BillingPair {
                Text(vi ? "Đợt \(part.id)" : "Installment \(part.id)").font(.headline)
            } trailing: {
                if let due = part.dueDate {
                    Text((vi ? "Hạn " : "Due ") + BillingText.date(due))
                        .font(.footnote.monospacedDigit()).foregroundStyle(palette.secondaryInk)
                }
            }
            BillingPair {
                HStack(spacing: 6) {
                    VAUIcon(state == .empty ? "minus.circle" : (state == .paid || state == .settled ? "checkmark.circle.fill" : "clock"))
                        .accessibilityHidden(true)
                    Text(state.title(vi: vi))
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(tint)
            } trailing: {
                if state == .paid || part.remaining != 0 {
                    Text(BillingText.money(part.remaining == 0 ? part.total : abs(part.remaining)))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
            }
            if (part.remaining > 0 || state == .settled) && part.total > 0 {
                Text((vi ? "Tổng học phí đợt này " : "Installment total ") + BillingText.money(part.total))
                    .font(.footnote).foregroundStyle(palette.secondaryInk)
            }
        }
    }

    private func courseLine(_ course: TuitionBilling.Course) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(course.subjectName).font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Text([course.code, course.classStatusName].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(palette.secondaryInk)
            BillingPair {
                Text(vi ? "Học phí" : "Tuition")
            } trailing: {
                Text(BillingText.money(course.tuition)).monospacedDigit()
            }
            if course.remaining > 0 {
                BillingPair {
                    Text(vi ? "Còn phải đóng" : "Amount due")
                } trailing: { Text(BillingText.money(course.remaining)) }
                .foregroundStyle(palette.accentCopper)
            }
            if let date = course.paidDate {
                Text((vi ? "Đã đóng ngày " : "Paid on ") + BillingText.date(date)).foregroundStyle(palette.success)
            } else if course.status.lowercased() == "paid" {
                Text(vi ? "Đã đóng" : "Paid").foregroundStyle(palette.success)
            } else if let date = course.dueDate {
                Text((vi ? "Hạn đóng " : "Due ") + BillingText.date(date)).foregroundStyle(palette.secondaryInk)
            }
        }.font(.footnote)
    }
}
