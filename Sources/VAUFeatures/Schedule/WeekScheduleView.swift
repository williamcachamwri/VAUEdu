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
            CalendarHeading(date: scheduleStore.selectedDate, language: language,
                            showToday: !scheduleStore.calendar.isDateInToday(scheduleStore.selectedDate),
                            shift: onShiftWeek, jumpToToday: onJumpToToday)
            weekDayRibbon(weekDates: weekDates)
            AgendaHeading(date: scheduleStore.selectedDate, language: language, count: dayEntries.count)

            if dayEntries.isEmpty {
                VAUEmptyStateView(
                    systemImage: "calendar.badge.clock",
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

    private func weekDayRibbon(weekDates: [Date]) -> some View {
        HStack(spacing: 3) {
            ForEach(weekDates, id: \.self) { day in
                dayCell(for: day)
            }
        }
        .padding(6)
        .background(palette.surface, in: .rect(cornerRadius: 28))
        .animation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.12), value: scheduleStore.selectedDate)
        .simultaneousGesture(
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
        let cellShape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        return Button {
            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                onSelectDate(day)
            }
        } label: {
            VStack(spacing: VAUSpacing.xxs) {
                Text(weekdayShortLabel(for: day))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(
                        isSelected
                            ? palette.signInk
                            : (isToday ? palette.accentBlue : palette.tertiaryInk)
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)

                Text("\(scheduleStore.calendar.component(.day, from: day))")
                    .font(.title3.weight(.semibold))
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
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func selectedDayPill(shape: RoundedRectangle) -> some View {
        let pill = shape.fill(palette.signFill)

        if reduceMotion {
            pill
        } else {
            pill.matchedGeometryEffect(id: "vau-weekday-pill", in: weekdayPillNamespace)
        }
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

struct ScheduleAgenda: View {
    let entries: [ScheduleEntry]
    let bellSchedule: PeriodClockSchedule
    let language: AppLanguage
    let onSelectEntry: (ScheduleEntry) -> Void
    let onOpenRoom: (String) -> Void
    let onOpenLMS: (String) -> Void

    var body: some View {
        LazyVStack(spacing: 14) {
            ForEach(entries) { entry in
                ScheduleEntryCard(entry: entry, bellSchedule: bellSchedule, language: language,
                                  onSelect: { onSelectEntry(entry) },
                                  onOpenRoom: onOpenRoom, onOpenLMS: onOpenLMS)
            }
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

    @Environment(\.dynamicTypeSize) private var textSize

    public var body: some View {
        let interval = bellSchedule.resolveTimeInterval(for: entry)
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            let progress = Self.liveProgress(in: interval, at: clock.date)
            let layout = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                timeRail
                VStack(alignment: .leading, spacing: 6) {
                    Button(action: onSelect) {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 5) {
                                if progress != nil {
                                    Image(systemName: "waveform")
                                    Text(L10n.string("home.live_now", language: language))
                                } else if entry.kind.isExam {
                                    Image(systemName: "doc.text")
                                    Text(entry.courseCode)
                                } else {
                                    Text(entry.courseCode)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption2.bold())
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(tint)
                            Text(entry.subjectName)
                                .font(.headline)
                                .foregroundStyle(palette.primaryInk)
                            if let metadata {
                                Text(metadata).font(.subheadline).foregroundStyle(palette.secondaryInk)
                            }
                            if let progress {
                                ProgressView(value: progress)
                                    .tint(tint).padding(.vertical, 4)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if entry.roomCode?.isEmpty == false || entry.effectiveLMSCourseID != nil {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 16) { actions }.fixedSize(horizontal: true, vertical: false)
                            VStack(alignment: .leading, spacing: 0) { actions }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tint)
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 15)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(entry.kind.isExam ? palette.subtleCopperFill
                            : progress == nil ? palette.surface : palette.subtleBlueFill,
                            in: .rect(cornerRadius: 21))
            }
        }
    }

    static func liveProgress(in interval: DateInterval?, at now: Date) -> Double? {
        guard let interval, now >= interval.start, now < interval.end else { return nil }
        return now.timeIntervalSince(interval.start) / interval.duration
    }

    private var tint: Color { entry.kind.isExam ? palette.accentCopper : palette.accentBlue }

    private var timeRail: some View {
        let times = bellSchedule.formattedTimeRange(for: entry)?.split(separator: "-")
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? []
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(HStackLayout(spacing: 6))
            : AnyLayout(VStackLayout(alignment: .trailing, spacing: 5))
        return layout {
            Text(times.first ?? "–").font(.headline).foregroundStyle(palette.primaryInk)
            Text(times.count > 1 ? times[1] : "–").font(.subheadline).foregroundStyle(palette.secondaryInk)
            Text((language == .vi ? "T" : "P") + entry.periodRangeLabel.replacingOccurrences(of: " - ", with: "–"))
                .font(.caption).foregroundStyle(palette.secondaryInk)
        }
        .monospacedDigit()
        .padding(.top, textSize.isAccessibilitySize ? 0 : 14)
        .accessibilityElement(children: .combine)
    }

    private var metadata: String? {
        guard let exam = entry.kind.examMetadata else { return entry.lecturerName }
        var parts = [L10n.string("schedule.exam_badge", language: language)]
        if let seat = exam.seatNumber, !seat.isEmpty {
            parts.append(L10n.string("schedule.seat_no", language: language, arguments: ["seat": seat]))
        }
        if let minutes = exam.durationMinutes, minutes > 0 {
            parts.append(L10n.string("schedule.duration_minutes", language: language, arguments: ["minutes": "\(minutes)"]))
        }
        if let format = exam.formatTitle { parts.append(format) }
        if let sitting = exam.sitting {
            parts.append(L10n.string("schedule.exam_sitting", language: language, arguments: ["sitting": "\(sitting)"]))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var actions: some View {
        if let room = entry.roomCode, !room.isEmpty {
            Button { onOpenRoom(room) } label: {
                Label(room, systemImage: "mappin.and.ellipse").frame(minHeight: 44)
            }
            .accessibilityHint(L10n.string("schedule.directions", language: language))
        }
        if let id = entry.effectiveLMSCourseID {
            Button { onOpenLMS(id) } label: {
                Label("LMS", systemImage: "arrow.up.right").frame(minHeight: 44)
            }
            .accessibilityLabel(L10n.string("schedule.open_lms", language: language))
        }
    }
}
