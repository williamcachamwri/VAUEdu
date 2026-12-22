import SwiftUI
import VAUCore
import VAUDesignSystem

public struct TuitionExtensionView: View {
    @Environment(\.vauPalette) private var palette

    @State private var store: TuitionStore
    private let language: AppLanguage

    @State private var editingSection: TuitionSectionItem?
    @State private var hasAppeared = false
    @State private var semesterPulse = 0
    @State private var filter: Filter = .all
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum Filter: CaseIterable { case all, unpaid, paid, extended }

    private var filteredSections: [TuitionSectionItem] {
        store.sections.filter { item in
            switch filter {
            case .all: true
            case .unpaid: !item.isPaid
            case .paid: item.isPaid
            case .extended: item.hasTuitionExtension
            }
        }
    }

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
        language: AppLanguage = .vi
    ) {
        self._store = State(initialValue: store)
        self.language = language
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                FlightHeading(L10n.string("tuition.title", language: language), symbol: "creditcard")
                if !store.semesters.isEmpty {
                    semesterSelectorRow
                }

                if store.isStale, let cachedAt = store.cachedAt {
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
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable {
            await store.load(forceRefresh: true)
        }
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
                        filter = .all
                        Task { await store.selectSemester(semester.id) }
                    } label: {
                        HStack {
                            Text(semester.name)
                            if semester.id == store.selectedSemesterID {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: VAUSpacing.xs) {
                    Image(systemName: "calendar")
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

                    Image(systemName: "chevron.up.chevron.down")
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
        if store.overview != nil {
            summaryStrip
                .vauEntrance(visible: hasAppeared, index: 0)

            FlightSelector(Filter.allCases, value: $filter) { value in
                switch value {
                case .all: language == .vi ? "Tất cả" : "All"
                case .unpaid: language == .vi ? "Chưa đóng" : "Unpaid"
                case .paid: language == .vi ? "Đã đóng" : "Paid"
                case .extended: language == .vi ? "Gia hạn" : "Extended"
                }
            }
            .sensoryFeedback(.selection, trigger: filter)

            if filteredSections.isEmpty {
                VAUEmptyStateView(
                    systemImage: "creditcard",
                    title: L10n.string("common.no_data", language: language)
                )
            } else {
                ForEach(Array(filteredSections.enumerated()), id: \.element.id) { index, section in
                    TuitionSectionCard(
                        section: section,
                        language: language
                    ) {
                        editingSection = section
                    }
                    .vauEntrance(visible: hasAppeared, index: min(index + 1, 6))
                }
            }
        } else if case .loading = store.loadState {
            loadingSkeleton
        } else if case let .failed(message) = store.loadState {
            VAUErrorRetryView(
                title: L10n.string("common.error", language: language),
                message: message,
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

    private var summaryStrip: some View {
        let vi = language == .vi
        let total = store.totalCount
        let paid = store.paidCount
        let pending = store.sections.filter { !$0.isPaid }
        let deadlines = pending.compactMap { item in
            item.hasTuitionExtension ? item.tuitionExtensionDate ?? item.tuitionExtensionDeadline
                                     : item.tuitionPaymentDeadline
        }
        let next = deadlines.min()
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(vi ? "Học phần đã đóng" : "Paid sections")
                        .font(.subheadline).foregroundStyle(palette.secondaryInk)
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(String(paid)).font(.system(size: 48, weight: .semibold, design: .rounded))
                            .contentTransition(.numericText())
                        Text("/ \(total)").font(.title3.monospacedDigit()).foregroundStyle(palette.secondaryInk)
                    }
                }
                Spacer()
                if total > 0 {
                    let fraction = min(1, max(0, Double(paid) / Double(total)))
                    ZStack {
                        Circle().stroke(palette.secondaryInk.opacity(0.12), lineWidth: 7)
                        Circle().trim(from: 0, to: hasAppeared || reduceMotion ? fraction : 0)
                            .stroke(palette.success, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(reduceMotion ? nil : .smooth(duration: 0.65), value: hasAppeared)
                        Text(fraction, format: .percent.precision(.fractionLength(0)))
                            .font(.headline.monospacedDigit()).minimumScaleFactor(0.7)
                    }.frame(width: 68, height: 68)
                }
            }.padding(20)
            TicketSeam()
            HStack(alignment: .top, spacing: 8) {
                ledgerItem(vi ? "Chưa đóng" : "Unpaid", String(store.unpaidCount), palette.primaryInk)
                ledgerItem(vi ? "Gia hạn" : "Extended", String(store.extendedCount), palette.accentCopper)
                if let next {
                    let late = next < Date()
                    ledgerItem(late ? (vi ? "Đã quá hạn" : "Overdue") : (vi ? "Hạn gần nhất" : "Due first"),
                               next.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year(.twoDigits)
                                    .locale(Locale(identifier: vi ? "vi_VN" : "en_GB"))),
                               late ? palette.danger : palette.accentBlue)
                }
            }.padding(18)
        }
        .animation(reduceMotion ? nil : .smooth, value: paid)
        .foregroundStyle(palette.primaryInk)
        .background(palette.surface, in: .rect(cornerRadius: 24))
    }

    private func ledgerItem(_ name: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.caption).foregroundStyle(palette.secondaryInk)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.72)
        }.frame(maxWidth: .infinity, alignment: .leading)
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

private struct TuitionSectionCard: View {
    @Environment(\.vauPalette) private var palette

    let section: TuitionSectionItem
    let language: AppLanguage
    let onEditExtension: () -> Void

    var body: some View {
        let now = Date()
        let status = section.status(asOf: now)
        let badge = statusPresentation(for: status)

        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(alignment: .top, spacing: VAUSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.subjectName)
                            .vauTextStyle(.bodyMedium)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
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
                            Image(
                                systemName: section.hasTuitionExtension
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
                        .padding(.vertical, VAUSpacing.xs)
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
        HStack(spacing: VAUSpacing.xs) {
            Text(label)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            Spacer(minLength: VAUSpacing.xs)

            Text(date.formatted(date: .abbreviated, time: .omitted))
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
