import SwiftUI
import VAUCore
import VAUDesignSystem

/// Week and month share the same date controls and the same agenda.
struct SchedulePage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let store: ScheduleStore
    let mode: ScheduleStore.ViewMode
    let bellSchedule: PeriodClockSchedule
    let language: AppLanguage
    let select: (Date) -> Void
    let shift: (Int) -> Void
    let today: () -> Void
    let open: (ScheduleEntry) -> Void
    let room: (String) -> Void
    let lms: (String) -> Void

    var body: some View {
        let date = store.selectedDate
        let entries = store.entries(on: date)
        VStack(alignment: .leading, spacing: 16) {
            ScheduleCalendar(
                date: date, calendar: store.calendar, language: language, mode: mode,
                dates: mode == .week ? store.weekDays().map(Optional.some) : store.monthGridDays(),
                markers: store.dayIndicators, select: select, shift: shift, today: today
            )
            AgendaHeading(date: date, language: language, count: entries.count)
            Group {
                if entries.isEmpty && store.isChangingRange {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 88)
                } else if entries.isEmpty {
                    VAUEmptyStateView(systemImage: "calendar",
                                      title: L10n.string("schedule.no_class", language: language))
                } else {
                    ScheduleAgenda(entries: entries, bellSchedule: bellSchedule, language: language,
                                   open: open, room: room, lms: lms)
                }
            }
            .id(date)
            .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 5)))
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: date)
        .vauSensoryFeedback(trigger: date, style: .selection)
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
    let markers: (Date) -> (hasLesson: Bool, hasExam: Bool)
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
                        Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                            .font(.subheadline.bold())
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
                HStack(spacing: 4) {
                    if flags.hasLesson {
                        Capsule().fill(selected ? ink : palette.accentBlue).frame(width: 10, height: 4)
                    }
                    if flags.hasExam {
                        Rectangle().fill(selected ? ink : palette.accentCopper)
                            .frame(width: 5, height: 5).rotationEffect(.degrees(45))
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
        .accessibilityValue([current ? L10n.string("schedule.today", language: language) : nil,
                             flags.hasLesson ? L10n.string("schedule.lesson_badge", language: language) : nil,
                             flags.hasExam ? L10n.string("schedule.exam_badge", language: language) : nil]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct AgendaHeading: View {
    @Environment(\.vauPalette) private var palette
    let date: Date
    let language: AppLanguage
    let count: Int

    var body: some View {
        let locale = Locale(identifier: language == .vi ? "vi_VN" : "en_US")
        let label = date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(locale))
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label.prefix(1).uppercased() + label.dropFirst())
                .font(.system(.title3, weight: .semibold))
                .foregroundStyle(palette.primaryInk)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if count > 0 {
                Text(L10n.string(count == 1 ? "schedule.one_session" : "schedule.sessions",
                                 language: language, arguments: ["count": "\(count)"]))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.secondaryInk)
            }
        }
        .padding(.top, 5)
        .padding(.horizontal, 3)
    }
}
