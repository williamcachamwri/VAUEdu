import SwiftUI
import VAUCore
import VAUDesignSystem

extension TuitionBilling.Payment {
    var isSuccessfulReceipt: Bool {
        return ["paid", "cleared"].contains(BillingText.paymentState(self))
    }
}

struct TuitionSuccessView: View {
    @Environment(\.vauPalette) private var palette
    let payment: TuitionBilling.Payment
    let profile: StudentSummaryProfile?
    let lines: [TuitionBilling.ReceiptLine]
    let vi: Bool
    let checking: Bool
    let copy: (String) async -> Void
    let refresh: () -> Void
    let navigate: (TuitionTab) -> Void
    var animateSeal = true

    var body: some View {
        VStack(spacing: 16) {
            ObsidianCard(padding: 0, cornerRadius: 24) {
                VStack(spacing: 0) {
                    SuccessSummary(payment: payment, vi: vi, copy: copy, animate: animateSeal)
                    TicketSeam()
                    VStack(spacing: 0) {
                        reference(vi ? "Mã giao dịch" : "Transaction ID", payment.id)
                        if let bank = payment.bankCode, !bank.isEmpty {
                            ReceiptPair(title: vi ? "Ngân hàng" : "Bank", value: bank)
                        }
                        if let account = payment.accountNumber, !account.isEmpty {
                            reference(vi ? "STK định danh" : "Account no.", account)
                        }
                        if let amount = payment.actualAmount, amount != payment.amount {
                            ReceiptPair(title: vi ? "Thực nhận" : "Received", value: BillingText.money(amount))
                        }
                    }.padding(.horizontal, 18).padding(.vertical, 6)
                    Divider().padding(.horizontal, 18)
                    TuitionReceiptTools(payment: payment, vi: vi)
                }
            }

            ObsidianCard(padding: 0, cornerRadius: 20) {
                VStack(spacing: 0) {
                    if !lines.isEmpty {
                        ReceiptFold(symbol: "list.bullet", title: vi ? "Khoản thu" : "Charges",
                                    summary: "\(lines.count)", vi: vi) {
                            VStack(spacing: 14) {
                                ForEach(lines.indices, id: \.self) { index in
                                    let line = lines[index]
                                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                                        Text(line.name).fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 0)
                                        Text(BillingText.money(line.amount)).fontWeight(.medium)
                                            .monospacedDigit().layoutPriority(1)
                                    }
                                    .font(.subheadline)
                                }
                            }.multilineTextAlignment(.leading)
                        }
                        Divider().padding(.leading, 50)
                    }
                    ReceiptFold(symbol: "person", title: vi ? "Sinh viên" : "Student",
                                summary: payment.studentCode, vi: vi) {
                        if let profile, profile.trimmedStudentCode == payment.studentCode {
                            studentFields(profile)
                        } else {
                            ReceiptPair(title: vi ? "Mã sinh viên" : "Student ID", value: payment.studentCode)
                        }
                    }
                    Divider().padding(.leading, 50)
                    ReceiptFold(symbol: "clock.arrow.circlepath", title: vi ? "Đối soát" : "Reconciliation",
                                summary: reconciliation, vi: vi) {
                        VStack(spacing: 0) {
                            ForEach(TuitionReceiptEvent.events(for: payment)) { event in
                                ReceiptPair(title: event.title(vi: vi), value: BillingText.receiptTime(event.timestamp))
                            }
                            Button(action: refresh) {
                                HStack(spacing: 7) {
                                    if checking { ProgressView().controlSize(.small) }
                                    else { VAUIcon("arrow.clockwise") }
                                    Text(vi ? "Kiểm tra trạng thái" : "Check status")
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(palette.accentBlue)
                            }
                            .buttonStyle(.obsidianPressable).disabled(checking)
                        }
                    }
                }
            }
            Button { navigate(.installments) } label: {
                Text(vi ? "Giao dịch khác" : "New payment")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(palette.canvas).background(palette.primaryInk, in: Capsule())
            }
            .buttonStyle(.obsidianPressable)
            HStack(spacing: 16) {
                Button(vi ? "Tra cứu công nợ" : "View debts") { navigate(.debt) }
                Divider().frame(height: 16)
                Button(vi ? "Lịch sử giao dịch" : "Payment history") { navigate(.transactions) }
            }
            .frame(minHeight: 44).font(.subheadline.weight(.medium))
            .foregroundStyle(palette.accentBlue).buttonStyle(.obsidianPressable)
        }
        .foregroundStyle(palette.primaryInk)
    }

    private var reconciliation: String {
        if payment.clearedAt != nil || payment.isCleared == true || BillingText.paymentState(payment) == "cleared" {
            return vi ? "Đã đối soát" : "Cleared"
        }
        return vi ? "Chi tiết" : "Details"
    }

    private func studentFields(_ profile: StudentSummaryProfile) -> some View {
        VStack(spacing: 0) {
            ReceiptPair(title: vi ? "Họ tên" : "Name", value: profile.fullName)
            ReceiptPair(title: vi ? "Lớp" : "Class", value: profile.className)
            ReceiptPair(title: vi ? "Khoa" : "Faculty", value: profile.faculty)
            ReceiptPair(title: vi ? "Ngành" : "Major", value: profile.major)
        }
    }

    private func reference(_ label: String, _ value: String) -> some View {
        SuccessReference(title: label, value: value, vi: vi, copy: copy)
    }
}

