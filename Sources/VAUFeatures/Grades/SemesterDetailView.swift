import SwiftUI
import VAUCore
import VAUDesignSystem

public struct SemesterDetailView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let semester: SemesterTranscript
    private let language: AppLanguage

    @State private var expandedCourseIDs: Set<String> = []
    @State private var hasAppeared = false
    @State private var selectionPulse = 0

    public init(semester: SemesterTranscript, language: AppLanguage = .vi) {
        self.semester = semester
        self.language = language
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                summarySection
                    .vauEntrance(visible: hasAppeared, index: 0)

                if semester.conductScore != nil || semester.semesterRank != nil {
                    conductAndRankStrip
                        .vauEntrance(visible: hasAppeared, index: 1)
                }

                SectionHeader(
                    semester.semesterName,
                    subtitle: L10n.string(
                        "grade.semester_items",
                        language: language,
                        arguments: [
                            "count": "\(semester.courses.count)",
                            "credits": "\(semester.registeredCredits)",
                        ]
                    )
                )
                .padding(.top, VAUSpacing.xs)

                if semester.courses.isEmpty {
                    VAUEmptyStateView(
                        systemImage: "doc.text",
                        title: L10n.string("common.no_data", language: language)
                    )
                } else {
                    ForEach(Array(semester.courses.enumerated()), id: \.element.id) { index, course in
                        CourseScoreCard(
                            course: course,
                            language: language,
                            isExpanded: expandedCourseIDs.contains(course.id)
                        ) {
                            toggleCourse(course.id)
                        }
                        .vauEntrance(visible: hasAppeared, index: min(index + 2, 6))
                    }
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(semester.semesterName)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .vauSensoryFeedback(trigger: selectionPulse, style: .selection)
        .onAppear {
            if expandedCourseIDs.isEmpty, let first = semester.courses.first {
                expandedCourseIDs.insert(first.id)
            }
            hasAppeared = true
        }
    }

    private var resolvedSummary: (gpa4: Double, gpa10: Double, passedCredits: Int) {
        let computed = GPACalculator.semesterSummary(for: semester.courses)
        return (
            gpa4: semester.semesterGPA4 ?? computed.gpa4,
            gpa10: semester.semesterGPA10 ?? computed.gpa10,
            passedCredits: semester.passedCredits > 0 ? semester.passedCredits : computed.passedCredits
        )
    }

    private var summarySection: some View {
        let summary = resolvedSummary
        let gpaTone: StatusPillTone = summary.gpa4 >= 3.2 ? .success : .blue
        return MetricStrip(
            items: [
                MetricTileItem(
                    id: "sem-gpa4",
                    label: L10n.string("grade.col_4scale", language: language),
                    value: String(format: "%.2f", summary.gpa4),
                    detail: semester.academicYear,
                    tone: gpaTone
                ),
                MetricTileItem(
                    id: "sem-gpa10",
                    label: L10n.string("grade.col_total", language: language),
                    value: String(format: "%.2f", summary.gpa10),
                    detail: semester.semesterRank,
                    tone: .copper
                ),
                MetricTileItem(
                    id: "sem-credits",
                    label: L10n.string("grade.col_credits", language: language),
                    value: "\(summary.passedCredits)/\(semester.registeredCredits)",
                    detail: L10n.string("grade.passed", language: language),
                    tone: .neutral
                ),
            ],
            style: .dividedCard,
            compact: true
        )
    }

    private var conductAndRankStrip: some View {
        ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control, elevated: true) {
            HStack(spacing: VAUSpacing.xs) {
                if let conductScore = semester.conductScore {
                    HStack(spacing: VAUSpacing.xxs) {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(VAUType.footnoteMedium)
                            .foregroundStyle(palette.accentCopper)
                            .accessibilityHidden(true)

                        Text(L10n.string("grade.conduct_score", language: language))
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                            .allowsTightening(true)

                        Text("\(conductScore)")
                            .vauTextStyle(.metricCompact)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    if let conductRank = semester.conductRank, !conductRank.isEmpty {
                        StatusPill(conductRank, tone: conductScore >= 80 ? .copper : .neutral, compact: true)
                    }
                }

                Spacer(minLength: VAUSpacing.xs)

                if let rank = semester.semesterRank, !rank.isEmpty {
                    StatusPill(rank, tone: .blue, compact: true)
                }
            }
        }
    }

    private func toggleCourse(_ id: String) {
        let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
        withAnimation(animation) {
            if expandedCourseIDs.contains(id) {
                expandedCourseIDs.remove(id)
            } else {
                expandedCourseIDs.insert(id)
            }
        }
        selectionPulse += 1
    }
}

private struct CourseScoreCard: View {
    @Environment(\.vauPalette) private var palette

    let course: CourseGrade
    let language: AppLanguage
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                Button(action: onToggle) {
                    headerContent
                }
                .buttonStyle(.obsidianPressable(scale: 0.99))

