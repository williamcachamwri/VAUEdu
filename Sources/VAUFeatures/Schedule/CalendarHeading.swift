import SwiftUI
import VAUCore
import VAUDesignSystem

enum ScheduleAgendaFilter: String, CaseIterable, Hashable {
    case all
    case lesson
    case exam
    case lms

    func title(language: AppLanguage) -> String {
        switch self {
        case .all: language == .en ? "All" : "Tất cả"
        case .lesson: language == .en ? "Classes" : "Lịch học"
        case .exam: language == .en ? "Exams" : "Lịch thi"
        case .lms: language == .en ? "LMS Due" : "Hạn LMS"
        }
    }
}

struct ScheduleDayMarkers: Equatable {
    let hasLesson: Bool
    let hasExam: Bool
    let hasPendingLMS: Bool
    let hasCompletedLMS: Bool

    var hasAnyLMS: Bool { hasPendingLMS || hasCompletedLMS }
}

/// Week and month share the same date controls and the same agenda (lessons, exams, and LMS deadlines).
struct SchedulePage: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var filterNamespace
    @State private var filter: ScheduleAgendaFilter = .all

    let store: ScheduleStore
    let mode: ScheduleStore.ViewMode
    let bellSchedule: PeriodClockSchedule
    let language: AppLanguage
    var lmsDeadlines: [LMSDeadlineItem] = []
    let select: (Date) -> Void
    let shift: (Int) -> Void
    let today: () -> Void
    let open: (ScheduleEntry) -> Void
    let room: (String) -> Void
    let lms: (String) -> Void
    var openLMSDeadline: ((LMSDeadlineItem) -> Void)? = nil

    private var deadlinesByDay: [Date: [LMSDeadlineItem]] {
        Dictionary(grouping: lmsDeadlines) { item in
            store.calendar.startOfDay(for: item.dueDate)
        }.mapValues { items in
            items.sorted { lhs, rhs in
                if lhs.isCompleted != rhs.isCompleted { return !lhs.isCompleted }
                return lhs.dueDate < rhs.dueDate
            }
        }
    }

    var body: some View {
        let date = store.selectedDate
        let indexedLMS = deadlinesByDay
        let dayEntries = store.entries(on: date)
        let dayDeadlines = indexedLMS[store.calendar.startOfDay(for: date)] ?? []

        let visibleEntries: [ScheduleEntry] = switch filter {
        case .all: dayEntries
        case .lesson: dayEntries.filter { !$0.kind.isExam }
        case .exam: dayEntries.filter { $0.kind.isExam }
        case .lms: []
        }
        let visibleDeadlines: [LMSDeadlineItem] = switch filter {
        case .all, .lms: dayDeadlines
        case .lesson, .exam: []
        }

        VStack(alignment: .leading, spacing: 14) {
            ScheduleCalendar(
                date: date,
                calendar: store.calendar,
                language: language,
                mode: mode,
                dates: mode == .week ? store.weekDays().map(Optional.some) : store.monthGridDays(),
                markers: { day in
                    let base = store.dayIndicators(for: day)
                    let lmsForDay = indexedLMS[store.calendar.startOfDay(for: day)] ?? []
                    return ScheduleDayMarkers(
                        hasLesson: base.hasLesson,
                        hasExam: base.hasExam,
                        hasPendingLMS: lmsForDay.contains { !$0.isCompleted },
                        hasCompletedLMS: !lmsForDay.isEmpty && lmsForDay.allSatisfy(\.isCompleted)
                    )
                },
                select: select,
                shift: shift,
                today: today
            )

            if !lmsDeadlines.isEmpty || dayEntries.contains(where: { $0.kind.isExam }) {
                agendaFilterBar(dayEntries: dayEntries, dayDeadlines: dayDeadlines)
            }

            AgendaHeading(
                date: date,
                language: language,
                sessionCount: visibleEntries.count,
                lmsCount: visibleDeadlines.count
            )

            Group {
                if visibleEntries.isEmpty && visibleDeadlines.isEmpty && store.isChangingRange {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 88)
                } else if visibleEntries.isEmpty && visibleDeadlines.isEmpty {
                    VAUEmptyStateView(
                        systemImage: filter == .lms ? "graduationcap" : "calendar",
                        title: emptyMessage
                    )
                } else {
                    ScheduleAgenda(
                        entries: visibleEntries,
                        lmsDeadlines: visibleDeadlines,
                        bellSchedule: bellSchedule,
                        language: language,
                        open: open,
                        room: room,
                        lms: lms,
                        openLMSDeadline: openLMSDeadline
                    )
                }
            }
            .id("\(date.timeIntervalSince1970)-\(filter.rawValue)")
            .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 5)))
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: date)
        .animation(reduceMotion ? nil : VAUAnimation.snappy, value: filter)
        .vauSensoryFeedback(trigger: date, style: .selection)
        .vauSensoryFeedback(trigger: filter, style: .selection)
    }

    private var emptyMessage: String {
        switch filter {
        case .all:
            L10n.string("schedule.no_class", language: language)
        case .lesson:
            L10n.string("schedule.no_class", language: language)
        case .exam:
            language == .en ? "No exams on this day" : "Không có lịch thi trong ngày này"
        case .lms:
            language == .en ? "No LMS deadlines on this day" : "Không có hạn nộp LMS trong ngày này"
        }
    }

    private func agendaFilterBar(
        dayEntries: [ScheduleEntry],
        dayDeadlines: [LMSDeadlineItem]
    ) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(ScheduleAgendaFilter.allCases, id: \.self) { option in
                    let active = filter == option
                    let badgeCount: Int = switch option {
                    case .all: 0
                    case .lesson: dayEntries.filter { !$0.kind.isExam }.count
                    case .exam: dayEntries.filter { $0.kind.isExam }.count
                    case .lms: dayDeadlines.count
                    }
                    Button {
                        filter = option
                    } label: {
                        HStack(spacing: 5) {
                            filterDot(for: option, active: active)
                            Text(option.title(language: language))
                                .font(.footnote.weight(.semibold))
                            if badgeCount > 0 {
                                Text("\(badgeCount)")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .opacity(active ? 0.9 : 0.72)
                            }
                        }
                        .foregroundStyle(active ? palette.canvas : palette.secondaryInk)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background {
                            if active {
                                Capsule()
                                    .fill(palette.primaryInk)
                                    .matchedGeometryEffect(id: "schedule-filter", in: filterNamespace)
                            } else {
                                Capsule()
                                    .fill(palette.surface)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 1)
        }
    }

    @ViewBuilder
    private func filterDot(for option: ScheduleAgendaFilter, active: Bool) -> some View {
        switch option {
        case .all:
            EmptyView()
        case .lesson:
            Capsule()
                .fill(active ? palette.canvas : palette.accentBlue)
                .frame(width: 8, height: 4)
        case .exam:
            Rectangle()
                .fill(active ? palette.canvas : palette.accentCopper)
                .frame(width: 5, height: 5)
                .rotationEffect(.degrees(45))
        case .lms:
            Circle()
                .fill(active ? palette.canvas : palette.success)
                .frame(width: 5.5, height: 5.5)
        }
    }
}

