import SwiftUI
import VAUCore
import VAUDesignSystem
#if os(iOS) && canImport(QuickLook)
import QuickLook
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Universal In-App File Preview (QuickLook on iOS + Native Fallback on macOS)

#if os(iOS) && canImport(QuickLook)
struct LMSQuickLookPreview: UIViewControllerRepresentable {
    let fileURL: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(fileURL: fileURL)
    }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {
        if context.coordinator.fileURL != fileURL {
            context.coordinator.fileURL = fileURL
            uiViewController.reloadData()
        }
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var fileURL: URL
        init(fileURL: URL) { self.fileURL = fileURL }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
            fileURL as NSURL
        }
    }
}
#else
struct LMSQuickLookPreview: View {
    @Environment(\.vauPalette) private var palette
    let fileURL: URL

    var body: some View {
        let ext = fileURL.pathExtension.lowercased()
        if ["png", "jpg", "jpeg", "gif", "webp", "heic"].contains(ext),
           let data = try? Data(contentsOf: fileURL),
           let nsImg = NSImage(data: data)
        {
            ScrollView([.horizontal, .vertical]) {
                Image(nsImage: nsImg)
                    .resizable()
                    .scaledToFit()
                    .padding()
            }
        } else if ["txt", "md", "json", "csv", "c", "cpp", "h", "py", "swift", "js", "ts", "html", "xml", "sql"].contains(ext),
                  let text = try? String(contentsOf: fileURL, encoding: .utf8)
        {
            ScrollView {
                Text(text)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(palette.primaryInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .textSelection(.enabled)
            }
        } else {
            VStack(spacing: VAUSpacing.md) {
                Image(systemName: "doc.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(palette.accentBlue)
                Text(fileURL.lastPathComponent)
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)
                    .multilineTextAlignment(.center)
                ShareLink(item: fileURL) {
                    Label("Mở hoặc chia sẻ tệp", systemImage: "square.and.arrow.up")
                        .vauTextStyle(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(palette.accentBlue, in: Capsule())
                }
            }
            .padding(VAUSpacing.xl)
        }
    }
}
#endif
