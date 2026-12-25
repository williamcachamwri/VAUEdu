import SwiftUI
import VAUCore
import VAUDesignSystem

enum BillingText {
    static func money(_ value: Decimal) -> String {
        value.formatted(.currency(code: "VND").locale(Locale(identifier: "vi_VN")))
    }

    private static let school: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt
        return calendar
    }()

    // The payment ledger also sends local wall times without an offset.
    // This interpretation is for display only, never QR validity or payment actions.
    static func displayInstant(_ raw: String) -> Date? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let instant = TuitionBilling.instant(text) { return instant }
        guard text.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?/) != nil else {
            return nil
        }
        return TuitionBilling.instant(text.replacingOccurrences(of: " ", with: "T") + "+07:00")
    }

    static func receiptTime(_ raw: String, relativeTo creation: String? = nil) -> String {
        guard let instant = displayInstant(raw) else { return "—" }
        let clock = String(format: "%02d:%02d:%02d", school.component(.hour, from: instant),
                           school.component(.minute, from: instant), school.component(.second, from: instant))
        if let creation, day(raw) == day(creation) { return clock }
        return clock + " · " + day(raw)
    }

    static func day(_ raw: String) -> String {
        if let date = displayInstant(raw) {
            return String(format: "%02d/%02d/%04d", school.component(.day, from: date),
                          school.component(.month, from: date), school.component(.year, from: date))
        }
        let parts = raw.split(separator: "-")
        return parts.count == 3 && raw.count == 10 ? parts.reversed().joined(separator: "/") : raw
    }

    static func time(_ raw: String) -> String {
        guard let date = displayInstant(raw) else { return "" }
        return String(format: "%02d:%02d", school.component(.hour, from: date), school.component(.minute, from: date))
    }

    static func date(_ raw: String) -> String {
        let clock = time(raw)
        return clock.isEmpty ? day(raw) : clock + " · " + day(raw)
    }

    static func paymentState(_ item: TuitionBilling.Payment) -> String {
        let status = item.status.lowercased()
        if item.isCancelled == true { return "cancelled" }
        guard status == "qrgenerated" else { return status }
        if item.isCleared == true || item.clearedAt != nil { return "cleared" }
        if item.isPaid == true || item.paidAt != nil { return "paid" }
        return status
    }

    static func status(_ item: TuitionBilling.Payment, vi: Bool, now: Date = .now) -> String {
        switch paymentState(item) {
        case "paid": return vi ? "Đã thanh toán" : "Paid"
        case "cleared": return vi ? "Đã đối soát" : "Cleared"
        case "cancelled", "canceled": return vi ? "Đã hủy" : "Cancelled"
        case "expired": return vi ? "Hết hạn" : "Expired"
        case "qrgenerated":
            if let expiry = item.expiry, expiry <= now { return vi ? "QR hết hạn" : "QR expired" }
            return vi ? "Chờ thanh toán" : "Awaiting payment"
        default: return item.status
        }
    }
}

enum TuitionTab: CaseIterable {
    case installments, extensions, debt, transactions

    func label(vi: Bool) -> String {
        switch self {
        case .installments: vi ? "Đợt đóng" : "Plan"
        case .extensions: vi ? "Gia hạn" : "Extend"
        case .debt: vi ? "Công nợ" : "Debts"
        case .transactions: vi ? "Giao dịch" : "History"
        }
    }

    var portal: TuitionPortal? {
        switch self {
        case .installments: .installments
        case .extensions: nil
        case .debt: .debt
        case .transactions: .transactions
        }
    }
}

struct TuitionBillingView: View {
    @Environment(\.vauPalette) var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State var model: TuitionBillingStore
    @Environment(\.dynamicTypeSize) var typeSize
    @State private var tab = TuitionTab.installments
    @State private var receiptDestination: TuitionTab?
    @State var semester: Int?
    @State var onlyDue = false
    @State var confirming = false
    let extensions: TuitionStore
    let bridge: any PlatformBridge
    let language: AppLanguage
    var vi: Bool { language == .vi }