                if isExpanded {
                    ObsidianDivider()
                    scoreGrid
                    footerMetadata
                }
            }
        }
    }

    private var headerContent: some View {
        HStack(alignment: .top, spacing: VAUSpacing.sm) {
            VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                Text(course.subjectName)
                    .vauTextStyle(.bodyMedium)
                    .foregroundStyle(palette.primaryInk)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: VAUSpacing.xs) {
                    Text(course.courseSectionCode)
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Text("·")
                        .foregroundStyle(palette.tertiaryInk)

                    Text("\(course.credits) \(L10n.string("grade.col_credits", language: language))")
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: VAUSpacing.xxs) {
                HStack(spacing: VAUSpacing.xs) {
                    if let total10 = course.totalScore10 {
                        Text(String(format: "%.1f", total10))
                            .vauTextStyle(.metric)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(1)
                    }
                    StatusPill(
                        displayedLetter,
                        tone: gradeTone,
                        compact: true
                    )
                }

                HStack(spacing: VAUSpacing.xxs) {
                    passStatusPill
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(VAUType.footnoteMedium)
                        .foregroundStyle(palette.tertiaryInk)
                        .accessibilityHidden(true)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .contentShape(Rectangle())
    }

    private var scoreGrid: some View {
        let rows: [(label: String, value: String)] = [
            (L10n.string("grade.col_self_study", language: language), formatScore(course.selfStudyScore)),
            (L10n.string("grade.col_midterm_1", language: language), formatScore(course.midterm1Score)),
            (L10n.string("grade.col_midterm_2", language: language), formatScore(course.midterm2Score)),
            (L10n.string("grade.col_process", language: language), formatScore(course.processScore)),
            (L10n.string("grade.col_final", language: language), formatScore(course.finalExamScore)),
            (L10n.string("grade.col_total", language: language), formatScore(course.totalScore10)),
            (L10n.string("grade.col_4scale", language: language), formatScore(course.score4, decimals: 2)),
            (L10n.string("grade.col_letter", language: language), displayedLetter),
        ]

        let columns = [
            GridItem(.flexible(), spacing: VAUSpacing.xs),
            GridItem(.flexible(), spacing: VAUSpacing.xs),
        ]

        return LazyVGrid(columns: columns, spacing: VAUSpacing.xs) {
            ForEach(rows, id: \.label) { row in
                HStack(spacing: VAUSpacing.xs) {
                    Text(row.label)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .allowsTightening(true)

                    Spacer(minLength: VAUSpacing.xxs)

                    Text(row.value)
                        .vauTextStyle(.metricCompact)
                        .foregroundStyle(row.value == "--" ? palette.tertiaryInk : palette.primaryInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, VAUSpacing.xs)
                .padding(.vertical, 6)
                .background(
                    palette.elevatedSurface,
                    in: RoundedRectangle(cornerRadius: VAURadius.compact, style: .continuous)
                )
            }
        }
    }

    @ViewBuilder
    private var footerMetadata: some View {
        let hasFaculty = !(course.facultyName ?? "").isEmpty
        let hasNote = !(course.note ?? "").isEmpty
        let hasRank = !(course.rank ?? "").isEmpty

        if hasFaculty || hasNote || hasRank {
            VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                if let faculty = course.facultyName, !faculty.isEmpty {
                    HStack(spacing: VAUSpacing.xs) {
                        Image(systemName: "building.2")
                            .font(VAUType.footnote)
                            .foregroundStyle(palette.tertiaryInk)
                            .accessibilityHidden(true)
                        Text(faculty)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                    }
                }

                if let note = course.note, !note.isEmpty {
                    HStack(alignment: .top, spacing: VAUSpacing.xs) {
                        Text("\(L10n.string("grade.col_note", language: language)):")
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.secondaryInk)
                        Text(note)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.primaryInk)
                    }
                }
            }
            .padding(.top, VAUSpacing.xxs)
        }
    }

    private var displayedLetter: String {
        if let letter = course.letterGrade?.trimmingCharacters(in: .whitespacesAndNewlines), !letter.isEmpty {
            return letter
        }
        return course.parsedLetterGrade?.rawValue ?? "--"
    }

    private var gradeTone: StatusPillTone {
        guard let parsed = course.parsedLetterGrade else { return .neutral }
        switch parsed {
        case .a: return .success
        case .bPlus, .b: return .blue
        case .cPlus, .c: return .copper
        case .dPlus, .d: return .warning
        case .f: return .danger
        }
    }

    private var passStatusPill: some View {
        let passed = course.isPassed ?? course.parsedLetterGrade?.isPassing ?? true
        return StatusPill(
            L10n.string(passed ? "grade.passed" : "grade.failed", language: language),
            tone: passed ? .success : .danger,
            compact: true
        )
    }

    private func formatScore(_ value: Double?, decimals: Int = 1) -> String {
        guard let value else { return "--" }
        return String(format: "%.\(decimals)f", value)
    }
}
