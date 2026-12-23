import SwiftUI
import VAUCore
import VAUDesignSystem
#if os(iOS)
import SafariServices
#endif

enum TuitionPortal: String, Identifiable {
    case home
    case installments = "course-installment-payment"
    case debt = "debt-lookup"
    case transactions

    static let services: [Self] = [.installments, .debt, .transactions]

    var id: Self { self }
    var url: URL {
        let portal = AppEnvironment.production.portalBaseURL
        return self == .home ? portal : portal.appending(path: "tuition").appending(component: rawValue)
    }

    var symbol: String {
        switch self {
        case .home: "safari"
        case .installments: "calendar.badge.clock"
        case .debt: "doc.text.magnifyingglass"
        case .transactions: "clock.arrow.circlepath"
        }
    }

    func title(_ language: AppLanguage) -> String {
        switch self {
        case .home: language == .vi ? "Mở cổng sinh viên VAU" : "Open the VAU student portal"
        case .installments: language == .vi ? "Đóng học phí theo đợt" : "Installment payments"
        case .debt: language == .vi ? "Tra cứu công nợ" : "Debt lookup"
        case .transactions: language == .vi ? "Lịch sử giao dịch" : "Transaction history"
        }
    }
}

struct TuitionPortalLinks: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var destination: TuitionPortal?
    let language: AppLanguage
    var showHome = false
    let onReturn: () -> Void

    var body: some View {
        let pages: [TuitionPortal] = (showHome ? [.home] : []) + TuitionPortal.services
        ObsidianCard(padding: 0, cornerRadius: 20) {
            VStack(spacing: 0) {
                ForEach(pages) { page in
                    if page != pages.first { ObsidianDivider(inset: 52) }
                    Button {
                        destination = page
                        #if !os(iOS)
                        openURL(page.url)
                        #endif
                    } label: {
                        HStack(spacing: 12) {
                            VAUIcon(page.symbol, role: .row)
                            Text(page.title(language))
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            VAUIcon("arrow.up.right")
                                .font(.footnote)
                                .foregroundStyle(palette.tertiaryInk)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(minHeight: 54)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.obsidianPressable)
                    .accessibilityHint(language == .vi ? "Mở cổng sinh viên VAU" : "Opens the VAU portal")
                }
            }
        }
        #if os(iOS)
        .sheet(item: $destination, onDismiss: onReturn) { page in
            TuitionBrowser(url: page.url).ignoresSafeArea()
        }
        #else
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, destination != nil {
                destination = nil
                onReturn()
            }
        }
        #endif
    }
}

#if os(iOS)
private struct TuitionBrowser: UIViewControllerRepresentable {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let browser = SFSafariViewController(url: url)
        browser.delegate = context.coordinator
        return browser
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
            dismiss()
        }
    }
}
#endif