    init(repository: any StudentDataRepository, extensions: TuitionStore,
         bridge: any PlatformBridge, language: AppLanguage) {
        _model = State(initialValue: TuitionBillingStore(repository: repository))
        self.extensions = extensions
        self.bridge = bridge
        self.language = language
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: VAUSpacing.sm) {
                HStack {
                    FlightHeading(vi ? "Học phí" : "Tuition", route: .tuition)
                    Link(destination: (tab.portal ?? .home).url) {
                        VAUIcon("safari", role: .row)
                            .frame(width: 44, height: 44)
                            .background(palette.surface, in: Circle())
                    }
                    .accessibilityLabel(vi ? "Mở trên cổng VAU" : "Open on VAU portal")
                }
                if typeSize.isAccessibilitySize {
                    Menu {
                        ForEach(TuitionTab.allCases, id: \.self) { value in
                            Button(value.label(vi: vi)) { tab = value }
                        }
                    } label: {
                        Label(tab.label(vi: vi), systemImage: "chevron.up.chevron.down")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                } else {
                    FlightSelector(TuitionTab.allCases, value: $tab) { $0.label(vi: vi) }
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.top, VAUSpacing.sm)
            .padding(.bottom, VAUSpacing.xs)
            .disabled(model.writing)

            Group {
                if let page = tab.portal {
                    billingPage(page)
                } else {
                    TuitionExtensionView(store: extensions, language: language, embedded: true)
                }
            }
            .id(tab)
            .transition(.opacity)
        }
        .background(palette.canvas.ignoresSafeArea())
        .animation(reduceMotion ? nil : VAUAnimation.smooth, value: tab)
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .vauSensoryFeedback(trigger: tab, style: .selection)
        .sheet(isPresented: Binding(get: { model.detail != nil }, set: { if !$0 { model.dismiss() } }),
               onDismiss: {
                   let next = receiptDestination
                   receiptDestination = nil
                   if next == .debt { semester = nil }
                   if let next, next != tab {
                       tab = next // The new tab loads its own data on appearance.
                   } else if let page = tab.portal {
                       Task { await model.load(page) }
                   }
               }) {
            TuitionPaymentSheet(model: model, bridge: bridge, vi: vi) { receiptDestination = $0 }
                .interactiveDismissDisabled(model.writing)
        }
    }

