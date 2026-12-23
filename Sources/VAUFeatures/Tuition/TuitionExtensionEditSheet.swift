import SwiftUI
import VAUCore
import VAUDesignSystem

public struct TuitionExtensionEditSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    private let section: TuitionSectionItem
    @Bindable private var store: TuitionStore
    private let language: AppLanguage
    private let onSubmitted: (() -> Void)?

    @State private var selectedDate: Date
    @State private var reasonText: String
    @State private var successPulse = 0
    @State private var errorPulse = 0

    private static let schoolCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt
        return calendar
    }()

    public init(
        section: TuitionSectionItem,
        store: TuitionStore,
        language: AppLanguage = .vi,
        onSubmitted: (() -> Void)? = nil
    ) {
        self.section = section
        self._store = Bindable(store)
        self.language = language
        self.onSubmitted = onSubmitted

        let today = Self.schoolCalendar.startOfDay(for: Date())
        let defaultDate = section.tuitionExtensionDate
            ?? section.tuitionExtensionDeadline
            ?? today.addingTimeInterval(7 * 86_400)
        let boundedDate: Date = if let deadline = section.tuitionExtensionDeadline {
            min(max(defaultDate, today), max(today, deadline))
        } else {
            max(defaultDate, today)
        }
        self._selectedDate = State(initialValue: boundedDate)
        self._reasonText = State(initialValue: section.reasonText ?? "")
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                    sectionSummaryCard
                    datePickerCard
                    reasonCard
                    statusMessage
                    submitButton
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(sheetTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) {
                        dismiss()
                    }
                    .disabled(isSubmitting)
                }
            }
        }
        .environment(\.calendar, Self.schoolCalendar)
        .environment(\.timeZone, Self.schoolCalendar.timeZone)
        .interactiveDismissDisabled(isSubmitting)
        .vauSensoryFeedback(trigger: successPulse, style: .success)
        .vauSensoryFeedback(trigger: errorPulse, style: .error)
        .onAppear {
            store.resetUpdateState()
        }
    }

    private var sheetTitle: String {
        L10n.string(
            section.hasTuitionExtension ? "tuition.update_extension" : "tuition.add_extension",
            language: language
        )
    }

    private var isSubmitting: Bool {
        if case .submitting = store.updateState {
            return true
        }
        return false
    }

    private var sectionSummaryCard: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card, elevated: true) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                Text(section.subjectName)
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: VAUSpacing.xs) {
                    Text(section.subjectCode)
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.secondaryInk)

                    Text("·")
                        .foregroundStyle(palette.tertiaryInk)

                    Text(section.courseSectionCode)
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.tertiaryInk)
                }

                if let cutoff = section.tuitionExtensionDeadline {
                    ObsidianDivider()
                        .padding(.vertical, VAUSpacing.xxs)

                    HStack(spacing: VAUSpacing.xs) {
                        Text(L10n.string("tuition.extension_deadline", language: language))
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)

                        Spacer(minLength: VAUSpacing.xs)

                        Text(cutoff, format: tuitionDateStyle(language))
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.accentCopper)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
        }
    }

    private var datePickerCard: some View {
        let lowerBound = Self.schoolCalendar.startOfDay(for: Date())
        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(spacing: VAUSpacing.xs) {
                    Text(L10n.string("tuition.extension_date", language: language))
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Spacer(minLength: VAUSpacing.xs)

                    Text(selectedDate, format: tuitionDateStyle(language))
                        .vauTextStyle(.metricCompact)
                        .foregroundStyle(palette.accentBlue)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                if let upperBound = section.tuitionExtensionDeadline, upperBound >= lowerBound {
                    DatePicker(
                        L10n.string("tuition.extension_date", language: language),
                        selection: $selectedDate,
                        in: lowerBound...upperBound,
                        displayedComponents: .date
                    )
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(palette.accentBlue)
                } else {
                    DatePicker(
                        L10n.string("tuition.extension_date", language: language),
                        selection: $selectedDate,
                        in: lowerBound...,
                        displayedComponents: .date
                    )
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(palette.accentBlue)
                }

                ObsidianDivider()

                Label {
                    Text(language == .vi ? "Giờ Việt Nam (UTC+7)" : "Vietnam time (UTC+7)")
                } icon: {
                    VAUIcon("clock")
                }
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
            }
        }
    }

    private var reasonCard: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                Text(L10n.string("tuition.reason_label", language: language))
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)

                Text(language == .vi
                     ? "Ứng dụng chỉ gửi mã lớp và ngày gia hạn. Nội dung ghi chú này không được gửi đến trường."
                     : "Only the section code and extension date are sent to VAU. This note is not submitted.")
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)

                TextField(
                    L10n.string("tuition.reason_placeholder", language: language),
                    text: $reasonText,
                    axis: .vertical
                )
                .lineLimit(3...5)
                .vauTextStyle(.callout)
                .foregroundStyle(palette.primaryInk)
                .padding(VAUSpacing.sm)
                .background(
                    palette.elevatedSurface,
                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                }
            }
        }
    }

    @ViewBuilder
    private var statusMessage: some View {
        switch store.updateState {
        case .idle, .submitting:
            EmptyView()
        case .succeeded:
            HStack(spacing: VAUSpacing.xs) {
                VAUIcon("checkmark.circle.fill")
                    .foregroundStyle(palette.success)
                Text(L10n.string("tuition.update_success", language: language))
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.success)
            }
        case let .failed(message):
            HStack(spacing: VAUSpacing.xs) {
                VAUIcon("exclamationmark.triangle.fill")
                    .foregroundStyle(palette.danger)
                Text(message)
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.danger)
            }
        }
    }

    private var submitButton: some View {
        Button {
            Task {
                let ok = await store.submitExtension(
                    for: section,
                    extensionDate: selectedDate,
                    reason: reasonText,
                    language: language
                )
                if ok {
                    successPulse += 1
                    onSubmitted?()
                    dismiss()
                } else {
                    errorPulse += 1
                }
            }
        } label: {
            HStack(spacing: VAUSpacing.xs) {
                if isSubmitting {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    VAUIcon("checkmark.circle.fill")
                        .font(VAUType.footnoteMedium)
                }
                Text(L10n.string("common.confirm", language: language))
                    .vauTextStyle(.bodyMedium)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(palette.warmIvory)
            .frame(maxWidth: .infinity)
            .padding(.vertical, VAUSpacing.sm)
            .background(
                palette.accentBlue,
                in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
            )
        }
        .buttonStyle(.obsidianPressable)
        .disabled(isSubmitting)
    }
}
