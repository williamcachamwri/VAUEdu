import SwiftUI
import VAUCore
import VAUDesignSystem

public struct MonthScheduleView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var selection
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
            CalendarHeading(date: scheduleStore.displayedMonth, language: language,
                            showToday: !scheduleStore.calendar.isDateInToday(scheduleStore.selectedDate),
                            shift: onShiftMonth, jumpToToday: onJumpToToday)
            calendarCard(gridCells: gridCells)
            AgendaHeading(date: scheduleStore.selectedDate, language: language, count: dayEntries.count)

            if dayEntries.isEmpty {
                VAUEmptyStateView(
                    systemImage: "calendar",
                    title: L10n.string("schedule.no_class", language: language)
                )
            } else {
                ScheduleAgenda(
                    entries: dayEntries,
                    bellSchedule: bellSchedule,
                    language: language,
                    onSelectEntry: onSelectEntry,
                    onOpenRoom: onOpenRoom,
                    onOpenLMS: onOpenLMS
                )
                .id(scheduleStore.selectedDate)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: scheduleStore.selectedDate)
        .vauSensoryFeedback(trigger: scheduleStore.selectedDate, style: .selection)
    }

    private func calendarCard(gridCells: [Date?]) -> some View {
        Group {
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
        .padding(10)
        .background(palette.surface, in: .rect(cornerRadius: 24))
        .animation(reduceMotion ? nil : .snappy, value: scheduleStore.selectedDate)
        .simultaneousGesture(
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
        let shape = Circle()

        return Button {
            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                onSelectDate(date)
            }
        } label: {
            VStack(spacing: 3) {
                Text("\(scheduleStore.calendar.component(.day, from: date))")
                    .font(.body.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(
                        isSelected
                            ? palette.signInk
                            : (isToday ? palette.accentBlue : palette.primaryInk)
                    )
                    .lineLimit(1)

                HStack(spacing: 3) {
                    if indicators.hasLesson {
                        Circle()
                            .fill(isSelected ? palette.signInk : palette.accentBlue)
                            .frame(width: 4.5, height: 4.5)
                    }
                    if indicators.hasExam {
                        Rectangle()
                            .fill(isSelected ? palette.signInk : palette.accentCopper)
                            .frame(width: 4.5, height: 4.5)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background {
                if isSelected {
                    if reduceMotion {
                        shape.fill(palette.signFill)
                    } else {
                        shape.fill(palette.signFill).matchedGeometryEffect(id: "date", in: selection)
                    }
                }
            }
            .overlay {
                if isToday && !isSelected {
                    shape.strokeBorder(palette.accentBlue.opacity(0.45), lineWidth: VAURadius.hairline)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var weekdayHeaders: [String] {
        if language == .vi {
            return ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
        }
        return ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    }
}
