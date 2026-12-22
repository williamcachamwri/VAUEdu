import SwiftUI
import VAUCore
import VAUDesignSystem

public struct BellScheduleEditorView: View {
    @Environment(\.vauPalette) private var palette

    @Bindable private var store: ProfileStore
    private let languageOverride: AppLanguage?

    @State private var editingSlot: PeriodClockSlot?
    @State private var resetHapticTick = 0

    public init(store: ProfileStore, language: AppLanguage? = nil) {
        self.store = store
        self.languageOverride = language
    }

    private var language: AppLanguage {
        languageOverride ?? store.language
    }

    public var body: some View {
        let slots = store.preferences.fallbackBellSchedule.slots

        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control, elevated: true) {
                    HStack(alignment: .top, spacing: VAUSpacing.xs) {
                        Image(systemName: "clock.badge.checkmark")
                            .font(VAUType.subheadline)
                            .foregroundStyle(palette.accentBlue)
                        Text(
                            language == .en
                                ? "Used only when timetable or exam payloads omit explicit clock times."
                                : "Chỉ áp dụng khi dữ liệu thời khóa biểu hoặc lịch thi không có giờ cụ thể từ hệ thống."
                        )
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                    }
                }

                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                            if index > 0 {
                                ObsidianDivider(inset: VAUSpacing.md)
                            }
                            Button {
                                editingSlot = slot
                            } label: {
                                HStack(spacing: VAUSpacing.sm) {
                                    Text(
                                        L10n.string(
                                            "schedule.period_single",
                                            language: language,
                                            arguments: ["period": "\(slot.period)"]
                                        )
                                    )
                                    .vauTextStyle(.bodyMedium)
                                    .foregroundStyle(palette.primaryInk)
                                    .lineLimit(1)

                                    Spacer(minLength: VAUSpacing.xs)

                                    Text("\(slot.startText) - \(slot.endText)")
                                        .vauTextStyle(.code)
                                        .foregroundStyle(palette.accentBlue)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)

                                    Image(systemName: "chevron.right")
                                        .font(VAUType.footnote)
                                        .foregroundStyle(palette.tertiaryInk)
                                }
                                .padding(.horizontal, VAUSpacing.md)
                                .padding(.vertical, VAUSpacing.sm)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Button {
                    resetHapticTick += 1
                    Task { await store.resetBellSchedule() }
                } label: {
                    let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                    HStack(spacing: VAUSpacing.xs) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(VAUType.footnoteMedium)
                        Text(L10n.string("grade.what_if_reset", language: language))
                            .vauTextStyle(.subheadline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(palette.accentCopper)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, VAUSpacing.sm)
                    .background(palette.subtleCopperFill, in: shape)
                    .overlay {
                        shape.strokeBorder(palette.accentCopper.opacity(0.28), lineWidth: VAURadius.hairline)
                    }
                }
                .buttonStyle(.obsidianPressable)
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(L10n.string("personal.bell_schedule", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .vauSensoryFeedback(trigger: resetHapticTick, style: .selection)
        .sheet(item: $editingSlot) { slot in
            PeriodSlotEditSheet(slot: slot, language: language) { updated in
                Task { await store.updateBellSlot(updated) }
            }
        }
    }
}

public struct ReminderSettingsView: View {
    @Environment(\.vauPalette) private var palette

    @Bindable private var store: ProfileStore
    private let languageOverride: AppLanguage?

    @State private var selectionHapticTick = 0

    public init(store: ProfileStore, language: AppLanguage? = nil) {
        self.store = store
        self.languageOverride = language
    }

    private var language: AppLanguage {
        languageOverride ?? store.language
    }

    public var body: some View {
        let enabledBinding = Binding<Bool>(
            get: { store.preferences.studyRemindersEnabled },
            set: { next in
                selectionHapticTick += 1
                Task {
                    await store.setStudyReminders(
                        enabled: next,
                        leadMinutes: store.preferences.reminderLeadMinutes
                    )
                }
            }
        )

        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.lg) {
                ObsidianCard {
                    Toggle(isOn: enabledBinding) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L10n.string("personal.reminders", language: language))
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)

