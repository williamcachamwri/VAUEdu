import SwiftUI
import VAUCore
import VAUDesignSystem

/// Interactive visual Mon–Sun × Morning/Afternoon/Evening timetable grid with live
/// candidate-class preview overlay and instant period-conflict highlighting.
struct CourseRegistrationWeeklyGrid: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let entries: [WeeklyGridEntry]
    let language: AppLanguage
    var previewLabel: String? = nil
    var onClearPreview: (() -> Void)? = nil
    var onFocusRoom: ((String) -> Void)? = nil

    @State private var selectedDayFilter: Int? = nil // nil = whole week matrix
    @State private var selectedKindFilter: ScheduleVisualKind? = nil
    @State private var inspectedEntry: WeeklyGridEntry? = nil
    @Namespace private var filterNamespace

    private var isVI: Bool { language == .vi }
    private let days = Array(2...8)

    private var filteredEntries: [WeeklyGridEntry] {
        entries.filter { entry in
            if let kind = selectedKindFilter, !entry.isPreview, entry.visualKind != kind {
                return false
            }
            if let day = selectedDayFilter, entry.dayOfWeek != day {
                return false
            }
            return true
        }
    }

    private var previewEntries: [WeeklyGridEntry] {
        entries.filter(\.isPreview)
    }

    private var previewConflicts: [String] {
        Array(Set(previewEntries.flatMap(\.conflictsWithTitles))).sorted()
    }

    private var totalConflictDays: Set<Int> {
        Set(entries.filter(\.hasConflict).map(\.dayOfWeek))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            if let previewLabel, !previewEntries.isEmpty {
                previewStatusBanner(label: previewLabel)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if !totalConflictDays.isEmpty && previewEntries.isEmpty {
                conflictOverviewBanner
            }

            dayFilterRibbon
            kindLegendBar

            if filteredEntries.isEmpty {
                ObsidianCard {
                    VStack(spacing: VAUSpacing.xs) {
                        VAUIcon("calendar.badge.clock")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(palette.tertiaryInk)
                        Text(isVI ? "Chưa có khung tiết trong chế độ lọc này" : "No timetable slots match this filter")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primaryInk)
                        Text(
                            isVI
                                ? "Chọn ngày khác hoặc chuyển về Cả tuần để xem toàn bộ lưới tiết."
                                : "Pick another day or switch to All Week to see the full grid."
                        )
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, VAUSpacing.md)
                }
            } else if selectedDayFilter != nil {
                singleDayDetailList
            } else {
                weekMatrixGrid
            }
        }
        .animation(reduceMotion ? nil : VAUAnimation.snappy, value: selectedDayFilter)
        .animation(reduceMotion ? nil : VAUAnimation.snappy, value: selectedKindFilter)
        .sheet(item: $inspectedEntry) { entry in
            entryDetailSheet(entry)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Preview & Conflict Banners

    private func previewStatusBanner(label: String) -> some View {
        let hasCollision = !previewConflicts.isEmpty
        let tone: Color = hasCollision ? palette.danger : palette.success
        return ObsidianCard(padding: VAUSpacing.sm, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: hasCollision ? "exclamationmark.triangle.fill" : "checkmark.shield.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tone)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            hasCollision
                                ? (isVI ? "Phát hiện trùng tiết khi xem thử" : "Schedule conflict detected")
                                : (isVI ? "Không trùng tiết — hợp lệ" : "No conflicts detected")
                        )
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(tone)
                        Text(label)
                            .font(.caption)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    if let onClearPreview {
                        Button(action: onClearPreview) {
                            Text(isVI ? "Bỏ xem thử" : "Clear")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.secondaryInk)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(palette.elevatedSurface, in: Capsule())
                        }
                        .buttonStyle(.obsidianPressable)
                    }
                }
                if hasCollision {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(previewConflicts, id: \.self) { conflict in
                            Text("• \(isVI ? "Trùng với" : "Conflicts with") \(conflict)")
                                .font(.caption)
                                .foregroundStyle(palette.danger)
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(tone.opacity(0.45), lineWidth: 1)
        )
    }

    private var conflictOverviewBanner: some View {
        let dayNames = totalConflictDays.sorted().map { CourseScheduleConflict.shortDayLabel($0, language: language) }.joined(separator: ", ")
        return HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(palette.danger)
            Text(
                isVI
                    ? "Có khung tiết trùng nhau vào \(dayNames). Chạm vào ô viền đỏ để kiểm tra."
                    : "Overlapping classes on \(dayNames). Tap highlighted tiles to inspect."
            )
            .font(.caption.weight(.medium))
            .foregroundStyle(palette.primaryInk)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.danger.opacity(palette.isDark ? 0.14 : 0.10), in: .rect(cornerRadius: 14))
    }

    // MARK: - Day Strip & Legend

    private var dayFilterRibbon: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                dayPill(day: nil, title: isVI ? "Cả tuần" : "All Week", count: entries.count, hasConflict: !totalConflictDays.isEmpty)
                ForEach(days, id: \.self) { day in
                    let dayItems = entries.filter { $0.dayOfWeek == day }
                    let conflict = dayItems.contains(where: \.hasConflict)
                    dayPill(
                        day: day,
                        title: CourseScheduleConflict.shortDayLabel(day, language: language),
                        count: dayItems.count,
                        hasConflict: conflict
                    )
                }
            }
            .padding(3)
        }
    }

    private func dayPill(day: Int?, title: String, count: Int, hasConflict: Bool) -> some View {
        let active = selectedDayFilter == day
        return Button {
            selectedDayFilter = day
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                if count > 0 {
                    Text("\(count)")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(
                            active
                                ? palette.canvas.opacity(0.85)
                                : (hasConflict ? palette.danger : palette.secondaryInk)
                        )
                }
                if hasConflict {
                    Circle()
                        .fill(active ? palette.canvas : palette.danger)
                        .frame(width: 5, height: 5)
                }
            }
            .foregroundStyle(active ? palette.canvas : palette.primaryInk)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background {
                if active {
                    Capsule().fill(palette.primaryInk)
                        .matchedGeometryEffect(id: "grid-day-pill", in: filterNamespace)
                } else {
                    Capsule().fill(palette.surface)
                }
            }
            .overlay {
                if !active && hasConflict {
                    Capsule().stroke(palette.danger.opacity(0.45), lineWidth: 1)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var kindLegendBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                kindFilterChip(kind: nil, label: isVI ? "Tất cả" : "All", tint: palette.accentBlue)
                kindFilterChip(kind: .theory, label: ScheduleVisualKind.theory.label(language: language), tint: palette.accentBlue)
                kindFilterChip(kind: .practice, label: ScheduleVisualKind.practice.label(language: language), tint: palette.success)
                kindFilterChip(kind: .online, label: ScheduleVisualKind.online.label(language: language), tint: .cyan)
            }
        }
    }

    private func kindFilterChip(kind: ScheduleVisualKind?, label: String, tint: Color) -> some View {
        let active = selectedKindFilter == kind
        return Button {
            selectedKindFilter = (selectedKindFilter == kind) ? nil : kind
        } label: {
            HStack(spacing: 5) {
                if kind != nil {
                    Circle().fill(tint).frame(width: 6, height: 6)
                }
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? tint : palette.secondaryInk)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                active ? tint.opacity(palette.isDark ? 0.20 : 0.14) : palette.surface,
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(active ? tint.opacity(0.45) : palette.hairline, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Full Week Horizontal Matrix (Mon–Sun × Sáng/Chiều/Tối)

    private var weekMatrixGrid: some View {
        let activeDays = days.filter { day in
            day <= 7 || filteredEntries.contains { $0.dayOfWeek == day }
        }
        let colWidth: CGFloat = 132

        return ObsidianCard(padding: 0, cornerRadius: 18) {
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // Header row: Band + Days
                    HStack(spacing: 0) {
                        Text(isVI ? "Buổi" : "Band")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(palette.tertiaryInk)
                            .frame(width: 64, height: 34)
                        ForEach(activeDays, id: \.self) { day in
                            let hasConflict = filteredEntries.contains { $0.dayOfWeek == day && $0.hasConflict }
                            VStack(spacing: 1) {
                                Text(CourseScheduleConflict.dayLabel(day, language: language))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(hasConflict ? palette.danger : palette.primaryInk)
                            }
                            .frame(width: colWidth, height: 34)
                            .overlay(alignment: .leading) {
                                Rectangle().fill(palette.hairline).frame(width: 0.5)
                            }
                        }
                    }
                    .background(palette.elevatedSurface.opacity(0.65))

                    ForEach(ScheduleSessionBand.allCases, id: \.self) { band in
                        Rectangle().fill(palette.hairline).frame(height: 0.5)
                        HStack(alignment: .top, spacing: 0) {
                            VStack(spacing: 2) {
                                Text(band.label(language: language))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(palette.primaryInk)
                                Text(band.periodRangeLabel)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(palette.tertiaryInk)
                            }
                            .frame(width: 64)
                            .padding(.vertical, 12)

                            ForEach(activeDays, id: \.self) { day in
                                let cellItems = filteredEntries.filter {
                                    $0.dayOfWeek == day && $0.sessionBand == band
                                }
                                VStack(alignment: .leading, spacing: 6) {
                                    if cellItems.isEmpty {
                                        Text("·")
                                            .font(.caption)
                                            .foregroundStyle(palette.tertiaryInk.opacity(0.35))
                                            .frame(maxWidth: .infinity, minHeight: 54)
                                    } else {
                                        ForEach(cellItems) { item in
                                            compactGridTile(item)
                                        }
                                    }
                                }
                                .padding(6)
                                .frame(width: colWidth, alignment: .topLeading)
                                .frame(minHeight: 72, alignment: .topLeading)
                                .overlay(alignment: .leading) {
                                    Rectangle().fill(palette.hairline).frame(width: 0.5)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func compactGridTile(_ item: WeeklyGridEntry) -> some View {
        let tint = tileColor(for: item)
        return Button {
            inspectedEntry = item
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(item.periodText)
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(tint)
                    Spacer(minLength: 2)
                    if item.hasConflict {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.danger)
                    } else if item.isPreview {
                        Text(isVI ? "Thử" : "New")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(palette.accentBlue)
                    } else {
                        Text(item.visualKind.shortLabel(language: language))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                }

                Text(item.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                if let room = item.displayRoomCode ?? item.roomName, !room.isEmpty {
                    Text(room)
                        .font(.caption2.monospaced())
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                tint.opacity(palette.isDark ? (item.isPreview ? 0.22 : 0.14) : (item.isPreview ? 0.16 : 0.10)),
                in: .rect(cornerRadius: 11)
            )
            .overlay {
                if item.isPreview {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(tint, style: StrokeStyle(lineWidth: 1.25, dash: [4, 3]))
                } else if item.hasConflict {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(palette.danger, lineWidth: 1.25)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable(scale: 0.97))
    }

    // MARK: - Single Day Detail Cards

    private var singleDayDetailList: some View {
        VStack(spacing: 10) {
            ForEach(filteredEntries) { item in
                let tint = tileColor(for: item)
                Button {
                    inspectedEntry = item
                } label: {
                    ObsidianCard(padding: VAUSpacing.sm, cornerRadius: 16) {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(spacing: 3) {
                                Text(item.periodText)
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(tint)
                                Text(item.sessionBand.label(language: language))
                                    .font(.caption2)
                                    .foregroundStyle(palette.secondaryInk)
                            }
                            .frame(width: 60)
                            .padding(.vertical, 4)

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(item.courseClassCode)
                                        .font(.caption.monospaced().weight(.semibold))
                                        .foregroundStyle(palette.secondaryInk)
                                    Spacer(minLength: 4)
                                    StatusPill(
                                        item.hasConflict
                                            ? (isVI ? "Trùng tiết" : "Conflict")
                                            : item.visualKind.label(language: language),
                                        tone: item.hasConflict ? .danger : pillTone(for: item.visualKind)
                                    )
                                }
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.primaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 10) {
                                    if let room = item.displayRoomCode ?? item.roomName, !room.isEmpty {
                                        Label(room, systemImage: "mappin.and.ellipse")
                                    }
                                    if let lecturer = item.lecturerName, !lecturer.isEmpty {
                                        Label(lecturer, systemImage: "person")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)

                                if item.hasConflict {
                                    Text(
                                        (isVI ? "Trùng với: " : "Overlaps: ")
                                            + item.conflictsWithTitles.joined(separator: ", ")
                                    )
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(palette.danger)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .overlay {
                        if item.hasConflict {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(palette.danger.opacity(0.6), lineWidth: 1)
                        } else if item.isPreview {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(palette.accentBlue, style: StrokeStyle(lineWidth: 1.2, dash: [5, 3]))
                        }
                    }
                }
                .buttonStyle(.obsidianPressable(scale: 0.985))
            }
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
                                value: "\(CourseScheduleConflict.dayLabel(entry.dayOfWeek, language: language)) · \(entry.periodText)"
                            )
                            if let room = entry.displayRoomCode ?? entry.roomName, !room.isEmpty {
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
                       !room.localizedCaseInsensitiveContains("online"),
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
                            .foregroundStyle(.white)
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
        case .online: return .cyan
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
