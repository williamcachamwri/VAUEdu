import SwiftUI
import VAUCore
import VAUDesignSystem

public struct MonthScheduleView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let scheduleStore: ScheduleStore
    private let bellSchedule: PeriodClockSchedule
    private let language: AppLanguage
    private let onSelectDate: (Date) -> Void
    private let onShiftMonth: (Int) -> Void
    private let onJumpToToday: () -> Void
    private let onSelectEntry: (ScheduleEntry) -> Void
    private let onOpenRoom: (String) -> Void
    private let onOpenLMS: (String) -> Void

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: VAUSpacing.xxs),
        count: 7
    )

    public init(
        scheduleStore: ScheduleStore,
        bellSchedule: PeriodClockSchedule,
        language: AppLanguage,
        onSelectDate: @escaping (Date) -> Void,
        onShiftMonth: @escaping (Int) -> Void,
        onJumpToToday: @escaping () -> Void,
        onSelectEntry: @escaping (ScheduleEntry) -> Void,
        onOpenRoom: @escaping (String) -> Void,
        onOpenLMS: @escaping (String) -> Void
    ) {
        self.scheduleStore = scheduleStore
        self.bellSchedule = bellSchedule
        self.language = language
        self.onSelectDate = onSelectDate
        self.onShiftMonth = onShiftMonth
        self.onJumpToToday = onJumpToToday
        self.onSelectEntry = onSelectEntry
        self.onOpenRoom = onOpenRoom
        self.onOpenLMS = onOpenLMS
    }

    public var body: some View {
        let gridCells = scheduleStore.monthGridDays()
        let dayEntries = scheduleStore.entries(on: scheduleStore.selectedDate)

        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            monthHeader
            calendarCard(gridCells: gridCells)
            selectedDayHeader(count: dayEntries.count)

            if dayEntries.isEmpty {
                VAUEmptyStateView(
                    systemImage: "calendar",
                    title: L10n.string("schedule.no_class", language: language)
                )
            } else {
                SwissScheduleTimeline(
                    entries: dayEntries,
                    bellSchedule: bellSchedule,
                    language: language,
                    onSelectEntry: onSelectEntry,
                    onOpenRoom: onOpenRoom,
                    onOpenLMS: onOpenLMS
                )
            }
        }
    }

    private var monthHeader: some View {
        let isCurrentMonth = scheduleStore.calendar.isDate(
            scheduleStore.displayedMonth,
            equalTo: Date(),
            toGranularity: .month
        )

        return HStack(spacing: VAUSpacing.xs) {
            Button {
                onShiftMonth(-1)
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

            Text(formattedMonthTitle(scheduleStore.displayedMonth))
                .vauTextStyle(.headline)
                .foregroundStyle(palette.primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .allowsTightening(true)
                .frame(maxWidth: .infinity)

            if !isCurrentMonth {
                Button(action: onJumpToToday) {
                    Text(L10n.string("schedule.today", language: language))
                        .vauTextStyle(.footnoteMedium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .foregroundStyle(palette.accentCopper)
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, 6)
                        .background(palette.subtleCopperFill, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(
                                palette.accentCopper.opacity(0.28),
                                lineWidth: VAURadius.hairline
                            )
                        }
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.obsidianPressable)
            }

            Button {
                onShiftMonth(1)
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

    private func calendarCard(gridCells: [Date?]) -> some View {
        ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.card) {
            VStack(spacing: VAUSpacing.xs) {
                LazyVGrid(columns: columns, spacing: VAUSpacing.xxs) {
                    ForEach(weekdayHeaders, id: \.self) { label in
                        Text(label)
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.tertiaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                            .frame(maxWidth: .infinity)
                    }
                }

                ObsidianDivider()

                LazyVGrid(columns: columns, spacing: VAUSpacing.xxs) {
                    ForEach(Array(gridCells.enumerated()), id: \.offset) { _, date in
                        if let date {
                            monthDayCell(for: date)
                        } else {
                            Color.clear
                                .frame(height: 40)
                        }
                    }
                }
            }
        }
        .gesture(
            DragGesture(minimumDistance: 36)
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    if value.translation.width < -36 {
                        onShiftMonth(1)
                    } else if value.translation.width > 36 {
                        onShiftMonth(-1)
                    }
                }
        )
    }

    private func monthDayCell(for date: Date) -> some View {
        let isSelected = scheduleStore.calendar.isDate(date, inSameDayAs: scheduleStore.selectedDate)
        let isToday = scheduleStore.calendar.isDateInToday(date)
        let indicators = scheduleStore.dayIndicators(for: date)
        let shape = RoundedRectangle(cornerRadius: VAURadius.compact, style: .continuous)

        return Button {
            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                onSelectDate(date)
            }
        } label: {
            VStack(spacing: 3) {
                Text("\(scheduleStore.calendar.component(.day, from: date))")
                    .vauTextStyle(.metricCompact)
                    .foregroundStyle(
                        isSelected
                            ? palette.primaryInk
                            : (isToday ? palette.accentBlue : palette.primaryInk)
                    )
                    .lineLimit(1)

                HStack(spacing: 3) {
                    if indicators.hasLesson {
                        Circle()
                            .fill(palette.accentBlue)
                            .frame(width: 4.5, height: 4.5)
                    }
                    if indicators.hasExam {
                        Circle()
                            .fill(palette.accentCopper)
                            .frame(width: 4.5, height: 4.5)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(
                isSelected
                    ? (palette.isDark ? palette.elevatedSurface : palette.subtleCopperFill)
                    : Color.clear,
                in: shape
            )
            .overlay {
                if isSelected {
                    shape.strokeBorder(
                        palette.accentCopper.opacity(palette.isDark ? 0.62 : 0.45),
                        lineWidth: 1.0
                    )
                } else if isToday {
                    shape.strokeBorder(palette.accentBlue.opacity(0.45), lineWidth: VAURadius.hairline)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func selectedDayHeader(count: Int) -> some View {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language == .vi ? "vi_VN" : "en_US")
        formatter.dateFormat = language == .vi ? "EEEE, dd/MM/yyyy" : "EEEE, MMM d, yyyy"

        return HStack(spacing: VAUSpacing.xs) {
            Text(formatter.string(from: scheduleStore.selectedDate).capitalized)
                .vauTextStyle(.headline)
                .foregroundStyle(palette.primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .allowsTightening(true)

            Spacer(minLength: VAUSpacing.xs)

            if count > 0 {
                StatusPill("\(count)", tone: .neutral, compact: true)
            }
        }
    }

    private var weekdayHeaders: [String] {
        if language == .vi {
            return ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
        }
        return ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    }

    private func formattedMonthTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language == .vi ? "vi_VN" : "en_US")
        formatter.dateFormat = language == .vi ? "'Tháng' MM / yyyy" : "MMMM yyyy"
        return formatter.string(from: date).capitalized
    }
}