                            Text(
                                language == .en
                                    ? "Receive local iPhone alerts before each class or exam."
                                    : "Nhận thông báo cục bộ trước mỗi buổi học và lịch thi."
                            )
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                        }
                    }
                    .tint(palette.accentBlue)
                }

                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    SectionHeader(
                        language == .en ? "Lead Time" : "Thời gian nhắc trước"
                    )

                    HStack(spacing: VAUSpacing.xs) {
                        ForEach(LocalStudyReminder.supportedLeadMinutes, id: \.self) { minutes in
                            let isSelected = store.preferences.reminderLeadMinutes == minutes
                            let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                            Button {
                                selectionHapticTick += 1
                                Task {
                                    await store.setStudyReminders(
                                        enabled: store.preferences.studyRemindersEnabled,
                                        leadMinutes: minutes
                                    )
                                }
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(minutes)")
                                        .vauTextStyle(.metricLarge)
                                        .foregroundStyle(isSelected ? palette.accentBlue : palette.primaryInk)
                                        .lineLimit(1)
                                    Text(language == .en ? "min" : "phút")
                                        .vauTextStyle(.footnote)
                                        .foregroundStyle(palette.secondaryInk)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, VAUSpacing.sm)
                                .background(isSelected ? palette.subtleBlueFill : palette.surface, in: shape)
                                .overlay {
                                    shape.strokeBorder(
                                        isSelected ? palette.accentBlue.opacity(0.32) : palette.hairline,
                                        lineWidth: VAURadius.hairline
                                    )
                                }
                            }
                            .buttonStyle(.obsidianPressable)
                            .disabled(!store.preferences.studyRemindersEnabled)
                            .opacity(store.preferences.studyRemindersEnabled ? 1.0 : 0.5)
                        }
                    }
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(L10n.string("schedule.reminders_title", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .vauSensoryFeedback(trigger: selectionHapticTick, style: .selection)
    }
}

private struct PeriodSlotEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.vauPalette) private var palette

    private let period: Int
    private let language: AppLanguage
    private let onSave: (PeriodClockSlot) -> Void

    @State private var startDate: Date
    @State private var endDate: Date
    @State private var validationError: String?

    init(slot: PeriodClockSlot, language: AppLanguage, onSave: @escaping (PeriodClockSlot) -> Void) {
        self.period = slot.period
        self.language = language
        self.onSave = onSave
        self._startDate = State(initialValue: Self.makeDate(hour: slot.startHour, minute: slot.startMinute))
        self._endDate = State(initialValue: Self.makeDate(hour: slot.endHour, minute: slot.endMinute))
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                ObsidianCard {
                    VStack(spacing: VAUSpacing.sm) {
                        DatePicker(
                            language == .en ? "Start Time" : "Giờ bắt đầu",
                            selection: $startDate,
                            displayedComponents: .hourAndMinute
                        )
                        ObsidianDivider()
                        DatePicker(
                            language == .en ? "End Time" : "Giờ kết thúc",
                            selection: $endDate,
                            displayedComponents: .hourAndMinute
                        )
                    }
                }

                if let validationError {
                    Text(validationError)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.danger)
                }

                Button {
                    saveSlot()
                } label: {
                    Text(L10n.string("common.save", language: language))
                        .vauTextStyle(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, VAUSpacing.sm)
                        .background(
                            palette.accentBlue,
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                }
                .buttonStyle(.obsidianPressable)

                Spacer(minLength: 0)
            }
            .padding(VAUSpacing.md)
            .background(palette.canvas)
            .navigationTitle(
                L10n.string(
                    "schedule.period_single",
                    language: language,
                    arguments: ["period": "\(period)"]
                )
            )
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: language)) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.height(310)])
        .presentationDragIndicator(.visible)
    }

    private func saveSlot() {
        let calendar = Calendar.current
        let start = calendar.dateComponents([.hour, .minute], from: startDate)
        let end = calendar.dateComponents([.hour, .minute], from: endDate)
        let startHour = start.hour ?? 7
        let startMinute = start.minute ?? 0
        let endHour = end.hour ?? 7
        let endMinute = end.minute ?? 50

        let startTotal = startHour * 60 + startMinute
        let endTotal = endHour * 60 + endMinute
        guard endTotal > startTotal else {
            validationError = language == .en
                ? "End time must be after start time."
                : "Giờ kết thúc phải sau giờ bắt đầu."
            return
        }

        let updated = PeriodClockSlot(
            period: period,
            startHour: startHour,
            startMinute: startMinute,
            endHour: endHour,
            endMinute: endMinute
        )
        onSave(updated)
        dismiss()
    }

    private static func makeDate(hour: Int, minute: Int) -> Date {
        Calendar.current.date(
            from: DateComponents(year: 2026, month: 1, day: 1, hour: hour, minute: minute)
        ) ?? Date()
    }
}
