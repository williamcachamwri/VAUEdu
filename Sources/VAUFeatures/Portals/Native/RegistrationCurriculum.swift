import SwiftUI
import VAUCore
import VAUDesignSystem

struct RegistrationCurriculum: View {
    let program: SVFrameworkProgram
    let summary: SVEnrollmentSummary?
    let language: AppLanguage
    let showSchedule: (SVEnrolledCourse) -> Void
    let findCourse: (SVFrameworkCourse) -> Void

    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var semester: Int?
    @State private var expanded: String?
    @State private var search = ""
    @State private var filter = Filter.all

    private enum Filter: CaseIterable {
        case all, enrolled, remaining, passed, failed

        func label(_ vi: Bool) -> String {
            switch self {
            case .all: vi ? "Tất cả" : "All"
            case .enrolled: vi ? "Đã đăng ký" : "Enrolled"
            case .remaining: vi ? "Cần học" : "Remaining"
            case .passed: vi ? "Đã đạt" : "Passed"
            case .failed: vi ? "Chưa đạt" : "Failed"
            }
        }
    }

    private var vi: Bool { language == .vi }

    private var current: SVFrameworkSemester? {
        if let chosen = program.semesters.first(where: { $0.number == semester }) { return chosen }
        let candidates = program.semesters.map { term in
            (term, term.courses.filter { summary?.enrollment(for: $0.code) != nil }.count)
        }
        if let best = candidates.max(by: { $0.1 < $1.1 }), best.1 > 0 { return best.0 }
        return program.semesters.first { $0.passedCredits < $0.credits } ?? program.semesters.first
    }

