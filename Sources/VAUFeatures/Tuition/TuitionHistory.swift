import SwiftUI
import VAUCore
import VAUDesignSystem

struct TuitionHistoryDay: Identifiable {
    let id: String
    var payments: [TuitionBilling.Payment]

    static func groups(_ payments: [TuitionBilling.Payment]) -> [Self] {
        var groups = [Self]()
        var index = [String: Int]()
        for payment in payments {
            let day = BillingText.day(payment.createdAt)
            if let position = index[day] {
                groups[position].payments.append(payment)
            } else {
                index[day] = groups.count
                groups.append(Self(id: day, payments: [payment]))
            }
        }
        return groups
    }
}

struct TuitionHistory: View {
    @Environment(\.vauPalette) private var palette
    let days: [TuitionHistoryDay]
    let vi: Bool
    let select: (TuitionBilling.Payment) -> Void

    var body: some View {
        ForEach(days) { day in
            VStack(alignment: .leading, spacing: 8) {
                Text(day.id).font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(palette.secondaryInk).accessibilityAddTraits(.isHeader)
                LazyVStack(spacing: 0) {
                    ForEach(day.payments) { item in
                        if item.id != day.payments.first?.id { ObsidianDivider(inset: 48) }
                        Button { select(item) } label: {
                            if item.isOpen, let expiry = item.expiry, expiry > Date() {
                                TimelineView(.explicit([Date.now, expiry])) { tick in
                                    row(item, now: tick.date)
                                }
                            } else {
                                row(item, now: .now)
                            }
                        }.buttonStyle(.obsidianPressable)
                    }
                }
                .background(palette.surface, in: .rect(cornerRadius: 20))
            }
        }
    }

    private func row(_ payment: TuitionBilling.Payment, now: Date) -> some View {
        let pending = payment.canPay(at: now)
        let state = BillingText.paymentState(payment)
        let success = ["paid", "cleared"].contains(state)
        let symbol = success ? "checkmark.circle.fill" : pending ? "qrcode"
            : state.hasPrefix("cancel") ? "xmark.circle" : "clock"
        let accent = success ? palette.success : pending ? palette.accentBlue : palette.secondaryInk
        let time = BillingText.time(payment.createdAt)
        return HStack(spacing: 12) {
            VAUIcon(symbol).font(.title3.weight(.medium)).foregroundStyle(accent)
                .frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                BillingPair {
                    Text(BillingText.status(payment, vi: vi, now: now))
                        .font(.subheadline.weight(.medium)).foregroundStyle(accent)
                } trailing: {
                    Text(BillingText.money(payment.amount))
                        .font(.body.weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.primaryInk).lineLimit(1).minimumScaleFactor(0.7)
                }
                BillingPair {
                    Text([time, payment.bankCode ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .monospacedDigit()
                } trailing: {
                    Text("#" + String(payment.id.suffix(6))).monospaced()
                }
                .font(.caption).foregroundStyle(palette.secondaryInk)
            }
            VAUIcon("chevron.right").font(.caption.weight(.medium))
                .foregroundStyle(palette.tertiaryInk).accessibilityHidden(true)
        }
        .padding(.vertical, 16).padding(.horizontal, 14)
        .multilineTextAlignment(.leading).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