struct ScheduleCalendar: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type
    @Namespace private var highlight
    let date: Date
    let calendar: Calendar
    let language: AppLanguage
    let mode: ScheduleStore.ViewMode
    let dates: [Date?]
    let markers: (Date) -> ScheduleDayMarkers
    let select: (Date) -> Void
    let shift: (Int) -> Void
    let today: () -> Void

    private var weekdays: [String] {
        language == .vi ? ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
                        : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    }

    var body: some View {
        VStack(spacing: 6) {
            navigation
                .padding(.leading, 8)
            if mode == .month {
                HStack(spacing: 0) {
                    ForEach(weekdays, id: \.self) { day in
                        Text(day).font(.caption.weight(.medium))
                            .foregroundStyle(palette.secondaryInk)
                            .frame(maxWidth: .infinity)
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .accessibilityHidden(true)
            }
            let labels = weekdays
            VStack(spacing: 0) {
                ForEach(0..<(dates.count / 7), id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            if let day = dates[row * 7 + column] {
                                cell(day, label: labels[column])
                            } else {
                                Color.clear.frame(maxWidth: .infinity).frame(height: 44)
                            }
                        }
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .background(palette.surface, in: .rect(cornerRadius: 22))
        .simultaneousGesture(
            DragGesture(minimumDistance: 32).onEnded { gesture in
                let delta = gesture.translation
                guard abs(delta.width) > max(32, 1.35 * abs(delta.height)) else { return }
                shift(delta.width < 0 ? 1 : -1)
            }
        )
    }

    private var navigation: some View {
        let locale = Locale(identifier: language == .vi ? "vi_VN" : "en_US")
        let title = date.formatted(.dateTime.month(.wide).year().locale(locale))
        let layout = type >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 4))
        return layout {
            Text(title.prefix(1).uppercased() + title.dropFirst())
                .font(.headline)
                .foregroundStyle(palette.primaryInk)
                .lineLimit(type >= .xxLarge ? nil : 1)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                if !calendar.isDateInToday(date) {
                    Button(action: today) {
                        Text(L10n.string("schedule.today", language: language))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.accentBlue)
                            .frame(minHeight: 44)
                    }
                }
                ForEach([-1, 1], id: \.self) { step in
                    Button { shift(step) } label: {
                        VAUIcon(step < 0 ? "chevron.left" : "chevron.right")
                            .font(.subheadline)
                            .foregroundStyle(palette.primaryInk)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(L10n.string(step < 0 ? "schedule.previous" : "schedule.next", language: language))
                }
            }
        }
        .buttonStyle(.obsidianPressable)
    }

    private func cell(_ day: Date, label: String) -> some View {
        let selected = calendar.isDate(day, inSameDayAs: date)
        let current = calendar.isDateInToday(day)
        let flags = markers(day)
        let weekly = mode == .week
        let ink = selected ? palette.signInk : (current ? palette.accentBlue : palette.primaryInk)
        let shape = RoundedRectangle(cornerRadius: weekly ? 16 : 13, style: .continuous)
        return Button {
            if !selected { select(day) }
        } label: {
            VStack(spacing: weekly ? 5 : 2) {
                if weekly {
                    Text(label).font(.caption.weight(.medium))
                        .foregroundStyle(selected || current ? ink : palette.secondaryInk)
                }
                Text("\(calendar.component(.day, from: day))")
                    .font(weekly ? .title3.bold() : .body.weight(selected || current ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                HStack(spacing: 3.5) {
                    if flags.hasLesson {
                        Capsule().fill(selected ? ink : palette.accentBlue).frame(width: 9, height: 4)
                    }
                    if flags.hasExam {
                        Rectangle().fill(selected ? ink : palette.accentCopper)
                            .frame(width: 5, height: 5).rotationEffect(.degrees(45))
                    }
                    if flags.hasPendingLMS {
                        Circle().fill(selected ? ink : palette.warning).frame(width: 5, height: 5)
                    } else if flags.hasCompletedLMS {
                        Circle().fill(selected ? ink : palette.success).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 6)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: weekly ? 72 : 44)
            .background {
                if selected {
                    if reduceMotion {
                        shape.fill(palette.accentBlue)
                    } else {
                        shape.fill(palette.accentBlue).matchedGeometryEffect(id: "day", in: highlight)
                    }
                } else if current {
                    shape.strokeBorder(palette.accentBlue.opacity(0.6), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).day().month(.wide).year()
            .locale(Locale(identifier: language == .vi ? "vi_VN" : "en_US"))))
        .accessibilityValue([
            current ? L10n.string("schedule.today", language: language) : nil,
            flags.hasLesson ? L10n.string("schedule.lesson_badge", language: language) : nil,
            flags.hasExam ? L10n.string("schedule.exam_badge", language: language) : nil,
            flags.hasAnyLMS ? (language == .en ? "LMS deadline" : "Hạn nộp LMS") : nil,
        ].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct AgendaHeading: View {
    @Environment(\.vauPalette) private var palette
    let date: Date
    let language: AppLanguage
    let sessionCount: Int
    var lmsCount: Int = 0

    var body: some View {
        let locale = Locale(identifier: language == .vi ? "vi_VN" : "en_US")
        let label = date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(locale))
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label.prefix(1).uppercased() + label.dropFirst())
                .font(.system(.title3, weight: .semibold))
                .foregroundStyle(palette.primaryInk)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            let summary = summaryLabel
            if !summary.isEmpty {
                Text(summary)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.secondaryInk)
            }
        }
        .padding(.top, 2)
        .padding(.horizontal, 3)
    }

    private var summaryLabel: String {
        var parts: [String] = []
        if sessionCount > 0 {
            parts.append(
                L10n.string(
                    sessionCount == 1 ? "schedule.one_session" : "schedule.sessions",
                    language: language,
                    arguments: ["count": "\(sessionCount)"]
                )
            )
        }
        if lmsCount > 0 {
            parts.append(
                language == .en
                    ? "\(lmsCount) LMS"
                    : "\(lmsCount) hạn LMS"
            )
        }
        return parts.joined(separator: " · ")
    }
}
