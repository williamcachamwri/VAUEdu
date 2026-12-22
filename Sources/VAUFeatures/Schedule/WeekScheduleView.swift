import SwiftUI
import VAUCore
import VAUDesignSystem

public struct WeekScheduleView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var weekdayPillNamespace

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
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .allowsTightening(true)
                .frame(maxWidth: .infinity)

            if !isTodaySelected {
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
                    .vauTextStyle(.code)
                    .foregroundStyle(
                        isSelected
                            ? palette.accentCopper
                            : (isToday ? palette.accentBlue : palette.tertiaryInk)
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)

                Text("\(scheduleStore.calendar.component(.day, from: day))")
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
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, VAUSpacing.xs)
            .background {
                if isSelected {
                    selectedDayPill(shape: cellShape)
                }
            }
            .overlay {
                if isToday && !isSelected {
                    cellShape.strokeBorder(
                        palette.accentBlue.opacity(0.40),
                        lineWidth: VAURadius.hairline
                    )
                }
            }
            .contentShape(cellShape)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func selectedDayPill(shape: RoundedRectangle) -> some View {
        let pill = shape
            .fill(palette.isDark ? palette.elevatedSurface : palette.subtleCopperFill)
            .overlay {
                shape.strokeBorder(
                    palette.accentCopper.opacity(palette.isDark ? 0.62 : 0.45),
                    lineWidth: 1.0
                )
            }

        if reduceMotion {
            pill
        } else {
            pill.matchedGeometryEffect(id: "vau-weekday-pill", in: weekdayPillNamespace)
        }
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

struct SwissScheduleTimeline: View {
    @Environment(\.vauPalette) private var palette

    let entries: [ScheduleEntry]
    let bellSchedule: PeriodClockSchedule
    let language: AppLanguage
    let onSelectEntry: (ScheduleEntry) -> Void
    let onOpenRoom: (String) -> Void
    let onOpenLMS: (String) -> Void

    var body: some View {
        ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        ObsidianDivider(inset: 78)
                    }
                    SwissTimelineSessionRow(
                        entry: entry,
                        bellSchedule: bellSchedule,
                        language: language,
                        isFirst: index == 0,
                        isLast: index == entries.count - 1,
                        onSelect: { onSelectEntry(entry) },
                        onOpenRoom: onOpenRoom,
                        onOpenLMS: onOpenLMS
                    )
                }
            }
        }
    }
}

private struct SwissTimelineSessionRow: View {
    @Environment(\.vauPalette) private var palette

    let entry: ScheduleEntry
    let bellSchedule: PeriodClockSchedule
    let language: AppLanguage
    let isFirst: Bool
    let isLast: Bool
    let onSelect: () -> Void
    let onOpenRoom: (String) -> Void
    let onOpenLMS: (String) -> Void

