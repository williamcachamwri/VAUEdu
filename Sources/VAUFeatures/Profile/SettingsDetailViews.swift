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
                        VAUIcon("clock.badge.checkmark")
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

                                    VAUIcon.disclosure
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
                        VAUIcon("arrow.counterclockwise")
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable private var store: ProfileStore
    private let languageOverride: AppLanguage?

    @State private var selectionHapticTick = 0
    @State private var customDays = 0
    @State private var customHours = 2
    @State private var customMinutes = 0

    public init(store: ProfileStore, language: AppLanguage? = nil) {
        self.store = store
        self.languageOverride = language
    }

    private var language: AppLanguage {
        languageOverride ?? store.language
    }

    private var isVI: Bool { language == .vi }

    private var customTotalMinutes: Int {
        customDays * 1440 + customHours * 60 + customMinutes
    }

    public var body: some View {
        let studyEnabledBinding = Binding<Bool>(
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

        let lmsEnabledBinding = Binding<Bool>(
            get: { store.preferences.lmsDeadlineRemindersEnabled },
            set: { next in
                selectionHapticTick += 1
                Task {
                    let leads = store.preferences.lmsDeadlineLeadMinutes.isEmpty ? [1440] : store.preferences.lmsDeadlineLeadMinutes
                    await store.setLMSDeadlineReminders(enabled: next, leadMinutes: leads)
                }
            }
        )

        let activeLeads = store.preferences.lmsDeadlineLeadMinutes

        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.lg) {
                // MARK: - Class & Exam Schedule Reminders
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    SectionHeader(isVI ? "Lịch học & Lịch thi" : "Classes & Exams")

                    ObsidianCard {
                        Toggle(isOn: studyEnabledBinding) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(isVI ? "Nhắc trước giờ học" : "Class & Exam Alerts")
                                    .vauTextStyle(.headline)
                                    .foregroundStyle(palette.primaryInk)

                                Text(
                                    isVI
                                        ? "Thông báo trước buổi học, lịch thi sắp tới (kèm phòng & số máy) và khi Cổng thi mở đăng ký ca thi mới."
                                        : "Alerts before classes, upcoming exams (with room & seat), and when new exam registration windows open."
                                )
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                            }
                        }
                        .tint(palette.accentBlue)
                    }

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
                                    Text(isVI ? "phút" : "min")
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
                            .opacity(store.preferences.studyRemindersEnabled ? 1.0 : 0.48)
                        }
                    }
                }

                // MARK: - LMS Assignment & Quiz Deadline Reminders
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    SectionHeader(isVI ? "Hạn nộp bài tập VAU LMS" : "LMS Assignment Deadlines")

                    ObsidianCard {
                        Toggle(isOn: lmsEnabledBinding) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(isVI ? "Tự động nhắc trước hạn nộp" : "Auto-Remind Before Due")
                                    .vauTextStyle(.headline)
                                    .foregroundStyle(palette.primaryInk)

                                Text(
                                    isVI
                                        ? "Tự động báo khi có bài tập mới đăng, đúng lúc bài tập chưa mở bắt đầu mở nộp, và trước hạn nộp của từng bài."
                                        : "Automatically alerts on newly posted assignments, when locked tasks open, and before every deadline."
                                )
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                            }
                        }
                        .tint(palette.accentBlue)
                    }

                    VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                                Text(isVI ? "Mốc nhắc nhanh trước hạn nộp" : "Quick Lead Presets")
                                    .vauTextStyle(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(palette.primaryInk)

                                LazyVGrid(
                                    columns: [GridItem(.adaptive(minimum: 96), spacing: 8)],
                                    spacing: 8
                                ) {
                                    ForEach(LMSReminderPreset.allCases) { preset in
                                        let selected = activeLeads.contains(preset.minutes)
                                        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                        Button {
                                            toggleLMSLead(preset.minutes)
                                        } label: {
                                            HStack(spacing: 5) {
                                                Image(systemName: selected ? "checkmark.circle.fill" : "bell")
                                                    .font(.caption.weight(.semibold))
                                                Text(preset.label(language: language))
                                                    .vauTextStyle(.footnoteMedium)
                                                    .lineLimit(1)
                                            }
                                            .foregroundStyle(selected ? palette.accentBlue : palette.primaryInk)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 10)
                                            .padding(.horizontal, 8)
                                            .background(selected ? palette.subtleBlueFill : palette.elevatedSurface, in: shape)
                                            .overlay {
                                                if selected {
                                                    shape.strokeBorder(palette.accentBlue.opacity(0.35), lineWidth: VAURadius.hairline)
                                                }
                                            }
                                        }
                                        .buttonStyle(.obsidianPressable)
                                    }
                                }

                                ObsidianDivider()

                                Text(isVI ? "Tùy chỉnh thời gian báo trước" : "Custom Lead Time")
                                    .vauTextStyle(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(palette.primaryInk)

                                HStack(spacing: VAUSpacing.xs) {
                                    leadStepper(title: isVI ? "Ngày" : "Days", value: $customDays, range: 0...14)
                                    leadStepper(title: isVI ? "Giờ" : "Hours", value: $customHours, range: 0...23)
                                    leadStepper(title: isVI ? "Phút" : "Min", value: $customMinutes, range: 0...55, step: 5)
                                }

                                let total = customTotalMinutes
                                let alreadyAdded = activeLeads.contains(total)
                                HStack {
                                    Text(
                                        total > 0
                                            ? (isVI
                                                ? "Báo trước \(LMSReminderFormatter.formatLead(minutes: total, language: language))"
                                                : "\(LMSReminderFormatter.formatLead(minutes: total, language: language)) before due")
                                            : (isVI ? "Chọn thời lượng lớn hơn 0" : "Choose a duration > 0")
                                    )
                                    .vauTextStyle(.footnoteMedium)
                                    .foregroundStyle(total > 0 ? palette.secondaryInk : palette.tertiaryInk)

                                    Spacer()

                                    Button {
                                        guard total > 0, !alreadyAdded else { return }
                                        addLMSLead(total)
                                    } label: {
                                        Label(
                                            alreadyAdded ? (isVI ? "Đã thêm" : "Added") : (isVI ? "Thêm mốc" : "Add"),
                                            systemImage: alreadyAdded ? "checkmark" : "plus"
                                        )
                                        .vauTextStyle(.footnoteMedium)
                                        .foregroundStyle(palette.accentBlue)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(palette.subtleBlueFill, in: Capsule())
                                    }
                                    .buttonStyle(.obsidianPressable)
                                    .disabled(total <= 0 || alreadyAdded)
                                }

                                if !activeLeads.isEmpty {
                                    ObsidianDivider()
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(
                                            isVI
                                                ? "Đang áp dụng cho mọi bài tập (\(activeLeads.count) mốc)"
                                                : "Active for all assignments (\(activeLeads.count))"
                                        )
                                        .vauTextStyle(.timestamp)
                                        .foregroundStyle(palette.secondaryInk)

                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 6) {
                                                ForEach(activeLeads, id: \.self) { lead in
                                                    HStack(spacing: 5) {
                                                        Text(LMSReminderFormatter.formatLead(minutes: lead, language: language))
                                                            .vauTextStyle(.footnoteMedium)
                                                            .foregroundStyle(palette.primaryInk)
                                                        Button {
                                                            removeLMSLead(lead)
                                                        } label: {
                                                            Image(systemName: "xmark.circle.fill")
                                                                .font(.caption)
                                                                .foregroundStyle(palette.tertiaryInk)
                                                        }
                                                        .buttonStyle(.plain)
                                                    }
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 6)
                                                    .background(palette.elevatedSurface, in: Capsule())
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Text(
                            isVI
                                ? "Ví dụ: chọn 1 ngày thì bài tập hạn 20/07 16:30 sẽ báo lúc 19/07 16:30, bài tập hạn 23/07 14:30 sẽ báo lúc 22/07 14:30."
                                : "Example: with 1 day selected, a task due Jul 20 16:30 notifies Jul 19 16:30, and a task due Jul 23 14:30 notifies Jul 22 14:30."
                        )
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(palette.tertiaryInk)
                        .padding(.horizontal, 4)
                    }
                    .disabled(!store.preferences.lmsDeadlineRemindersEnabled)
                    .opacity(store.preferences.lmsDeadlineRemindersEnabled ? 1.0 : 0.48)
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

    private func toggleLMSLead(_ minutes: Int) {
        selectionHapticTick += 1
        var updated = store.preferences.lmsDeadlineLeadMinutes
        if let idx = updated.firstIndex(of: minutes) {
            updated.remove(at: idx)
        } else {
            updated.append(minutes)
        }
        let nextLeads = LMSDeadlineReminderConfig.normalizedLeads(updated)
        Task {
            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {}
            await store.setLMSDeadlineReminders(
                enabled: store.preferences.lmsDeadlineRemindersEnabled,
                leadMinutes: nextLeads
            )
        }
    }

    private func addLMSLead(_ minutes: Int) {
        selectionHapticTick += 1
        var updated = store.preferences.lmsDeadlineLeadMinutes
        updated.append(minutes)
        let nextLeads = LMSDeadlineReminderConfig.normalizedLeads(updated)
        Task {
            await store.setLMSDeadlineReminders(
                enabled: store.preferences.lmsDeadlineRemindersEnabled,
                leadMinutes: nextLeads
            )
        }
    }

    private func removeLMSLead(_ minutes: Int) {
        selectionHapticTick += 1
        var updated = store.preferences.lmsDeadlineLeadMinutes
        updated.removeAll { $0 == minutes }
        Task {
            await store.setLMSDeadlineReminders(
                enabled: store.preferences.lmsDeadlineRemindersEnabled,
                leadMinutes: updated
            )
        }
    }

    private func leadStepper(title: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int = 1) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .vauTextStyle(.timestamp)
                .foregroundStyle(palette.secondaryInk)
            HStack(spacing: 6) {
                Button {
                    if value.wrappedValue - step >= range.lowerBound {
                        selectionHapticTick += 1
                        value.wrappedValue -= step
                    }
                } label: {
                    Image(systemName: "minus")
                        .font(.caption.weight(.bold))
                        .frame(width: 24, height: 24)
                        .background(palette.surface, in: Circle())
                }
                .buttonStyle(.plain)

                Text("\(value.wrappedValue)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.primaryInk)
                    .frame(minWidth: 22)

                Button {
                    if value.wrappedValue + step <= range.upperBound {
                        selectionHapticTick += 1
                        value.wrappedValue += step
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.weight(.bold))
                        .frame(width: 24, height: 24)
                        .background(palette.surface, in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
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