    private func matches(_ course: SVFrameworkCourse) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.isEmpty || course.name.localizedStandardContains(query) || course.code.contains(query) else { return false }
        let enrolled = summary?.enrollment(for: course.code) != nil
        switch filter {
        case .all: return true
        case .enrolled: return enrolled
        case .remaining: return !enrolled && (course.result == .pending || course.result == .failed)
        case .passed: return course.result == .passed
        case .failed: return course.result == .failed
        }
    }

    var body: some View {
        let searching = !search.isEmpty || filter != .all
        let terms = searching ? program.semesters.filter { $0.courses.contains(where: matches) } : [current].compactMap { $0 }
        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            progress
            HStack(spacing: VAUSpacing.xs) {
                RegistrationSearch(text: $search, prompt: vi ? "Tìm trong toàn khóa" : "Search all semesters")
                Menu {
                    Picker(vi ? "Trạng thái" : "Status", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { value in Text(value.label(vi)).tag(value) }
                    }
                } label: {
                    Image(systemName: filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                        .font(VAUType.headline).foregroundStyle(palette.accentBlue)
                        .frame(width: 44, height: 44)
                        .background(palette.surface, in: .rect(cornerRadius: VAURadius.control))
                }
                .accessibilityLabel(vi ? "Lọc theo trạng thái" : "Filter by status")
            }
            if filter != .all {
                Button { filter = .all } label: {
                    Label(filter.label(vi), systemImage: "xmark.circle.fill").font(VAUType.subheadline)
                }
            }
            if terms.isEmpty {
                VAUEmptyStateView(systemImage: "magnifyingglass", title: vi ? "Không tìm thấy học phần" : "No matches",
                                  message: vi ? "Thử đổi từ khóa hoặc bộ lọc." : "Try another search or filter.")
            }
            ForEach(terms) { term in
                semesterHeader(term, searching: searching)
                ForEach(term.groups) { group in
                    let courses = group.courses.filter(matches)
                    if !courses.isEmpty {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(group.title).font(VAUType.subheadline)
                                Spacer()
                                if !searching && group.credits > 0 {
                                    Text(vi ? "\(group.credits) tín chỉ" : "\(group.credits) credits").font(VAUType.footnote)
                                }
                            }
                            .foregroundStyle(palette.secondaryInk)
                            ObsidianCard(padding: 0) {
                                VStack(spacing: 0) {
                                    ForEach(courses) { course in
                                        if course.id != courses.first?.id { ObsidianDivider(inset: VAUSpacing.md) }
                                        row(course, key: term.id + group.id + course.id)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .foregroundStyle(palette.primaryInk)
        .animation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion), value: semester)
        .animation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion), value: filter)
        .vauSensoryFeedback(trigger: semester, style: .selection)
    }

    private var progress: some View {
        let total = program.totalCredits
        let earned = program.earnedCredits
        return ObsidianCard {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(alignment: .firstTextBaseline) {
                    Text(vi ? "Chương trình khung" : "Curriculum").font(VAUType.headline)
                    Spacer()
                    Text("\(earned) / \(total) \(vi ? "TC" : "cr")").font(VAUType.metric).foregroundStyle(palette.success)
                        .accessibilityLabel(vi ? "Đã tích lũy \(earned) trên \(total) tín chỉ" : "\(earned) of \(total) credits earned")
                }
                RunwayProgress(CGFloat(earned) / CGFloat(max(total, 1)), tint: palette.success)
                Text(vi ? "Cần \(program.totalRequiredCredits) tín chỉ bắt buộc và \(program.totalElectiveCredits) tín chỉ tự chọn"
                        : "\(program.totalRequiredCredits) required and \(program.totalElectiveCredits) elective credits")
                    .font(VAUType.footnote).foregroundStyle(palette.secondaryInk)
            }
        }
    }

    private func semesterHeader(_ term: SVFrameworkSemester, searching: Bool) -> some View {
        let enrolled = term.courses.filter { summary?.enrollment(for: $0.code) != nil }.count
        let title = vi ? term.title : "Semester \(term.number)"
        return HStack {
            VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                if searching {
                    Text(title).font(VAUType.title)
                } else {
                    Menu {
                        ForEach(program.semesters) { option in
                            Button(vi ? option.title : "Semester \(option.number)") { semester = option.number }
                        }
                    } label: {
                        HStack(spacing: VAUSpacing.xs) {
                            Text(title).font(VAUType.title)
                            Image(systemName: "chevron.down").font(VAUType.footnoteMedium)
                        }
                    }
                    .buttonStyle(.plain)
                }
                if !searching {
                    let passed = vi ? "Đã đạt \(term.passedCredits)/\(term.credits) TC" : "\(term.passedCredits)/\(term.credits) cr passed"
                    let booked = vi ? "\(enrolled) môn đã đăng ký" : "\(enrolled) enrolled"
                    Text(enrolled > 0 ? "\(booked) · \(passed)" : passed)
                        .font(VAUType.footnote).foregroundStyle(palette.secondaryInk)
                }
            }
            Spacer(minLength: 0)
            if !searching, let index = program.semesters.firstIndex(where: { $0.id == term.id }) {
                HStack(spacing: 0) {
                    ForEach([-1, 1], id: \.self) { step in
                        let target = index + step
                        Button {
                            semester = program.semesters[target].number
                        } label: {
                            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                                .font(VAUType.headline).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel(step < 0 ? (vi ? "Học kỳ trước" : "Previous semester") : (vi ? "Học kỳ sau" : "Next semester"))
                        .disabled(!program.semesters.indices.contains(target))
                    }
                }
            }
        }
    }

    private func status(_ course: SVFrameworkCourse, enrolled: Bool) -> (String, String, Color) {
        switch course.result {
        case .passed: return (vi ? "Đã đạt" : "Passed", "checkmark.circle.fill", palette.success)
        case .studying: return (vi ? "Đang học" : "Studying", "book.fill", palette.accentCopper)
        case .failed where !enrolled: return (vi ? "Chưa đạt" : "Failed", "exclamationmark.circle", palette.danger)
        default:
            if enrolled { return (vi ? "Đã đăng ký" : "Enrolled", "calendar.badge.checkmark", palette.accentBlue) }
            return (vi ? "Chưa có kết quả" : "No result yet", "circle.dashed", palette.secondaryInk)
        }
    }

    private func row(_ course: SVFrameworkCourse, key: String) -> some View {
        let enrolled = summary?.enrollment(for: course.code)
        let (label, symbol, color) = status(course, enrolled: enrolled != nil)
        let open = expanded == key
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                    expanded = open ? nil : key
                }
            } label: {
                HStack(spacing: VAUSpacing.sm) {
                    Image(systemName: symbol).font(VAUType.headline).foregroundStyle(color)
                        .frame(width: VAUSpacing.xl).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                        Text(course.name).font(VAUType.bodyMedium).fixedSize(horizontal: false, vertical: true)
                        Text(label).font(VAUType.footnoteMedium).foregroundStyle(color)
                        if !course.countsForGPA {
                            Text(vi ? "Không tính CPA" : "Excluded from GPA").font(VAUType.footnote).foregroundStyle(palette.secondaryInk)
                        }
                    }
                    Spacer(minLength: 0)
                    Text("\(course.credits) \(vi ? "TC" : "cr")").font(VAUType.metricCompact).foregroundStyle(palette.secondaryInk)
                    Image(systemName: "chevron.down").font(VAUType.footnoteMedium)
                        .foregroundStyle(palette.tertiaryInk).rotationEffect(.degrees(open ? 180 : 0))
                }
                .multilineTextAlignment(.leading)
                .padding(VAUSpacing.md)
                .contentShape(Rectangle())
            }
            .buttonStyle(.obsidianPressable)
            .accessibilityValue(open ? (vi ? "Đã mở" : "Expanded") : (vi ? "Thu gọn" : "Collapsed"))
            if open {
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    Text((vi ? "Mã học phần  " : "Course code  ") + course.code).font(VAUType.code)
                    if course.theoryHours + course.practiceHours > 0 {
                        Text(vi ? "\(course.theoryHours) tiết lý thuyết · \(course.practiceHours) tiết thực hành"
                                : "\(course.theoryHours) lecture · \(course.practiceHours) lab periods")
                    }
                    if let prerequisite = course.prerequisiteText {
                        Text((vi ? "Điều kiện  " : "Requirements  ") + prerequisite
                            .replacingOccurrences(of: "(a)", with: vi ? "(học trước)" : "(prior)")
                            .replacingOccurrences(of: "(b)", with: vi ? "(tiên quyết)" : "(required)")
                            .replacingOccurrences(of: "(c)", with: vi ? "(song hành)" : "(concurrent)"))
                    }
                    if let enrolled {
                        Button { showSchedule(enrolled) } label: {
                            Label(vi ? "Lịch lớp \(enrolled.classCode)" : "Schedule \(enrolled.classCode)", systemImage: "calendar")
                        }
                    } else if course.result == .pending || course.result == .failed {
                        Button { findCourse(course) } label: {
                            Label(vi ? "Tìm lớp đang mở" : "Find open classes", systemImage: "magnifyingglass")
                        }
                    }
                }
                .font(VAUType.footnote).foregroundStyle(palette.secondaryInk)
                .buttonStyle(RegistrationLinkStyle())
                .padding(.horizontal, VAUSpacing.md).padding(.bottom, VAUSpacing.sm)
                .transition(.opacity)
            }
        }
        .background(open ? palette.elevatedSurface : palette.surface)
    }
}

struct RegistrationLinkStyle: ButtonStyle {
    @Environment(\.vauPalette) private var palette
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(VAUType.subheadline).foregroundStyle(palette.accentBlue)
            .frame(minHeight: 44).opacity(configuration.isPressed ? 0.65 : 1)
    }
}

struct RegistrationSearch: View {
    @Binding var text: String
    let prompt: String
    @Environment(\.vauPalette) private var palette

    var body: some View {
        HStack(spacing: VAUSpacing.xs) {
            Image(systemName: "magnifyingglass").foregroundStyle(palette.secondaryInk)
            TextField(prompt, text: $text).font(VAUType.subheadline)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Clear"))
            }
        }
        .padding(.horizontal, VAUSpacing.sm).frame(minHeight: 44)
        .background(palette.surface, in: .rect(cornerRadius: VAURadius.control))
    }
}
