import SwiftUI
import VAUCore
import VAUDesignSystem

/// Each row represents one lesson on a specific date in Vietnam.
struct CourseRegistrationWeeklyGrid: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    let entries: [WeeklyGridEntry]
    let language: AppLanguage
    var previewLabel: String? = nil
    var onClearPreview: (() -> Void)? = nil
    var onFocusRoom: ((String) -> Void)? = nil

    @State private var selection: RegistrationWeek?
    @State private var dayFilter: Int?
    @State private var kind: ScheduleVisualKind?
    @State private var inspectedEntry: WeeklyGridEntry?
    @Namespace private var highlight

    private var isVI: Bool { language == .vi }
    private var days: [Int] { Array(2...8) }
    private var dayNames: [String] {
        isVI ? ["Hai", "Ba", "Tư", "Năm", "Sáu", "Bảy", "CN"] : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    }

    private func fullName(_ day: Int) -> String {
        isVI ? (day == 8 ? "Chủ nhật" : "Thứ " + dayNames[day - 2]) : dayNames[day - 2]
    }

    private func stamp(_ date: Date, year: Bool = false) -> String {
        let c = RegistrationWeek.calendar.dateComponents([.day, .month, .year], from: date)
        let value = String(format: "%02d/%02d", c.day ?? 0, c.month ?? 0)
        return year ? "\(value)/\(c.year ?? 0)" : value
    }

    var body: some View {
        let week = selection ?? RegistrationWeek.initial(for: entries)
        let sessions = week.sessions(in: entries)
        let filtered = sessions.filter { kind == nil || $0.visualKind == kind || $0.isPreview }
        let visible = filtered.filter { dayFilter == nil || $0.dayOfWeek == dayFilter }
        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            if let previewLabel {
                previewBanner(previewLabel, sessions: sessions)
            }
            calendarStrip(week, sessions: filtered)
            HStack {
                Button {
                    dayFilter = nil
                } label: {
                    HStack(spacing: VAUSpacing.xs) {
                        if dayFilter != nil { Image(systemName: "arrow.uturn.backward") }
                        Text(isVI ? "Cả tuần" : "Full week")
                    }
                    .font(VAUType.subheadline)
                    .foregroundStyle(dayFilter == nil ? palette.primaryInk : palette.accentBlue)
                }
                .disabled(dayFilter == nil)
                Spacer()
                Menu {
                    Picker(isVI ? "Hình thức học" : "Class type", selection: $kind) {
                        Text(isVI ? "Tất cả" : "All types").tag(nil as ScheduleVisualKind?)
                        ForEach([ScheduleVisualKind.theory, .practice, .online, .exam, .other], id: \.self) { option in
                            Text(option.label(language: language)).tag(Optional(option))
                        }
                    }
                } label: {
                    Label(kind?.label(language: language) ?? (isVI ? "Tất cả" : "All types"),
                          systemImage: "line.3.horizontal.decrease")
                        .font(VAUType.subheadline).foregroundStyle(palette.accentBlue)
                }
            }
            .frame(minHeight: 44)

            if visible.isEmpty {
                VAUEmptyStateView(
                    systemImage: "calendar",
                    title: isVI ? "Không có buổi học" : "No classes",
                    message: kind != nil ? (isVI ? "Thử đổi bộ lọc hình thức học." : "Try another class type.")
                        : (isVI ? "Chọn ngày hoặc tuần khác để xem lịch." : "Select a different day or week.")
                )
            }
            ForEach(days, id: \.self) { day in
                let items = visible.filter { $0.dayOfWeek == day }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(fullName(day)).font(VAUType.headline)
                            Text(stamp(week.date(day))).font(VAUType.metricCompact).foregroundStyle(palette.secondaryInk)
                            Spacer()
                            Text(isVI ? "\(items.count) buổi" : "\(items.count) sessions")
                                .font(VAUType.footnote).foregroundStyle(palette.secondaryInk)
                        }
                        .accessibilityAddTraits(.isHeader)
                        ForEach(items) { item in
                            lesson(item)
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
        .foregroundStyle(palette.primaryInk)
        .animation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion), value: dayFilter)
        .animation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion), value: week)
        .animation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion), value: kind)
        .vauSensoryFeedback(trigger: dayFilter, style: .selection)
        .sheet(item: $inspectedEntry) { item in
            entryDetailSheet(item)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private func calendarStrip(_ week: RegistrationWeek, sessions: [WeeklyGridEntry]) -> some View {
        ObsidianCard(padding: VAUSpacing.xs) {
            VStack(spacing: VAUSpacing.xs) {
                HStack(spacing: 0) {
                    step(-1, week: week)
                    Button {
                        selection = RegistrationWeek(containing: .now)
                        dayFilter = nil
                    } label: {
                        VStack(spacing: VAUSpacing.xxs) {
                            Text("\(stamp(week.monday)) – \(stamp(week.date(8), year: true))")
                                .font(VAUType.metric).foregroundStyle(palette.primaryInk)
                            let current = week == RegistrationWeek(containing: .now)
                            Text(current ? (isVI ? "Tuần này" : "This week") : (isVI ? "Về tuần này" : "Go to this week"))
                                .font(VAUType.footnoteMedium).foregroundStyle(palette.accentBlue)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    step(1, week: week)
                }
                ObsidianDivider()
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                layout {
                    ForEach(days, id: \.self) { day in
                        dayButton(day, week: week, items: sessions.filter { $0.dayOfWeek == day })
                    }
                }
            }
        }
    }

    private func step(_ direction: Int, week: RegistrationWeek) -> some View {
        Button {
            selection = week.advanced(by: direction)
        } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(VAUType.headline).frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable)
        .accessibilityLabel(direction < 0 ? (isVI ? "Tuần trước" : "Previous week") : (isVI ? "Tuần sau" : "Next week"))
    }

    private func dayButton(_ day: Int, week: RegistrationWeek, items: [WeeklyGridEntry]) -> some View {
        let active = dayFilter == day
        let date = week.date(day)
        let today = RegistrationWeek.calendar.isDateInToday(date)
        let conflict = items.contains(where: \.hasConflict)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(spacing: VAUSpacing.xxs))
        return Button {
            dayFilter = active ? nil : day
        } label: {
            layout {
                Text(dayNames[day - 2]).font(VAUType.footnote)
                    .foregroundStyle(active ? palette.onAccent : palette.secondaryInk)
                Text(String(RegistrationWeek.calendar.component(.day, from: date)))
                    .font(VAUType.metric)
                    .foregroundStyle(active ? palette.onAccent : (today ? palette.accentBlue : palette.primaryInk))
                Circle().fill(active ? palette.onAccent : (conflict ? palette.danger : palette.accentBlue))
                    .frame(width: 5, height: 5).opacity(items.isEmpty ? 0 : 1)
            }
            .frame(maxWidth: .infinity, minHeight: 60)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: VAURadius.control).fill(palette.accentBlue)
                        .matchedGeometryEffect(id: "date", in: highlight)
                } else if today {
                    RoundedRectangle(cornerRadius: VAURadius.control).fill(palette.subtleBlueFill)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(fullName(day)), \(stamp(date)), \(items.count) \(isVI ? "buổi" : "sessions")")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func periods(_ entry: WeeklyGridEntry) -> String {
        let number = entry.startPeriod == entry.endPeriod ? "\(entry.startPeriod)" : "\(entry.startPeriod)–\(entry.endPeriod)"
        return isVI ? "Tiết \(number)" : "Periods \(number)"
    }

    private func lesson(_ item: WeeklyGridEntry) -> some View {
        let tone = tileColor(for: item)
        let clock = PeriodClockSchedule.defaultVAU
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(alignment: .top, spacing: VAUSpacing.sm))
        return Button { inspectedEntry = item } label: {
            ObsidianCard(padding: VAUSpacing.sm, borderColor: item.hasConflict ? palette.danger : nil) {
                layout {
                    if let from = clock.slot(for: item.startPeriod), let to = clock.slot(for: item.endPeriod), item.visualKind != .exam {
                        VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                            Text(from.startText).font(VAUType.metric)
                            Text(to.endText).font(VAUType.metricCompact).foregroundStyle(palette.secondaryInk)
                        }
                        .fixedSize()
                    }
                    VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                        Text(item.title).font(VAUType.headline).fixedSize(horizontal: false, vertical: true)
                        Text("\(periods(item)) · \(item.visualKind.label(language: language))")
                            .font(VAUType.footnoteMedium).foregroundStyle(tone)
                        if let room = item.roomName, !room.isEmpty {
                            Label(room, systemImage: item.visualKind == .online ? "video" : "mappin")
                                .font(VAUType.footnote).foregroundStyle(palette.secondaryInk)
                        }
                        if item.isPreview {
                            Label(isVI ? "Xem trước" : "Preview", systemImage: "eye").font(VAUType.footnoteMedium)
                        }
                        if item.hasConflict {
                            Label(isVI ? "Trùng lịch" : "Conflict", systemImage: "exclamationmark.triangle")
                                .font(VAUType.footnoteMedium).foregroundStyle(palette.danger)
                        }
                    }
                    .padding(.leading, VAUSpacing.sm)
                    .overlay(alignment: .leading) { Capsule().fill(tone).frame(width: 3) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !typeSize.isAccessibilitySize {
                        Image(systemName: "chevron.right").font(VAUType.footnote).foregroundStyle(palette.tertiaryInk)
                    }
                }
            }
            .multilineTextAlignment(.leading)
        }
        .buttonStyle(.obsidianPressable)
        .accessibilityElement(children: .combine)
    }

    private func previewBanner(_ title: String, sessions: [WeeklyGridEntry]) -> some View {
        let preview = sessions.filter(\.isPreview)
        let names = Set(preview.flatMap(\.conflictsWithTitles)).sorted()
        return HStack {
            VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                Text(title).font(VAUType.subheadline)
                if preview.isEmpty {
                    Text(isVI ? "Lớp xem trước không học tuần này" : "No preview classes this week")
                } else if names.isEmpty {
                    Text(isVI ? "Không trùng lịch tuần này" : "No conflict this week").foregroundStyle(palette.success)
                } else {
                    Text((isVI ? "Trùng lịch với " : "Conflicts with ") + names.joined(separator: ", "))
                        .foregroundStyle(palette.danger)
                }
            }
            .font(VAUType.footnote)
            Spacer()
            Button(isVI ? "Bỏ xem" : "Clear") { onClearPreview?() }
                .font(VAUType.footnoteMedium).foregroundStyle(palette.accentBlue).frame(minHeight: 44)
        }
    }

    // MARK: - Detail Sheet

    private func entryDetailSheet(_ entry: WeeklyGridEntry) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            StatusPill(entry.visualKind.label(language: language), tone: pillTone(for: entry.visualKind))
                            if entry.isPreview {
                                StatusPill(isVI ? "Đang xem thử" : "Preview", tone: .blue)
                            }
                            if entry.hasConflict {
                                StatusPill(isVI ? "Trùng tiết" : "Conflict", tone: .danger)
                            }
                        }
                        Text(entry.title)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(palette.primaryInk)
                        Text(entry.courseClassCode)
                            .font(.subheadline.monospaced())
                            .foregroundStyle(palette.secondaryInk)
                    }

                    ObsidianCard(padding: 0, cornerRadius: 16) {
                        VStack(spacing: 0) {
                            detailRow(
                                icon: "calendar",
                                label: isVI ? "Lịch học" : "Schedule",
                                value: "\(CourseScheduleConflict.dayLabel(entry.dayOfWeek, language: language)) · \(periods(entry))"
                            )
                            if let room = entry.roomName ?? entry.displayRoomCode, !room.isEmpty {
                                ObsidianDivider(inset: 44)
                                detailRow(icon: "mappin.and.ellipse", label: isVI ? "Phòng học" : "Room", value: room)
                            }
                            if let lecturer = entry.lecturerName, !lecturer.isEmpty {
                                ObsidianDivider(inset: 44)
                                detailRow(icon: "person", label: isVI ? "Giảng viên" : "Lecturer", value: lecturer)
                            }
                            if let pg = entry.practiceGroup {
                                ObsidianDivider(inset: 44)
                                detailRow(
                                    icon: "wrench.and.screwdriver",
                                    label: isVI ? "Nhóm thực hành" : "Lab Group",
                                    value: "\(isVI ? "Nhóm" : "Group") \(pg)"
                                )
                            }
                            if let start = entry.startDate, !start.isEmpty {
                                ObsidianDivider(inset: 44)
                                let range = formatDateSpan(start: start, end: entry.endDate)
                                detailRow(icon: "clock.arrow.circlepath", label: isVI ? "Giai đoạn" : "Dates", value: range)
                            }
                            if entry.totalSessions > 0 {
                                ObsidianDivider(inset: 44)
                                detailRow(
                                    icon: "number",
                                    label: isVI ? "Số buổi" : "Sessions",
                                    value: "\(entry.totalSessions)"
                                )
                            }
                        }
                    }

                    if entry.hasConflict {
                        ObsidianCard(padding: VAUSpacing.sm, cornerRadius: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(
                                    isVI ? "Trùng tiết với học phần khác" : "Conflicting Classes",
                                    systemImage: "exclamationmark.triangle.fill"
                                )
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(palette.danger)
                                ForEach(entry.conflictsWithTitles, id: \.self) { c in
                                    Text("• \(c)")
                                        .font(.footnote)
                                        .foregroundStyle(palette.primaryInk)
                                }
                            }
                        }
                    }

                    if let room = entry.displayRoomCode, !room.isEmpty,
                       entry.visualKind != .online, !room.localizedCaseInsensitiveContains("online"),
                       let onFocusRoom
                    {
                        Button {
                            inspectedEntry = nil
                            onFocusRoom(room)
                        } label: {
                            Label(
                                isVI ? "Chỉ đường đến phòng \(room)" : "Directions to \(room)",
                                systemImage: "map.fill"
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(palette.accentBlue, in: .rect(cornerRadius: 14))
                        }
                        .buttonStyle(.obsidianPressable)
                    }
                }
                .padding(VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.md)
            }
            .background(palette.canvas)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(isVI ? "Đóng" : "Done") { inspectedEntry = nil }
                }
            }
        }
    }

    private func detailRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(palette.accentBlue)
                .frame(width: 22)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(palette.secondaryInk)
            Spacer(minLength: 8)
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(palette.primaryInk)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func tileColor(for item: WeeklyGridEntry) -> Color {
        if item.hasConflict { return palette.danger }
        if item.isPreview { return palette.accentBlue }
        switch item.visualKind {
        case .theory: return palette.accentBlue
        case .practice: return palette.success
        case .online: return palette.accentCopper
        case .exam: return palette.accentCopper
        case .other: return palette.secondaryInk
        }
    }

    private func pillTone(for kind: ScheduleVisualKind) -> StatusPillTone {
        switch kind {
        case .theory: return .blue
        case .practice: return .success
        case .online: return .blue
        case .exam: return .copper
        case .other: return .neutral
        }
    }

    private func formatDateSpan(start: String, end: String?) -> String {
        let s = Self.formatShortDate(start)
        if let end, !end.isEmpty, end.prefix(10) != start.prefix(10) {
            return "\(s) – \(Self.formatShortDate(end))"
        }
        return s
    }

    static func formatShortDate(_ iso: String) -> String {
        let prefix = String(iso.prefix(10))
        let parts = prefix.split(separator: "-")
        guard parts.count == 3 else { return prefix }
        return "\(parts[2])/\(parts[1])/\(parts[0])"
    }
}