    var body: some View {
        let isExam = entry.kind.isExam
        let range = bellSchedule.formattedTimeRange(for: entry)
        let times = range?.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) } ?? []

        HStack(alignment: .top, spacing: 0) {
            // Left monospaced time rail.
            VStack(alignment: .trailing, spacing: 3) {
                Text(times.first ?? "--:--")
                    .vauTextStyle(.metricCompact)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)

                Text(times.count > 1 ? times[1] : "--:--")
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(palette.tertiaryInk)
                    .lineLimit(1)

                Text("T\(entry.periodRangeLabel)")
                    .vauTextStyle(.code)
                    .foregroundStyle(isExam ? palette.accentCopper : palette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
                    .padding(.top, 2)
            }
            .frame(width: 54, alignment: .trailing)
            .padding(.top, VAUSpacing.md)
            .padding(.bottom, VAUSpacing.md)
            .padding(.leading, VAUSpacing.sm)

            // Continuous vertical hairline spine with session node.
            ZStack(alignment: .top) {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(isFirst ? Color.clear : palette.hairline)
                        .frame(width: 1, height: 22)

                    Rectangle()
                        .fill(isLast ? Color.clear : palette.hairline)
                        .frame(width: 1)
                        .frame(maxHeight: .infinity)
                }

                if isExam {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(palette.accentCopper)
                        .frame(width: 8, height: 8)
                        .rotationEffect(.degrees(45))
                        .padding(.top, 19)
                } else {
                    Circle()
                        .fill(palette.surface)
                        .frame(width: 8, height: 8)
                        .overlay {
                            Circle()
                                .strokeBorder(palette.accentBlue, lineWidth: 1.75)
                        }
                        .padding(.top, 19)
                }
            }
            .frame(width: 24)
            .accessibilityHidden(true)

            // Main session content column with exclusive copper left rail for exams.
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                Button(action: onSelect) {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        headerTagStrip

                        Text(entry.subjectName)
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .truncationMode(.tail)
                            .fixedSize(horizontal: false, vertical: true)

                        metadataLines
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if hasQuickActions {
                    quickActionsStrip
                        .padding(.top, 2)
                }
            }
            .padding(.vertical, VAUSpacing.md)
            .padding(.trailing, VAUSpacing.md)
            .padding(.leading, isExam ? VAUSpacing.sm : VAUSpacing.xxs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                if isExam {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(palette.accentCopper)
                        .frame(width: 2.5)
                        .padding(.vertical, VAUSpacing.sm)
                }
            }
            .background(isExam ? palette.subtleCopperFill.opacity(palette.isDark ? 0.32 : 0.25) : Color.clear)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var headerTagStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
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
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.accentCopper)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                } else if !entry.courseCode.isEmpty {
                    Text(entry.courseCode)
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
    }

    private var metadataLines: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let roomCode = entry.roomCode, !roomCode.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(VAUType.footnote)
                        .foregroundStyle(entry.kind.isExam ? palette.accentCopper : palette.secondaryInk)
                    Text(L10n.string("schedule.room", language: language, arguments: ["room": roomCode]))
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }

            if let exam = entry.kind.examMetadata {
                let examParts = [
                    exam.formatTitle,
                    exam.sitting.map {
                        L10n.string("schedule.exam_sitting", language: language, arguments: ["sitting": "\($0)"])
                    },
                ].compactMap { $0 }

                if !examParts.isEmpty {
                    Text(examParts.joined(separator: "  ·  "))
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.accentCopper)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if let lecturer = entry.lecturerName, !lecturer.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "person")
                        .font(VAUType.footnote)
                        .foregroundStyle(palette.tertiaryInk)
                    Text(L10n.string("schedule.lecturer", language: language, arguments: ["name": lecturer]))
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
    }

    private var hasQuickActions: Bool {
        (entry.roomCode?.isEmpty == false) || (entry.effectiveLMSCourseID != nil)
    }

    private var quickActionsStrip: some View {
        HStack(spacing: VAUSpacing.xs) {
            if let roomCode = entry.roomCode, !roomCode.isEmpty {
                Button {
                    onOpenRoom(roomCode)
                } label: {
                    HStack(spacing: VAUSpacing.xxs) {
                        Image(systemName: "location.north.line")
                            .font(VAUType.footnoteMedium)
                        Text(L10n.string("schedule.directions", language: language))
                            .vauTextStyle(.footnoteMedium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                            .allowsTightening(true)
                    }
                    .foregroundStyle(palette.accentCopper)
                    .padding(.horizontal, VAUSpacing.sm)
                    .padding(.vertical, 6)
                    .background(palette.subtleCopperFill, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(
                            palette.accentCopper.opacity(0.24),
                            lineWidth: VAURadius.hairline
                        )
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.obsidianPressable)
            }

            if let lmsID = entry.effectiveLMSCourseID {
                Button {
                    onOpenLMS(lmsID)
                } label: {
                    HStack(spacing: VAUSpacing.xxs) {
                        Image(systemName: "arrow.up.forward.app")
                            .font(VAUType.footnoteMedium)
                        Text(L10n.string("schedule.open_lms", language: language))
                            .vauTextStyle(.footnoteMedium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                            .allowsTightening(true)
                    }
                    .foregroundStyle(palette.accentBlue)
                    .padding(.horizontal, VAUSpacing.sm)
                    .padding(.vertical, 6)
                    .background(palette.subtleBlueFill, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(
                            palette.accentBlue.opacity(0.24),
                            lineWidth: VAURadius.hairline
                        )
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.obsidianPressable)
            }

            Spacer(minLength: 0)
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
        ObsidianCard(
            padding: 0,
            cornerRadius: VAURadius.card,
            borderColor: entry.kind.isExam
                ? palette.accentCopper.opacity(palette.isDark ? 0.36 : 0.28)
                : nil
        ) {
            SwissTimelineSessionRow(
                entry: entry,
                bellSchedule: bellSchedule,
                language: language,
                isFirst: true,
                isLast: true,
                onSelect: onSelect,
                onOpenRoom: onOpenRoom,
                onOpenLMS: onOpenLMS
            )
        }
    }
}
