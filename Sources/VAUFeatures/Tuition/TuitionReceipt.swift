import SwiftUI
import VAUCore
import VAUDesignSystem

struct TuitionReceiptEvent: Identifiable {
    enum Kind { case created, paid, cleared, cancelled, expires, originalExpiry }
    let id: Kind
    let timestamp: String

    func title(vi: Bool) -> String {
        switch id {
        case .created: vi ? "Khởi tạo" : "Created"
        case .paid: vi ? "Thanh toán" : "Paid"
        case .cleared: vi ? "Đối soát" : "Cleared"
        case .cancelled: vi ? "Đã hủy" : "Cancelled"
        case .expires: vi ? "Hạn mã QR" : "QR expiry"
        case .originalExpiry: vi ? "Hạn QR ban đầu" : "Original QR expiry"
        }
    }

    static func events(for payment: TuitionBilling.Payment) -> [Self] {
        var result = [Self(id: .created, timestamp: payment.createdAt)]
        let state = BillingText.paymentState(payment)
        let cancelled = state == "cancelled" || state == "canceled"
        if let paid = payment.paidAt {
            result.append(Self(id: .paid, timestamp: paid))
        }
        if let cleared = payment.clearedAt {
            result.append(Self(id: .cleared, timestamp: cleared))
        }
        if cancelled, let changed = payment.statusChangedAt {
            result.append(Self(id: .cancelled, timestamp: changed))
        }
        if let expiry = payment.expiresAt, state != "paid", state != "cleared",
           payment.paidAt == nil, payment.clearedAt == nil {
            result.append(Self(id: cancelled ? .originalExpiry : .expires, timestamp: expiry))
        }
        return result
    }
}

struct TuitionReceiptHeader: View {
    @Environment(\.vauPalette) private var palette
    let payment: TuitionBilling.Payment
    let vi: Bool
    let now: Date

    private var indicator: (symbol: String, color: Color) {
        switch BillingText.paymentState(payment) {
        case "cleared", "paid": return ("checkmark.circle.fill", palette.success)
        case "cancelled", "canceled": return ("xmark.circle.fill", palette.accentCopper)
        case "expired": return ("clock.badge.xmark", palette.accentCopper)
        case "qrgenerated" where (payment.expiry ?? .distantFuture) <= now:
            return ("clock.badge.xmark", palette.accentCopper)
        default: return ("clock.fill", palette.accentBlue)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                VAUSchoolLogo(height: 24).fixedSize()
                Spacer(minLength: 0)
                Text(BillingText.displayInstant(payment.createdAt) == nil ? "—" : BillingText.day(payment.createdAt))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.secondaryInk)
            }
            Text(BillingText.money(payment.amount))
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .padding(.top, 17)
            HStack(spacing: 6) {
                VAUIcon(indicator.symbol).accessibilityHidden(true)
                Text(BillingText.status(payment, vi: vi, now: now))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(indicator.color)
            .padding(.top, 6)
        }
        .foregroundStyle(palette.primaryInk)
        .padding(.vertical, 18)
        .overlay(alignment: .bottom) { Divider() }
        .padding(.horizontal, 20)
    }
}

struct TuitionReceiptDetails: View {
    @Environment(\.vauPalette) private var palette
    let payment: TuitionBilling.Payment
    let vi: Bool
    let copy: (String) async -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if let bank = payment.bankCode, !bank.isEmpty {
                    BillingPair {
                        Label(vi ? "Ngân hàng" : "Bank", systemImage: "building.columns")
                            .foregroundStyle(palette.secondaryInk)
                    } trailing: {
                        Text(bank).fontWeight(.semibold)
                    }
                    .padding(.vertical, 10)
                }
                if payment.accountNumber == payment.id {
                    reference(vi ? "Mã giao dịch và số tài khoản" : "Reference and account", payment.id)
                } else {
                    reference(vi ? "Mã giao dịch" : "Transaction ID", payment.id)
                    if let account = payment.accountNumber, !account.isEmpty {
                        reference(vi ? "Số tài khoản" : "Account number", account)
                    }
                }
                if let value = payment.actualAmount {
                    BillingPair {
                        Text(vi ? "Thực nhận" : "Received").foregroundStyle(palette.secondaryInk)
                    } trailing: {
                        Text(BillingText.money(value)).fontWeight(.semibold).monospacedDigit()
                    }.padding(.vertical, 8)
                }
                if let number = payment.receiptNumber, !number.isEmpty {
                    reference(vi ? "Số biên lai" : "Receipt number", number)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
            TicketSeam()
            timeline.padding(.horizontal, 20).padding(.top, 5).padding(.bottom, 12)
        }
        .foregroundStyle(palette.primaryInk)
        .font(.subheadline)
    }

    private func reference(_ label: String, _ value: String) -> some View {
        ReceiptReference(label: label, value: value, vi: vi, copy: copy)
    }

    private var timeline: some View {
        let events = TuitionReceiptEvent.events(for: payment)
        return VStack(spacing: 0) {
            ForEach(events) { event in
                let color: Color = switch event.id {
                case .paid, .cleared: palette.success
                case .cancelled: palette.accentCopper
                case .expires: palette.accentBlue
                default: palette.secondaryInk
                }
                HStack(spacing: 11) {
                    Circle()
                        .fill(event.id == .originalExpiry ? palette.surface : color)
                        .strokeBorder(color, lineWidth: 1.4)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    BillingPair {
                        Text(event.title(vi: vi)).foregroundStyle(palette.secondaryInk)
                    } trailing: {
                        Text(BillingText.receiptTime(event.timestamp, relativeTo: payment.createdAt))
                            .font(.system(.subheadline, design: .monospaced, weight: .medium))
                    }
                    .padding(.vertical, 8)
                }
                .background {
                    GeometryReader { proxy in
                        let mid = proxy.size.height / 2
                        Path { p in
                            p.move(to: CGPoint(x: 4, y: events.first?.id == event.id ? mid : 0))
                            p.addLine(to: CGPoint(x: 4, y: events.last?.id == event.id ? mid : proxy.size.height))
                        }.stroke(palette.tertiaryInk.opacity(0.45), lineWidth: 1)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct ReceiptReference: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copied = false
    @State private var taps = 0
    let label: String
    let value: String
    let vi: Bool
    let copy: (String) async -> Void

    var body: some View {
        Button {
            Task {
                await copy(value)
                taps += 1
            }
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(label).font(.footnote).foregroundStyle(palette.secondaryInk)
                    Text(value)
                        .font(.system(.body, design: .monospaced, weight: .medium))
                        .foregroundStyle(palette.primaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                VAUIcon(copied ? "checkmark" : "doc.on.doc")
                    .font(.body).foregroundStyle(copied ? palette.success : palette.accentBlue)
                    .frame(width: 24)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 8)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable)
        .accessibilityLabel((vi ? "Sao chép " : "Copy ") + label)
        .accessibilityValue(copied ? (vi ? "Đã sao chép" : "Copied") : value)
        .animation(reduceMotion ? nil : VAUAnimation.snappy, value: copied)
        .task(id: taps) {
            guard taps > 0 else { return }
            copied = true
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copied = false }
        }
    }
}