    private func billingPage(_ page: TuitionPortal) -> some View {
        VAURefreshScrollView(language: language, onRefresh: {
            await model.load(page)
        }) {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                if model.service == page {
                    if let error = model.error { problem(error) }
                    if let plan = model.schedule { installments(plan) }
                    if let debts = model.debts { debtList(debts) }
                    if let paging = model.paging { transactions(paging) }
                }
                if model.service != page || (model.loading && model.schedule == nil && model.debts == nil && model.paging == nil) {
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: 16) {
                            VAUSkeletonBlock(width: 110, height: 14)
                            VAUSkeletonBlock(width: 190, height: 32)
                            VAUSkeletonBlock(height: 12)
                        }
                    }
                    VAUSkeletonBlock(height: 80, cornerRadius: 18)
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
            .privacySensitive()
            .animation(reduceMotion ? nil : VAUAnimation.smooth, value: model.selection)
        }
        .scrollIndicators(.hidden)
        .task { await model.load(page) }
    }

    private func problem(_ error: String) -> some View {
        let message: String
        switch error {
        case "HTTP 401", "sign-in", "redirect 302", "redirect 307":
            message = model.failedProfile
                ? (vi ? "Không thể xác thực hồ sơ sinh viên." : "Couldn’t verify your student profile.")
                : (vi ? "Phiên cổng sinh viên đã hết hạn. Hãy tải lại hoặc đăng nhập lại trong ứng dụng."
                   : "Your portal session expired. Reload or sign in again in the app.")
        case "HTTP 403":
            message = vi ? "Tài khoản này chưa được cấp quyền xem mục này." : "Your account does not have access to this section."
        case "profile":
            message = vi ? "Cần hồ sơ sinh viên mới nhất để kiểm tra học phí. Hãy kết nối mạng và tải lại."
                : "A current student profile is required. Connect to the network and reload."
        case "mismatch":
            message = vi ? "Thông tin học phí không khớp tài khoản hiện tại. Hãy đăng nhập lại."
                : "The tuition account does not match this profile. Sign in again."
        case "decode":
            message = vi ? "Dữ liệu học phí chưa đúng định dạng." : "Unexpected tuition data format."
        case "transport":
            message = vi ? "Kết nối bị gián đoạn. Kiểm tra mạng và tải lại." : "Connection interrupted. Check your network and reload."
        case "uncertain":
            message = vi ? "Chưa xác nhận được kết quả. Tải lại để kiểm tra mã đang mở trước khi tạo mã khác."
                : "Result unknown. Reload and check for an open payment before creating another."
        default:
            message = vi ? "Chưa tải được dữ liệu. Hãy thử lại hoặc mở cổng VAU." : "Couldn’t load data. Retry or open the VAU portal."
        }
        return ObsidianCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(message).font(.subheadline)
                Button(vi ? "Tải lại" : "Reload") { Task { await model.load(model.service) } }
                    .disabled(model.loading)
            }
        }
    }

    func heading(_ title: String) -> some View {
        Text(title).font(.headline).foregroundStyle(palette.primaryInk).padding(.top, 4)
    }

    func amountCard(_ title: String, _ amount: Decimal, symbol: String,
                    left: (String, String), right: (String, String), progress: CGFloat? = nil) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(title).vauTextStyle(.subheadline).foregroundStyle(palette.secondaryInk)
                    Spacer()
                    VAUIcon(symbol, role: .shortcut).accessibilityHidden(true)
                }
                Text(BillingText.money(amount))
                    .font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1).contentTransition(.numericText())
                    .foregroundStyle(palette.primaryInk)
                if let progress {
                    RunwayProgress(progress, tint: palette.accentBlue).padding(.top, 4)
                }
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10)
            TicketSeam()
            layout {
                metric(left)
                metric(right)
            }
            .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 18)
        }
        .background(palette.surface, in: .rect(cornerRadius: 24))
    }

    private func metric(_ value: (String, String)) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value.0).font(.footnote).foregroundStyle(palette.secondaryInk)
            Text(value.1).font(.subheadline.weight(.semibold)).monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(palette.primaryInk).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder func credit(_ credit: TuitionBilling.Credit?) -> some View {
        if let credit, credit.amount != 0 || credit.note != nil {
            ObsidianCard {
                VStack(alignment: .leading, spacing: 5) {
                    LabeledContent(credit.owedToStudent ? (vi ? "Trường còn nợ sinh viên" : "Owed to student")
                                   : (vi ? "Số dư" : "Balance"), value: BillingText.money(credit.amount))
                    if let note = credit.note { Text(note).font(.footnote) }
                }
            }
        }
    }

    @ViewBuilder private func transactions(_ page: TuitionBilling.Pagination) -> some View {
        if model.history.isEmpty {
            VAUEmptyStateView(systemImage: "clock.arrow.circlepath",
                              title: vi ? "Chưa có giao dịch" : "No payments yet")
        } else {
            HStack {
                heading(vi ? "Lịch sử thanh toán" : "Payment history")
                Spacer()
                Text("\(page.totalItems)").font(.headline.monospacedDigit()).foregroundStyle(palette.secondaryInk)
            }
            TuitionHistory(days: model.historyDays, vi: vi) { model.show($0) }
                .disabled(model.loading || model.writing)
        }
        if page.hasNext {
            Button {
                Task { await model.load(.transactions, more: true) }
            } label: {
                Text(model.loading ? (vi ? "Đang tải…" : "Loading…") : (vi ? "Xem thêm" : "Load more"))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .disabled(model.loading)
        }
    }
}
