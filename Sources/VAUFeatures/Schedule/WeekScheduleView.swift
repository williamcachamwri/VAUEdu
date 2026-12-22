import SwiftUI
import VAUCore
import VAUDesignSystem

public struct WeekScheduleView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let scheduleStore: ScheduleStore
    private let bellSchedule: PeriodClockSchedule
    private let language: AppLanguage
    private let onSelectDate: (Date) -> Void
    private let onShiftWeek: (Int) -> Void
    private let onJumpToToday: () -> Void
    private let onSelectEntry: (ScheduleEntry) -> Void
    private let onOpenRoom: (String) -> Void
    private let onOpenLMS: (String) -> Void

    public init(
        scheduleStore: ScheduleStore,
        bellSchedule: PeriodClockSchedule,
        language: AppLanguage,
        onSelectDate: @escaping (Date) -> Void,
        onShiftWeek: @escaping (Int) -> Void,
        onJumpToToday: @escaping () -> Void,
        onSelectEntry: @escaping (ScheduleEntry) -> Void,
        onOpenRoom: @escaping (String) -> Void,
        onOpenLMS: @escaping (String) -> Void
    ) {
        self.scheduleStore = scheduleStore
        self.bellSchedule = bellSchedule
        self.language = language
        self.onSelectDate = onSelectDate
        self.onShiftWeek = onShiftWeek
        self.onJumpToToday = onJumpToToday
        self.onSelectEntry = onSelectEntry
        self.onOpenRoom = onOpenRoom
        self.onOpenLMS = onOpenLMS
    }

    public var body: some View {
        let weekDates = scheduleStore.weekDays()
        let dayEntries = scheduleStore.entries(on: scheduleStore.selectedDate)

        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            weekNavigationBar(weekDates: weekDates)
            weekDayRibbon(weekDates: weekDates)
            selectedDayHeader(count: dayEntries.count)

            if dayEntries.isEmpty {
                VAUEmptyStateView(
                    systemImage: "calendar.badge.clock",
                    title: L10n.string("schedule.no_class", language: language)
                )
            } else {
                LazyVStack(spacing: VAUSpacing.sm) {
                    ForEach(dayEntries) { entry in
                        ScheduleEntryCard(
                            entry: entry,
                            bellSchedule: bellSchedule,
                            language: language,
                            onSelect: { onSelectEntry(entry) },
                            onOpenRoom: onOpenRoom,
                            onOpenLMS: onOpenLMS
                        )
                    }
                }
            }
        }
    }

    private func weekNavigationBar(weekDates: [Date]) -> some View {
        let isTodaySelected = scheduleStore.calendar.isDateInToday(scheduleStore.selectedDate)
        return HStack(spacing: VAUSpacing.xs) {
            Button {
                onShiftWeek(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(VAUType.footnoteMedium)
                    .foregroundStyle(palette.primaryInk)
                    .frame(width: 32, height: 32)
                    .background(palette.surface, in: Circle())
                    .overlay {
                        Circle().strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                    }
            }
            .buttonStyle(.obsidianPressable)

            Text(weekRangeLabel(weekDates))
                .vauTextStyle(.metricCompact)
                .foregroundStyle(palette.primaryInk)
                .frame(maxWidth: .infinity)

            if !isTodaySelected {
                Button(action: onJumpToToday) {
                    Text(L10n.string("schedule.today", language: language))
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.accentBlue)
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, 6)
                        .background(palette.subtleBlueFill, in: Capsule())
                }
                .buttonStyle(.obsidianPressable)
            }

            Button {
                onShiftWeek(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(VAUType.footnoteMedium)
                    .foregroundStyle(palette.primaryInk)
                    .frame(width: 32, height: 32)
                    .background(palette.surface, in: Circle())
                    .overlay {
                        Circle().strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                    }
            }
            .buttonStyle(.obsidianPressable)
        }
    }

    private func weekDayRibbon(weekDates: [Date]) -> some View {
        ObsidianCard(padding: VAUSpacing.xs, cornerRadius: VAURadius.card) {
            HStack(spacing: VAUSpacing.xxs) {
                ForEach(weekDates, id: \.self) { day in
                    dayCell(for: day)
                }
            }
        }
        .gesture(
            DragGesture(minimumDistance: 32)
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    if value.translation.width < -32 {
                        onShiftWeek(1)
                    } else if value.translation.width > 32 {
                        onShiftWeek(-1)
                    }
                }
        )
    }

    private func dayCell(for day: Date) -> some View {
        let isSelected = scheduleStore.calendar.isDate(day, inSameDayAs: scheduleStore.selectedDate)
        let isToday = scheduleStore.calendar.isDateInToday(day)
        let indicators = scheduleStore.dayIndicators(for: day)
        let cellShape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)

        return Button {
            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                onSelectDate(day)
            }
        } label: {
            VStack(spacing: VAUSpacing.xxs) {
                Text(weekdayShortLabel(for: day))
                    .vauTextStyle(.footnote)
                    .foregroundStyle(isSelected ? Color.white.opacity(0.85) : palette.tertiaryInk)

                Text("\(scheduleStore.calendar.component(.day, from: day))")
                    .vauTextStyle(.metricCompact)
                    .foregroundStyle(
                        isSelected
                            ? Color.white
                            : (isToday ? palette.accentBlue : palette.primaryInk)
                    )

                HStack(spacing: 3) {
                    if indicators.hasLesson {
                        Circle()
                            .fill(isSelected ? Color.white : palette.accentBlue)
                            .frame(width: 5, height: 5)
                    }
                    if indicators.hasExam {
                        Circle()
                            .fill(isSelected ? palette.warmIvory : palette.accentCopper)
                            .frame(width: 5, height: 5)
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, VAUSpacing.xs)
            .background(isSelected ? palette.accentBlue : Color.clear, in: cellShape)
            .overlay {
                if isToday && !isSelected {
                    cellShape.strokeBorder(
                        palette.accentBlue.opacity(0.45),
                        lineWidth: 1.0
                    )
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func selectedDayHeader(count: Int) -> some View {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language == .vi ? "vi_VN" : "en_US")
        formatter.dateFormat = language == .vi ? "EEEE, dd/MM/yyyy" : "EEEE, MMM d, yyyy"

        return HStack {
            Text(formatter.string(from: scheduleStore.selectedDate).capitalized)
                .vauTextStyle(.headline)
                .foregroundStyle(palette.primaryInk)
            Spacer()
            if count > 0 {
                StatusPill("\(count)", tone: .neutral, compact: true)
            }
        }
    }

    private func weekRangeLabel(_ weekDates: [Date]) -> String {
        guard let first = weekDates.first, let last = weekDates.last else { return "" }
        let shortFormatter = DateFormatter()
        shortFormatter.dateFormat = "dd/MM"
        let endFormatter = DateFormatter()
        endFormatter.dateFormat = "dd/MM/yyyy"
        return "\(shortFormatter.string(from: first)) - \(endFormatter.string(from: last))"
    }

    private func weekdayShortLabel(for date: Date) -> String {
        let weekday = scheduleStore.calendar.component(.weekday, from: date)
        if language == .vi {
            switch weekday {
            case 2: return "T2"
            case 3: return "T3"
            case 4: return "T4"
            case 5: return "T5"
            case 6: return "T6"
            case 7: return "T7"
            default: return "CN"
            }
        }
        switch weekday {
        case 2: return "Mon"
        case 3: return "Tue"
        case 4: return "Wed"
        case 5: return "Thu"
        case 6: return "Fri"
        case 7: return "Sat"
        default: return "Sun"
        }
    }
}

public struct ScheduleEntryCard: View {
    @Environment(\.vauPalette) private var palette

    private let entry: ScheduleEntry
    private let bellSchedule: PeriodClockSchedule
    private let language: AppLanguage
    private let onSelect: () -> Void
    private let onOpenRoom: (String) -> Void
    private let onOpenLMS: (String) -> Void

    public init(
        entry: ScheduleEntry,
        bellSchedule: PeriodClockSchedule,
        language: AppLanguage,
        onSelect: @escaping () -> Void,
        onOpenRoom: @escaping (String) -> Void,
        onOpenLMS: @escaping (String) -> Void
    ) {
        self.entry = entry
        self.bellSchedule = bellSchedule
        self.language = language
        self.onSelect = onSelect
        self.onOpenRoom = onOpenRoom
        self.onOpenLMS = onOpenLMS
    }

    public var body: some View {
        let isExam = entry.kind.isExam
        let accentColor = isExam ? palette.accentCopper : palette.accentBlue
        let borderColor = isExam
            ? palette.accentCopper.opacity(palette.isDark ? 0.36 : 0.28)
            : nil

        ObsidianCard(
            padding: VAUSpacing.md,
            cornerRadius: VAURadius.card,
            borderColor: borderColor
        ) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                Button(action: onSelect) {
                    HStack(alignment: .top, spacing: VAUSpacing.sm) {
                        timeRail(accentColor: accentColor)

                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            badgeRow

                            Text(entry.subjectName)
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)

                            metadataRows
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if hasQuickActions {
                    ObsidianDivider()
                    quickActionsRow
                }
            }
        }
    }

    private func timeRail(accentColor: Color) -> some View {
        let range = bellSchedule.formattedTimeRange(for: entry)
        let times = range?.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) } ?? []

        return HStack(spacing: VAUSpacing.xs) {
            VStack(alignment: .trailing, spacing: VAUSpacing.xxs) {
                Text(times.first ?? "--:--")
                    .vauTextStyle(.metricCompact)
                    .foregroundStyle(palette.primaryInk)

                Text(times.count > 1 ? times[1] : "--:--")
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(palette.tertiaryInk)

                Text("T\(entry.periodRangeLabel)")
                    .vauTextStyle(.code)
                    .foregroundStyle(accentColor)
                    .padding(.top, 2)
            }
            .frame(width: 54, alignment: .trailing)

            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(accentColor)
                .frame(width: 2.5)
                .frame(minHeight: 56)
                .accessibilityHidden(true)
        }
    }

    private var badgeRow: some View {
        HStack(spacing: VAUSpacing.xs) {
            if let exam = entry.kind.examMetadata {
                StatusPill(
                    L10n.string("schedule.exam_badge", language: language),
                    tone: .copper,
                    systemImage: "doc.text.magnifyingglass",
                    compact: true
                )
                if let seat = exam.seatNumber, !seat.isEmpty {
                    StatusPill(
                        L10n.string("schedule.seat_no", language: language, arguments: ["seat": seat]),
                        tone: .neutral,
                        compact: true
                    )
                }
                if let duration = exam.durationMinutes, duration > 0 {
                    Text(
                        L10n.string(
                            "schedule.duration_minutes",
                            language: language,
                            arguments: ["minutes": "\(duration)"]
                        )
                    )
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(palette.accentCopper)
                }
            } else {
                StatusPill(
                    L10n.string("schedule.lesson_badge", language: language),
                    tone: .blue,
                    compact: true
                )
            }
            Spacer(minLength: 0)
        }
    }

    private var metadataRows: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
            if let roomCode = entry.roomCode, !roomCode.isEmpty {
                Label(
                    L10n.string("schedule.room", language: language, arguments: ["room": roomCode]),
                    systemImage: "mappin.and.ellipse"
                )
                .vauTextStyle(.footnoteMedium)
                .foregroundStyle(palette.secondaryInk)
            }

            if let exam = entry.kind.examMetadata {
                let examParts = [
                    exam.formatTitle,
                    exam.sitting.map {
                        L10n.string("schedule.exam_sitting", language: language, arguments: ["sitting": "\($0)"])
                    },
                ].compactMap { $0 }

                if !examParts.isEmpty {
                    Text(examParts.joined(separator: "  |  "))
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.accentCopper)
                }
            } else if let lecturer = entry.lecturerName, !lecturer.isEmpty {
                Label(
                    L10n.string("schedule.lecturer", language: language, arguments: ["name": lecturer]),
                    systemImage: "person"
                )
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
            }
        }
    }

    private var hasQuickActions: Bool {
        (entry.roomCode?.isEmpty == false) || (entry.effectiveLMSCourseID != nil)
    }

    private var quickActionsRow: some View {
        HStack(spacing: VAUSpacing.xs) {
            if let roomCode = entry.roomCode, !roomCode.isEmpty {
                Button {
                    onOpenRoom(roomCode)
                } label: {
                    Label(
                        L10n.string("schedule.directions", language: language),
                        systemImage: "location.north.line"
                    )
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.accentCopper)
                    .padding(.horizontal, VAUSpacing.sm)
                    .padding(.vertical, 7)
                    .background(palette.subtleCopperFill, in: Capsule())
                }
                .buttonStyle(.obsidianPressable)
            }

            if let lmsID = entry.effectiveLMSCourseID {
                Button {
                    onOpenLMS(lmsID)
                } label: {
                    Label(
                        L10n.string("schedule.open_lms", language: language),
                        systemImage: "arrow.up.forward.app"
                    )
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.accentBlue)
                    .padding(.horizontal, VAUSpacing.sm)
                    .padding(.vertical, 7)
                    .background(palette.subtleBlueFill, in: Capsule())
                }
                .buttonStyle(.obsidianPressable)
            }

            Spacer(minLength: 0)
        }
    }
}
