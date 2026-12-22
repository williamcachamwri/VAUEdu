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

    private var resolvedSummary: (gpa4: Double?, gpa10: Double?, passedCredits: Int) {
        let computed = GPACalculator.semesterSummary(for: semester.courses)
        return (
            gpa4: semester.displayedGPA.four,
            gpa10: semester.displayedGPA.ten,
            passedCredits: semester.passedCredits > 0 ? semester.passedCredits : computed.passedCredits
        )
    }

    private var summarySection: some View {
        let summary = resolvedSummary
        let gpaTone: StatusPillTone = (summary.gpa4 ?? 0) >= 3.2 ? .success : .blue
        return MetricStrip(
            items: [
                MetricTileItem(
                    id: "sem-gpa4",
                    label: L10n.string("grade.col_4scale", language: language),
                    value: summary.gpa4.map { String(format: "%.2f", $0) } ?? "—",
                    detail: semester.academicYear,
                    tone: gpaTone
                ),
                MetricTileItem(
                    id: "sem-gpa10",
                    label: L10n.string("grade.col_total", language: language),
                    value: summary.gpa10.map { String(format: "%.2f", $0) } ?? "—",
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
            HStack(spacing: VAUSpacing.sm) {
                if let conductScore = semester.conductScore {
                    HStack(spacing: VAUSpacing.xs) {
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

                        if let conductRank = semester.conductRank, !conductRank.isEmpty {
                            Text("· \(conductRank)")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(conductScore >= 80 ? palette.accentCopper : palette.secondaryInk)
                                .lineLimit(1)
                        }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                    scoreLedger
                    footerMetadata
                }
            }
        }
    }

    private var headerContent: some View {
        HStack(alignment: .center, spacing: VAUSpacing.sm) {
            VStack(alignment: .leading, spacing: 4) {
                Text(course.subjectName)
                    .vauTextStyle(.bodyMedium)
                    .foregroundStyle(palette.primaryInk)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 5) {
                    if !course.courseSectionCode.isEmpty {
                        Text(course.courseSectionCode)
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.tertiaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)

                        Text("·")
                            .foregroundStyle(palette.tertiaryInk)
                    }

                    Text("\(course.credits) \(language == .en ? "cr" : "TC")")
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    if let status = resolvedPassStatus {
                        Text("·")
                            .foregroundStyle(palette.tertiaryInk)

                        HStack(spacing: 4) {
                            Circle()
                                .fill(status.passed ? palette.success : palette.danger)
                                .frame(width: 5, height: 5)
                            Text(status.label)
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(status.passed ? palette.success : palette.danger)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(alignment: .center, spacing: VAUSpacing.xs) {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(formatScore(course.totalScore10))
                        .vauTextStyle(.metric)
                        .foregroundStyle(course.totalScore10 == nil ? palette.tertiaryInk : palette.primaryInk)
                        .lineLimit(1)

                    if let score4 = course.score4 {
                        Text(String(format: "%.2f", score4))
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.tertiaryInk)
                            .lineLimit(1)
                    }
                }
                .frame(minWidth: 34, alignment: .trailing)

                letterGradeMonogram

                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.tertiaryInk)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    .animation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion), value: isExpanded)
                    .frame(width: 14)
                    .accessibilityHidden(true)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .contentShape(Rectangle())
    }

    private var letterGradeMonogram: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.compact, style: .continuous)
        return Text(displayedLetter)
            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(gradeTone.foreground(in: palette))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: 34, height: 32)
            .background(gradeTone.background(in: palette), in: shape)
            .overlay {
                shape.strokeBorder(gradeTone.border(in: palette), lineWidth: VAURadius.hairline)
            }
    }

    private var scoreLedger: some View {
        let pairs: [((String, String), (String, String))] = [
            (
                (L10n.string("grade.col_self_study", language: language), formatScore(course.selfStudyScore)),
                (L10n.string("grade.col_midterm_1", language: language), formatScore(course.midterm1Score))
            ),
            (
                (L10n.string("grade.col_midterm_2", language: language), formatScore(course.midterm2Score)),
                (L10n.string("grade.col_process", language: language), formatScore(course.processScore))
            ),
            (
                (L10n.string("grade.col_final", language: language), formatScore(course.finalExamScore)),
                (L10n.string("grade.col_total", language: language), formatScore(course.totalScore10))
            ),
            (
                (L10n.string("grade.col_4scale", language: language), formatScore(course.score4, decimals: 2)),
                (L10n.string("grade.col_letter", language: language), displayedLetter)
            ),
        ]

        let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)

        return VStack(spacing: 0) {
            ForEach(Array(pairs.enumerated()), id: \.offset) { rowIndex, pair in
                if rowIndex > 0 {
                    ObsidianDivider()
                }
                HStack(spacing: 0) {
                    ledgerCell(label: pair.0.0, value: pair.0.1)
                    ObsidianDivider(axis: .vertical)
                        .frame(height: 18)
                    ledgerCell(label: pair.1.0, value: pair.1.1)
                }
            }
        }
        .background(palette.elevatedSurface.opacity(palette.isDark ? 0.65 : 0.9), in: shape)
        .overlay {
            shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
        }
    }

    private func ledgerCell(label: String, value: String) -> some View {
        HStack(spacing: VAUSpacing.xxs) {
            Text(label)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.76)
                .allowsTightening(true)

            Spacer(minLength: 4)

            Text(value)
                .vauTextStyle(.metricCompact)
                .foregroundStyle(value == "--" ? palette.tertiaryInk : palette.primaryInk)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, VAUSpacing.sm)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var footerMetadata: some View {
        let hasFaculty = !(course.facultyName ?? "").isEmpty
        let hasNote = !(course.note ?? "").isEmpty

        if hasFaculty || hasNote {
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
            .padding(.top, 2)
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

    private var resolvedPassStatus: (passed: Bool, label: String)? {
        if let isPassed = course.isPassed {
            return (isPassed, L10n.string(isPassed ? "grade.passed" : "grade.failed", language: language))
        }
        if let parsed = course.parsedLetterGrade {
            return (parsed.isPassing, L10n.string(parsed.isPassing ? "grade.passed" : "grade.failed", language: language))
        }
        return nil
    }

    private func formatScore(_ value: Double?, decimals: Int = 1) -> String {
        guard let value else { return "--" }
        return String(format: "%.\(decimals)f", value)
    }
}
