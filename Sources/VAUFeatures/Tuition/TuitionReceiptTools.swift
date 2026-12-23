import SwiftUI
import UniformTypeIdentifiers
import ImageIO
import VAUCore
import VAUDesignSystem

/// A compact copy, with neither student profile nor account/QR payload.
struct TuitionReceiptExport: Sendable {
    let amount: Decimal
    let number: String?
    let reference: String?
    let bank: String?
    let date: String?
    let cleared: String?
    let vi: Bool

    init?(_ payment: TuitionBilling.Payment, vi: Bool) {
        guard payment.isSuccessfulReceipt else { return nil }
        self.vi = vi
        amount = payment.amount
        number = payment.receiptNumber
        reference = payment.id == payment.accountNumber ? nil : payment.id
        bank = payment.bankCode
        date = payment.paidAt
        cleared = payment.clearedAt
    }

    enum ExportError: Error { case rendering }

    @MainActor
    func data(pdf: Bool) throws -> Data {
        let page = VStack(spacing: 0) {
            HStack {
                VAUSchoolLogo(height: 24)
                Spacer()
                Text(vi ? "HỌC PHÍ" : "TUITION").tracking(1.4).font(.caption.bold())
            }
            ReceiptSeal(animate: false).padding(.top, 12)
            Text(vi ? "Thanh toán thành công" : "Payment successful")
                .font(.headline).foregroundStyle(VAUColorTokens.daylight.success).padding(.top, 12)
            Text(BillingText.money(amount))
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.5).padding(.top, 6)
            Divider().padding(.vertical, 18)
            if let number { ReceiptPair(title: vi ? "Số phiếu thu" : "Receipt", value: number) }
            if let reference { ReceiptPair(title: vi ? "Mã giao dịch" : "Transaction ID", value: reference) }
            if let bank { ReceiptPair(title: vi ? "Ngân hàng" : "Bank", value: bank) }
            if let date { ReceiptPair(title: vi ? "Thanh toán" : "Paid", value: BillingText.receiptTime(date)) }
            if let cleared { ReceiptPair(title: vi ? "Đối soát" : "Cleared", value: BillingText.receiptTime(cleared)) }
            Divider().padding(.vertical, 16)
            Text(vi ? "Bản tóm tắt giao dịch từ VAU Edu" : "Transaction summary from VAU Edu")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(26).frame(width: 410).fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(VAUColorTokens.daylight.primaryInk).background(.white)
        .environment(\.vauPalette, .daylight).environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: page)
        renderer.scale = 3
        renderer.isOpaque = true
        let bytes = NSMutableData()
        if pdf {
            renderer.render(rasterizationScale: 3) { size, draw in
                var box = CGRect(origin: .zero, size: size)
                guard let consumer = CGDataConsumer(data: bytes),
                      let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return }
                context.beginPDFPage(nil)
                draw(context)
                context.endPDFPage()
                context.closePDF()
            }
        } else {
            guard let image = renderer.cgImage,
                  let writer = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
            else { throw ExportError.rendering }
            CGImageDestinationAddImage(writer, image, nil)
            guard CGImageDestinationFinalize(writer) else { throw ExportError.rendering }
        }
        guard bytes.length > 0 else { throw ExportError.rendering }
        return bytes as Data
    }
}

nonisolated private struct ReceiptImage: Transferable {
    let summary: TuitionReceiptExport
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { image in
            try await image.summary.data(pdf: false)
        }.suggestedFileName("VAU-Edu.png")
    }
}

nonisolated private struct ReceiptFile: FileDocument {
    static var readableContentTypes: [UTType] { [.png, .pdf] }
    let bytes: Data
    init(_ data: Data) { bytes = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

struct TuitionReceiptTools: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dynamicTypeSize) private var size
    @State private var file: ReceiptFile?
    @State private var exporting = false
    @State private var failed = false
    @State private var type = UTType.png
    let payment: TuitionBilling.Payment
    let vi: Bool

    var body: some View {
        if let summary = TuitionReceiptExport(payment, vi: vi) {
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                Button { save(summary, pdf: false) } label: {
                    action("photo", title: vi ? "Lưu ảnh" : "Save image")
                }
                Button { save(summary, pdf: true) } label: {
                    action("doc.text", title: vi ? "Lưu PDF" : "Save PDF")
                }
                ShareLink(item: ReceiptImage(summary: summary), preview: SharePreview(vi ? "Học phí VAU" : "VAU tuition")) {
                    action("square.and.arrow.up", title: vi ? "Chia sẻ" : "Share")
                }
            }
            .padding(.vertical, 10).padding(.horizontal, 6)
            .buttonStyle(.obsidianPressable)
            .fileExporter(isPresented: $exporting, document: file, contentType: type,
                          defaultFilename: "VAU-Edu") { (result: Result<URL, Error>) in
                file = nil
                if case .failure = result { failed = true }
            }
            .onChange(of: exporting) { _, active in
                if !active { file = nil }
            }
            .alert(vi ? "Không thể lưu biên nhận" : "Unable to save receipt", isPresented: $failed) {
                Button(vi ? "Đóng" : "Close", role: .cancel) {}
            }
        }
    }

    private func action(_ symbol: String, title: String) -> some View {
        VStack(spacing: 6) {
            VAUIcon(symbol).font(.body.weight(.medium)).foregroundStyle(palette.accentBlue)
            Text(title).font(.footnote.weight(.medium)).foregroundStyle(palette.primaryInk)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(Rectangle())
    }

    private func save(_ summary: TuitionReceiptExport, pdf: Bool) {
        do {
            file = try ReceiptFile(summary.data(pdf: pdf))
            type = pdf ? .pdf : .png
            exporting = true
        } catch { failed = true }
    }
}