struct SuccessSummary: View {
    @Environment(\.vauPalette) private var palette
    let payment: TuitionBilling.Payment
    let vi: Bool
    let copy: (String) async -> Void
    var animate = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VAUSchoolLogo(height: 22).fixedSize()
                Spacer(minLength: 0)
                if let number = payment.receiptNumber, !number.isEmpty {
                    SuccessReference(title: vi ? "Phiếu thu" : "Receipt", value: number,
                                     vi: vi, copy: copy, compact: true)
                } else {
                    ReceiptCaption(vi: vi)
                }
            }
            ReceiptSeal(animate: animate).padding(.top, 6)
            Text(vi ? "Thanh toán thành công" : "Payment successful")
                .font(.headline).foregroundStyle(palette.success).padding(.top, 13)
            Text(BillingText.money(payment.amount))
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .padding(.top, 5)
            if let date = payment.paidAt, BillingText.displayInstant(date) != nil {
                Text(BillingText.receiptTime(date))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(palette.secondaryInk)
                    .padding(.top, 6)
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(palette.primaryInk)
        .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 20)
    }
}

struct ReceiptSeal: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false
    let animate: Bool

    var body: some View {
        let visible = drawn || reduceMotion || !animate
        ZStack {
            SealEdge().fill(palette.success.opacity(0.16))
            Circle().fill(palette.success).padding(7)
            Path { path in
                path.move(to: CGPoint(x: 21, y: 33))
                path.addLine(to: CGPoint(x: 30, y: 42))
                path.addLine(to: CGPoint(x: 46, y: 24))
            }
            .trim(from: 0, to: visible ? 1 : 0)
            .stroke(palette.surface, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.29).delay(0.1), value: drawn)
        }
        .frame(width: 66, height: 66)
        .scaleEffect(visible ? 1 : 0.78)
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.23), value: drawn)
        .onAppear { drawn = true }
        .accessibilityHidden(true)
    }

    nonisolated private struct SealEdge: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            for i in 0...144 {
                let angle = CGFloat(i) * .pi / 72
                let radius = rect.width / 2 - 1.4 * (1 - cos(12 * angle))
                let point = CGPoint(x: rect.midX + radius * cos(angle), y: rect.midY + radius * sin(angle))
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            return path
        }
    }
}

struct ReceiptPair: View {
    @Environment(\.vauPalette) private var palette
    let title: String
    let value: String

    var body: some View {
        if !value.isEmpty && value != "--" {
            BillingPair {
                Text(title).foregroundStyle(palette.secondaryInk)
            } trailing: {
                Text(value).fontWeight(.medium).monospacedDigit().foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline).padding(.vertical, 9)
            .accessibilityElement(children: .combine)
        }
    }
}

private struct ReceiptCaption: View {
    @Environment(\.vauPalette) private var palette
    let vi: Bool

    var body: some View {
        Text(vi ? "HỌC PHÍ" : "TUITION").tracking(1.4)
            .font(.caption2.weight(.semibold)).foregroundStyle(palette.secondaryInk)
    }
}

private struct SuccessReference: View {
    @Environment(\.vauPalette) private var palette
    @State private var taps = 0
    @State private var copied = false
    let title: String
    let value: String
    let vi: Bool
    let copy: (String) async -> Void
    var compact = false

    var body: some View {
        Button {
            Task {
                await copy(value)
                taps += 1
            }
        } label: {
            HStack(spacing: 6) {
                if compact {
                    VStack(alignment: .trailing, spacing: 3) {
                        ReceiptCaption(vi: vi)
                        Text(copied ? (vi ? "Đã sao chép" : "Copied") : title + " " + value)
                            .font(.footnote.weight(.medium).monospacedDigit())
                            .foregroundStyle(copied ? palette.success : palette.primaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }.multilineTextAlignment(.trailing)
                } else {
                    ReceiptPair(title: title, value: value)
                    VAUIcon(copied ? "checkmark" : "doc.on.doc").font(.footnote)
                        .foregroundStyle(copied ? palette.success : palette.accentBlue)
                        .frame(width: 17)
                }
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable)
        .accessibilityLabel((vi ? "Sao chép " : "Copy ") + title)
        .accessibilityValue(copied ? (vi ? "Đã sao chép" : "Copied") : value)
        .task(id: taps) {
            guard taps > 0 else { return }
            copied = true
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copied = false }
        }
    }
}

private struct ReceiptFold<Detail: View>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open = false
    let symbol: String
    let title: String
    let summary: String
    let vi: Bool
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : VAUAnimation.smooth) { open.toggle() }
            } label: {
                HStack(spacing: 11) {
                    VAUIcon(symbol, role: .row).frame(width: 21)
                    BillingPair {
                        Text(title).fontWeight(.medium)
                    } trailing: {
                        Text(summary).foregroundStyle(palette.secondaryInk).monospacedDigit()
                    }
                    VAUIcon("chevron.right").font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(open ? 90 : 0)).foregroundStyle(palette.tertiaryInk)
                        .accessibilityHidden(true)
                }
                .font(.subheadline)
                .padding(.horizontal, 18).padding(.vertical, 15).contentShape(Rectangle())
            }
            .buttonStyle(.obsidianPressable)
            .accessibilityValue(open ? (vi ? "Đã mở" : "Expanded") : (vi ? "Đã thu gọn" : "Collapsed"))
            if open {
                detail().padding(.horizontal, 18).padding(.bottom, 16).transition(.opacity)
            }
        }
    }
}
