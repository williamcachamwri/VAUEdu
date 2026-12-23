import SwiftUI
import VAUCore
import VAUDesignSystem

struct TuitionPaymentSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @State private var confirmCancel = false
    let model: TuitionBillingStore
    let bridge: any PlatformBridge
    let vi: Bool
    let navigate: (TuitionTab) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                if let payment = model.detail {
                    VStack(spacing: 18) {
                        if model.detailVerified, model.detailError == nil, payment.isSuccessfulReceipt {
                            TuitionSuccessView(payment: payment, profile: model.receiptProfile,
                                               lines: model.receiptLines, vi: vi, checking: model.checking,
                                               copy: { value in
                                await bridge.copyToClipboard(value)
                                await bridge.triggerHaptic(.lightImpact)
                            }, refresh: {
                                Task { await model.check(id: payment.id) }
                            }, navigate: { target in
                                navigate(target)
                                dismiss()
                            })
                        } else if payment.isSuccessfulReceipt && model.detailError == nil {
                            ProgressView(vi ? "Đang kiểm tra giao dịch…" : "Checking payment…")
                                .frame(maxWidth: .infinity, minHeight: 240)
                        } else {
                            ObsidianCard(padding: 0, cornerRadius: 24) {
                                VStack(spacing: 0) {
                                    let now = Date.now
                                    let ticks = [now] + [payment.expiry].compactMap { $0 }.filter { $0 > now }
                                    TimelineView(.explicit(ticks)) { tick in
                                        TuitionReceiptHeader(payment: payment, vi: vi, now: tick.date)
                                    }
                                    if let issue = model.detailError {
                                        Text(issue == "uncertain"
                                             ? (vi ? "Chưa xác nhận được yêu cầu hủy. Hãy kiểm tra lại trạng thái." : "Cancellation unconfirmed. Check status again.")
                                             : (vi ? "Chưa xác minh được giao dịch. Kiểm tra lại trước khi thanh toán." : "Unable to verify this payment. Check again before paying."))
                                            .foregroundStyle(palette.danger).font(.subheadline).padding(16)
                                    } else if payment.isOpen {
                                        if model.detailVerified && !model.writing {
                                            TuitionPaymentQR(payment: payment, bridge: bridge, vi: vi)
                                                .padding(.top, 18).padding(.horizontal, 12)
                                        } else if !model.writing {
                                            ProgressView().frame(height: 120)
                                        }
                                    }
                                    TuitionReceiptDetails(payment: payment, vi: vi) { value in
                                        await bridge.copyToClipboard(value)
                                        await bridge.triggerHaptic(.lightImpact)
                                    }
                                }
                            }
                            Button {
                                Task { await model.check(id: payment.id) }
                            } label: {
                                HStack(spacing: 8) {
                                    if model.checking {
                                        ProgressView().controlSize(.small).tint(palette.accentBlue)
                                    } else {
                                        VAUIcon("arrow.clockwise")
                                    }
                                    Text(vi ? "Kiểm tra trạng thái" : "Check status")
                                }
                                .font(.body.weight(.medium))
                                .foregroundStyle(palette.accentBlue)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(palette.surface, in: Capsule())
                            }
                            .buttonStyle(.obsidianPressable)
                            .disabled(model.checking || model.writing)
                            if model.detailVerified && payment.isOpen && model.detailError == nil {
                                Button(vi ? "Hủy mã thanh toán" : "Cancel payment QR", role: .destructive) { confirmCancel = true }
                                    .disabled(model.writing || model.checking)
                                    .confirmationDialog(vi ? "Hủy mã thanh toán?" : "Cancel payment QR?",
                                                        isPresented: $confirmCancel, titleVisibility: .visible) {
                                        Button(vi ? "Xác nhận hủy mã" : "Cancel QR", role: .destructive) {
                                            Task { await model.cancel() }
                                        }
                                        Button(vi ? "Giữ mã" : "Keep QR", role: .cancel) {}
                                    } message: {
                                        Text(payment.id + " · " + BillingText.money(payment.amount))
                                    }
                            }
                            if model.writing { ProgressView() }
                        }
                    }
                    .padding(VAUSpacing.screenHorizontal)
                    .privacySensitive()
                    .task(id: phase) {
                        guard phase == .active else { return }
                        await model.check(id: payment.id)
                        while !Task.isCancelled, model.detailError == nil,
                              model.detail?.canPay(at: .now) == true {
                            do { try await Task.sleep(for: .seconds(5)) } catch { return }
                            guard !Task.isCancelled, !confirmCancel else { continue }
                            await model.check(id: payment.id)
                        }
                    }
                }
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(vi ? "Chi tiết giao dịch" : "Transaction details")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(vi ? "Xong" : "Done") { dismiss() }.disabled(model.writing)
                }
            }
        }
    }
}

private struct TuitionPaymentQR: View {
    @Environment(\.vauPalette) private var palette
    let payment: TuitionBilling.Payment
    let bridge: any PlatformBridge
    let vi: Bool
    @State private var image: Image?
    @State private var failed = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            if payment.canPay(at: tick.date), let expiry = payment.expiry {
                VStack(spacing: 12) {
                    if let image {
                        image.interpolation(.none).resizable().scaledToFit()
                            .frame(maxWidth: 236).padding(16)
                            .background(.white, in: .rect(cornerRadius: 18))
                            .accessibilityLabel(vi ? "Mã QR thanh toán" : "Payment QR")
                    } else if failed {
                        Text(vi ? "Chưa có mã QR. Kiểm tra lại trạng thái." : "QR unavailable. Check payment status.")
                    } else { ProgressView() }
                    let remaining = max(0, Int(ceil(expiry.timeIntervalSince(tick.date))))
                    HStack(spacing: 8) {
                        VAUIcon("timer")
                        Text(vi ? "Mã hết hạn sau" : "QR expires in").fixedSize(horizontal: false, vertical: true)
                        Text(String(format: "%02d:%02d", remaining / 60, remaining % 60))
                            .fontWeight(.semibold).monospacedDigit().fixedSize()
                    }
                    .font(.subheadline)
                    .foregroundStyle(remaining <= 60 ? palette.accentCopper : palette.primaryInk)
                    .accessibilityElement(children: .combine)
                }
            } else {
                Text(vi ? "Không thể sử dụng mã này. Hãy kiểm tra trạng thái." : "This code is unavailable. Check payment status.")
            }
        }
        .task(id: payment.qrString ?? payment.qrImageBase64) {
            failed = false
            image = nil
            guard payment.canPay(at: .now) else { return }
            var data: Data?
            if let payload = payment.qrString, !payload.isEmpty {
                data = await bridge.generateQRCodePNGData(payload: payload, pixelSize: 768)
            } else if let encoded = payment.qrImageBase64 {
                data = Data(base64Encoded: String(encoded.split(separator: ",").last ?? ""))
            }
            guard !Task.isCancelled else { return }
            if let data {
                #if canImport(UIKit)
                image = UIImage(data: data).map(Image.init(uiImage:))
                #elseif canImport(AppKit)
                image = NSImage(data: data).map(Image.init(nsImage:))
                #endif
            }
            failed = image == nil
        }
    }
}
