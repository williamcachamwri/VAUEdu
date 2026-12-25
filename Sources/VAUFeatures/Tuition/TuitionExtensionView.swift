import SwiftUI
import VAUCore
import VAUDesignSystem

public struct TuitionExtensionView: View {
    @Environment(\.vauPalette) private var palette

    @State private var store: TuitionStore
    private let language: AppLanguage
    private var embedded = false

    @State private var editingSection: TuitionSectionItem?
    @State private var hasAppeared = false
    @State private var semesterPulse = 0
    @State private var ledger = TuitionLedger()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        repository: any StudentDataRepository,
        studentCode: String? = nil,
        language: AppLanguage = .vi
    ) {
        self._store = State(
            initialValue: TuitionStore(repository: repository, studentCode: studentCode)
        )
        self.language = language
    }

    public init(
        store: TuitionStore,
        language: AppLanguage = .vi,
        embedded: Bool = false
    ) {
        self.embedded = embedded
        self._store = State(initialValue: store)
        self.language = language
    }

    public var body: some View {
        VAURefreshScrollView(language: language, onRefresh: {
            await store.load(forceRefresh: true)
        }) {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                if !embedded {
                    FlightHeading(L10n.string("tuition.title", language: language), route: .tuition)
                }
                if !store.semesters.isEmpty {
                    semesterSelectorRow
                }

                if store.isStale || store.refreshFailed, let cachedAt = store.cachedAt {
                    StaleDataBanner(
                        cachedAt: cachedAt,
                        message: L10n.string("common.stale_data_title", language: language),
                        refreshTitle: L10n.string("common.refresh", language: language)
                    ) {
                        Task { await store.load(forceRefresh: true) }
                    }
                }

                contentBody
            }
            .animation(reduceMotion ? nil : VAUAnimation.smooth, value: ledger.filter)
            .animation(reduceMotion ? nil : VAUAnimation.smooth, value: ledger.order)
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle("")
        .scrollDismissesKeyboard(.interactively)
        .vauSensoryFeedback(trigger: ledger.filter, style: .selection)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(item: $editingSection) { section in
            TuitionExtensionEditSheet(
                section: section,
                store: store,
                language: language
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .vauSensoryFeedback(trigger: semesterPulse, style: .selection)
        .task {
            await store.load()
            hasAppeared = true
        }
    }

    private var semesterSelectorRow: some View {
        HStack {
            Menu {
                ForEach(store.semesters) { semester in
                    Button {
                        semesterPulse += 1
                        ledger = TuitionLedger()
                        Task { await store.selectSemester(semester.id) }
                    } label: {
                        HStack {
                            Text(semester.name)
                            if semester.id == store.selectedSemesterID {
                                VAUIcon("checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: VAUSpacing.xs) {
                    VAUIcon("calendar")
                        .font(VAUType.footnoteMedium)
                        .foregroundStyle(palette.accentBlue)

                    Text(
                        store.selectedSemester?.name
                            ?? store.overview?.semesterName
                            ?? L10n.string("schedule.semester_picker", language: language)
                    )
                    .vauTextStyle(.subheadline)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
                    .allowsTightening(true)

                    VAUIcon("chevron.up.chevron.down")
                        .font(VAUType.footnote)
                        .foregroundStyle(palette.tertiaryInk)
                }
                .padding(.horizontal, VAUSpacing.sm)
                .padding(.vertical, VAUSpacing.xs)
                .background(palette.surface, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                }
            }
            .buttonStyle(.obsidianPressable)

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        let now = Date()
        if let overview = store.overview {
            TuitionSummary(overview: overview, language: language, now: now,
                           filter: $ledger.filter, appeared: hasAppeared)
                .vauEntrance(visible: hasAppeared, index: 0)
        }

        if store.accessDenied, case let .failed(reason) = store.loadState {
            accessNotice(reason)
            if let plan = store.paymentPlan {
                paymentDeadlines(plan)
            }
        }

        if !embedded {
            TuitionPortalLinks(language: language, showHome: store.accessDenied) {
                Task { await store.returnedFromPortal() }
            }
        }

        if store.overview != nil {
            let rows = ledger.rows(store.sections, now: now)
            TuitionControls(language: language, ledger: $ledger)
            if rows.isEmpty {
                VAUEmptyStateView(
                    systemImage: "magnifyingglass",
                    title: L10n.string("common.no_data", language: language)
                )
                if ledger.filter != .all || !ledger.search.isEmpty {
                    Button(language == .vi ? "Xem tất cả học phần" : "Show all courses") {
                        ledger.filter = .all
                        ledger.search = ""
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
            } else {
                ForEach(rows) { section in
                    TuitionSectionCard(section: section, language: language) {
                        editingSection = section
                    }
                    .transition(.opacity)
                }
            }
        } else if case .loading = store.loadState {
            loadingSkeleton
        } else if store.accessDenied {
            EmptyView()
        } else if case let .failed(message) = store.loadState {
            VAUErrorRetryView(
                title: store.failureTitle(language: language),
                message: failureMessage(message),
                retryTitle: L10n.string("common.retry", language: language)
            ) {
                Task { await store.load(forceRefresh: true) }
            }
        } else {
            VAUEmptyStateView(
                systemImage: "creditcard",
                title: L10n.string("common.no_data", language: language)
            )
        }
    }

    @ViewBuilder
    private func paymentDeadlines(_ plan: TuitionBilling.Plan) -> some View {
        let vi = language == .vi
        let groups = plan.installments.filter { !$0.courses.isEmpty }
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(vi ? "Hạn đóng theo học phần" : "Course payment deadlines")
                    .font(.headline).foregroundStyle(palette.primaryInk)
                Text(vi ? "Theo Đợt đóng · \(plan.termName) · Chỉ xem"
                        : "Payment plan · \(plan.termName) · Read only")
                    .font(.footnote).foregroundStyle(palette.secondaryInk)
            }
            ForEach(groups) { part in
                ObsidianCard(padding: 0, cornerRadius: 20) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(vi ? "Đợt \(part.id)" : "Installment \(part.id)")
                            Spacer()
                            if let due = part.dueDate {
                                Text(BillingText.date(due)).monospacedDigit()
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryInk)
                        .padding(16)
                        TicketSeam()
                        ForEach(part.courses) { course in
                            if course.id != part.courses.first?.id { ObsidianDivider(inset: 16) }
                            VStack(alignment: .leading, spacing: 5) {
                                Text(course.subjectName).font(.subheadline.weight(.medium))
                                    .foregroundStyle(palette.primaryInk)
                                Text(course.code).font(.caption.monospaced()).foregroundStyle(palette.secondaryInk)
                                if course.status.lowercased() == "paid" || course.paidDate != nil {
                                    Label(vi ? "Đã đóng" : "Paid", systemImage: "checkmark.circle.fill")
                                        .foregroundStyle(palette.accentBlue)
                                } else if let date = course.dueDate ?? part.dueDate {
                                    let custom = course.hasCustomDueDate && course.dueDate != nil
                                    let label = custom ? (vi ? "Hạn riêng" : "Individual due date") : (vi ? "Hạn đóng" : "Due")
                                    Text(label + " · " + BillingText.date(date))
                                        .foregroundStyle(custom ? palette.accentCopper : palette.secondaryInk)
                                } else {
                                    Text(vi ? "Chưa có hạn đóng" : "No due date").foregroundStyle(palette.secondaryInk)
                                }
                            }
                            .font(.footnote).padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .privacySensitive()
            }
        }
    }

    private func accessNotice(_ reason: String) -> some View {
        let vi = language == .vi
        return ObsidianCard(padding: 0, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VAUIcon("lock", role: .row)
                        Text(store.failureStage == .overview
                             ? (vi ? "Chưa thể đăng ký gia hạn" : "Extensions unavailable")
                             : store.failureTitle(language: language))
                            .font(.headline).foregroundStyle(palette.primaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(failureMessage(reason))
                        .font(.subheadline).foregroundStyle(palette.secondaryInk)
                }
                .padding(18)
                TicketSeam()
                Button {
                    Task { await store.load(forceRefresh: true) }
                } label: {
                    HStack(spacing: 8) {
                        VAUIcon("arrow.clockwise")
                        Text(vi ? "Tải lại trong ứng dụng" : "Retry in the app")
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.accentBlue)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.obsidianPressable)
                .padding(.bottom, 4)
            }
        }
    }

    private func failureMessage(_ reason: String) -> String {
        let vi = language == .vi
        switch reason {
        case "HTTP 401", "server 401", "sign-in":
            if store.failureStage == .overview {
                return vi ? "VAU chưa xác nhận quyền truy cập mục Gia hạn (\(reason))."
                    : "VAU could not authorize access to extensions (\(reason))."
            }
            return vi ? "VAU chưa xác nhận phiên đăng nhập cho mục này (\(reason))."
                : "VAU couldn't verify your sign-in for this service (\(reason))."
        case "HTTP 403", "server 403":
            return vi ? "VAU từ chối quyền truy cập (\(reason))."
                : "VAU denied access to this service (\(reason))."
        case "transport":
            return vi ? "Kết nối bị gián đoạn. Hãy kiểm tra mạng và thử lại."
                : "Connection interrupted. Check your network and try again."
        case "empty-payload", "missing-data", "decode":
            return vi ? "Dữ liệu VAU trả về bị thiếu hoặc không đọc được (\(reason))."
                : "VAU returned incomplete or unreadable data (\(reason))."
        default:
            return vi ? "Vui lòng thử lại sau (\(reason))." : "Please try again later (\(reason))."
        }
    }

    private var loadingSkeleton: some View {
        VStack(spacing: VAUSpacing.md) {
            ObsidianCard {
                HStack(spacing: VAUSpacing.md) {
                    VAUSkeletonBlock(width: 72, height: 34)
                    VAUSkeletonBlock(width: 72, height: 34)
                    VAUSkeletonBlock(width: 72, height: 34)
                }
            }

            ForEach(0..<3, id: \.self) { _ in
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        VAUSkeletonBlock(width: 210, height: 16)
                        VAUSkeletonBlock(width: 140, height: 13)
                        VAUSkeletonBlock(width: 120, height: 28)
                    }
                }
            }
        }
    }
}

struct TuitionSectionCard: View {
    @Environment(\.vauPalette) private var palette

    @Environment(\.dynamicTypeSize) private var typeSize
    let section: TuitionSectionItem
    let language: AppLanguage
    let onEditExtension: () -> Void

    var body: some View {
        let now = Date()
        let status = section.status(asOf: now)
        let badge = statusPresentation(for: status)

        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.subjectName)
                            .vauTextStyle(.bodyMedium)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(nil)
                            .truncationMode(.tail)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("\(section.subjectCode) · \(section.courseSectionCode)")
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.tertiaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    StatusPill(
                        badge.title,
                        tone: badge.tone,
                        systemImage: badge.icon,
                        compact: true
                    )
                }

                if hasDateMetadata {
                    ObsidianDivider()

                    VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                        if let paymentDeadline = section.tuitionPaymentDeadline {
                            deadlineRow(
                                label: L10n.string("tuition.payment_deadline", language: language),
                                date: paymentDeadline,
                                tone: status == .paymentExpired ? .danger : .neutral
                            )
                        }

                        if let extensionDate = section.tuitionExtensionDate {
                            deadlineRow(
                                label: L10n.string("tuition.extension_date", language: language),
                                date: extensionDate,
                                tone: status == .extensionExpired ? .danger : .blue
                            )
                        }

                        if let extensionDeadline = section.tuitionExtensionDeadline {
                            deadlineRow(
                                label: L10n.string("tuition.extension_deadline", language: language),
                                date: extensionDeadline,
                                tone: .copper
                            )
                        }
                    }
                }

                if let reason = section.reasonText, !reason.isEmpty {
                    Text("\(L10n.string("tuition.reason_label", language: language)): \(reason)")
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }

                if section.canEditExtension(asOf: now) {
                    Button(action: onEditExtension) {
                        HStack(spacing: VAUSpacing.xs) {
                            VAUIcon(
                                section.hasTuitionExtension
                                    ? "calendar.badge.clock"
                                    : "calendar.badge.plus"
                            )
                            .font(VAUType.footnoteMedium)

                            Text(
                                L10n.string(
                                    section.hasTuitionExtension
                                        ? "tuition.update_extension"
                                        : "tuition.add_extension",
                                    language: language
                                )
                            )
                            .vauTextStyle(.footnoteMedium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .allowsTightening(true)
                        }
                        .foregroundStyle(palette.accentBlue)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .background(
                            palette.subtleBlueFill,
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                .strokeBorder(
                                    palette.accentBlue.opacity(palette.isDark ? 0.28 : 0.22),
                                    lineWidth: VAURadius.hairline
                                )
                        }
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }
    }

    private var hasDateMetadata: Bool {
        section.tuitionPaymentDeadline != nil
            || section.tuitionExtensionDate != nil
            || section.tuitionExtensionDeadline != nil
    }

    private func deadlineRow(
        label: String,
        date: Date,
        tone: StatusPillTone
    ) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: VAUSpacing.xs))
        return layout {
            Text(label)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            if !typeSize.isAccessibilitySize { Spacer(minLength: VAUSpacing.xs) }

            Text(date, format: tuitionDateStyle(language))
                .vauTextStyle(.timestamp)
                .foregroundStyle(tone == .neutral ? palette.primaryInk : tone.foreground(in: palette))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func statusPresentation(
        for status: TuitionStatus
    ) -> (title: String, tone: StatusPillTone, icon: String) {
        switch status {
        case .paid:
            return (L10n.string("tuition.status_paid", language: language), .success, "checkmark.circle.fill")
        case .extensionActive:
            return (
                L10n.string("tuition.status_extension_active", language: language),
                .blue,
                "clock.arrow.circlepath"
            )
        case .extensionExpired:
            return (
                L10n.string("tuition.status_extension_expired", language: language),
                .danger,
                "clock.badge.exclamationmark"
            )
        case .paymentActive:
            return (
                L10n.string("tuition.status_payment_active", language: language),
                .warning,
                "creditcard"
            )
        case .paymentExpired:
            return (
                L10n.string("tuition.status_payment_expired", language: language),
                .danger,
                "exclamationmark.circle.fill"
            )
        case .noDeadline:
            return (
                L10n.string("tuition.status_no_deadline", language: language),
                .neutral,
                "calendar"
            )
        }
    }
}
