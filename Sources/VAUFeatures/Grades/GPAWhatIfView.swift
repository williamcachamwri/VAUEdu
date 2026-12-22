import SwiftUI
import VAUCore
import VAUDesignSystem

public struct GPAWhatIfView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: GradesStore
    private let language: AppLanguage

    @State private var selectionPulse = 0
    @State private var actionPulse = 0

    public init(store: GradesStore, language: AppLanguage = .vi) {
        self._store = State(initialValue: store)
        self.language = language
    }

    public init(repository: any StudentDataRepository, language: AppLanguage = .vi) {
        self._store = State(initialValue: GradesStore(repository: repository))
        self.language = language
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                if let overview = store.transcript?.overview, let projected = store.projectedGPA {
                    projectedHeroCard(overview: overview, projected: projected)
                    actionBar
                    coursesSection
                } else if case .loading = store.loadState {
                    loadingSkeleton
                } else if case let .failed(message) = store.loadState {
                    VAUErrorRetryView(
                        title: L10n.string("common.error", language: language),
                        message: message,
                        retryTitle: L10n.string("common.retry", language: language)
                    ) {
                        Task { await store.load(forceRefresh: true) }
                    }
                } else {
                    VAUEmptyStateView(
                        systemImage: "function",
                        title: L10n.string("common.no_data", language: language)
                    )
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L10n.string("grade.what_if_title", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button(L10n.string("grade.what_if_reset", language: language)) {
                    let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
                    withAnimation(animation) {
                        store.resetWhatIfCourses()
                    }
                    actionPulse += 1
                }
                .disabled(!store.hasWhatIfChanges)
            }
        }
        .vauSensoryFeedback(trigger: selectionPulse, style: .selection)
        .vauSensoryFeedback(trigger: actionPulse, style: .lightImpact)
        .task {
            await store.load()
        }
    }

    private func projectedHeroCard(
        overview: AcademicOverview,
        projected: ProjectedGPA
    ) -> some View {
        let gpaAnimation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
        let delta4Tone = deltaTone(projected.deltaGPA4)
        let delta10Tone = deltaTone(projected.deltaGPA10)

        let shape = RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous)
        return VStack(alignment: .leading, spacing: VAUSpacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.xs) {
                Text(L10n.string("grade.what_if_projected", language: language).uppercased())
                    .font(VAUType.code)
                    .tracking(0.8)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)

                Spacer(minLength: VAUSpacing.xs)

                StatusPill(projected.projectedRank, tone: .copper, compact: true)
            }

            HStack(alignment: .lastTextBaseline, spacing: VAUSpacing.md) {
                VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                    Text(String(format: "%.2f", projected.projectedGPA4))
                        .font(.system(size: 40, weight: .bold, design: .default).monospacedDigit())
                        .tracking(-0.8)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText(value: projected.projectedGPA4))
                        .animation(gpaAnimation, value: projected.projectedGPA4)

                    HStack(spacing: VAUSpacing.xs) {
                        Text(String(format: "%.2f", overview.cumulativeGPA4))
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.tertiaryInk)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        StatusPill(
                            formatDelta(projected.deltaGPA4),
                            tone: delta4Tone,
                            compact: true
                        )
                    }
                }

                ObsidianDivider(axis: .vertical)
                    .frame(height: 50)

                VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                    Text(L10n.string("grade.cumulative_gpa_10", language: language))
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .allowsTightening(true)

                    HStack(spacing: VAUSpacing.xs) {
                        Text(String(format: "%.2f", projected.projectedGPA10))
                            .vauTextStyle(.metricLarge)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .contentTransition(.numericText(value: projected.projectedGPA10))
                            .animation(gpaAnimation, value: projected.projectedGPA10)

                        StatusPill(
                            formatDelta(projected.deltaGPA10),
                            tone: delta10Tone,
                            compact: true
                        )
                    }
                }

                Spacer(minLength: 0)
            }

            ObsidianDivider()

            HStack(spacing: VAUSpacing.xs) {
                Text(L10n.string("grade.cumulative_credits", language: language))
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)

                Spacer(minLength: VAUSpacing.xs)

                Text("\(overview.cumulativeCredits) -> \(projected.projectedCredits)")
                    .vauTextStyle(.metricCompact)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .contentTransition(.numericText(value: Double(projected.projectedCredits)))
                    .animation(gpaAnimation, value: projected.projectedCredits)

                if projected.addedCredits > 0 {
                    StatusPill("+\(projected.addedCredits)", tone: .blue, compact: true)
                }
            }
        }
        .padding(VAUSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.elevatedSurface, in: shape)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(palette.accentCopper.opacity(palette.isDark ? 0.85 : 0.72))
                .frame(height: 1.5)
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
        }
    }

    private var actionBar: some View {
        HStack(spacing: VAUSpacing.xs) {
            Button {
                let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
                withAnimation(animation) {
                    _ = store.addWhatIfCourse()
                }
                actionPulse += 1
            } label: {
                HStack(spacing: VAUSpacing.xs) {
                    Image(systemName: "plus.circle.fill")
                        .font(VAUType.subheadline)
                    Text(L10n.string("grade.what_if_add_course", language: language))
                        .vauTextStyle(.footnoteMedium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .allowsTightening(true)
                }
                .foregroundStyle(palette.accentBlue)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, VAUSpacing.xs)
                .padding(.vertical, VAUSpacing.sm)
                .background(
                    palette.subtleBlueFill,
                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        .strokeBorder(
                            palette.accentBlue.opacity(palette.isDark ? 0.28 : 0.22),
                            lineWidth: VAURadius.hairline
                        )
                }
            }
            .buttonStyle(.obsidianPressable)

            if !store.retakeCandidateCourses.isEmpty {
                Menu {
                    ForEach(store.retakeCandidateCourses.prefix(10)) { candidate in
                        Button {
                            let animation = VAUAnimation.reduced(
                                VAUAnimation.snappy,
                                reduceMotion: reduceMotion
                            )
                            withAnimation(animation) {
                                _ = store.addRetakeSimulation(for: candidate)
                            }
                            actionPulse += 1
                        } label: {
                            let prev = candidate.parsedLetterGrade?.rawValue ?? "--"
                            Text("\(candidate.subjectName) (\(prev) · \(candidate.credits) TC)")
                        }
                    }
                } label: {
                    HStack(spacing: VAUSpacing.xxs) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(VAUType.footnoteMedium)
                        Text(L10n.string("grade.what_if_retake", language: language))
                            .vauTextStyle(.footnoteMedium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                            .allowsTightening(true)
                    }
                    .foregroundStyle(palette.accentCopper)
                    .padding(.horizontal, VAUSpacing.sm)
                    .padding(.vertical, VAUSpacing.sm)
                    .background(
                        palette.subtleCopperFill,
                        in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                            .strokeBorder(
                                palette.accentCopper.opacity(palette.isDark ? 0.28 : 0.22),
                                lineWidth: VAURadius.hairline
                            )
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.obsidianPressable)
            }
        }
    }

    @ViewBuilder
    private var coursesSection: some View {
        if store.whatIfCourses.isEmpty {
            VAUEmptyStateView(
                systemImage: "slider.horizontal.3",
                title: L10n.string("grade.what_if_title", language: language),
                message: L10n.string("grade.what_if_subtitle", language: language),
                actionTitle: L10n.string("grade.what_if_add_course", language: language)
            ) {
                let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
                withAnimation(animation) {
                    _ = store.addWhatIfCourse()
                }
                actionPulse += 1
            }
        } else {
            ForEach(Array(store.whatIfCourses.enumerated()), id: \.element.id) { index, course in
                WhatIfCourseEditorCard(
                    index: index + 1,
                    course: course,
                    language: language,
                    onUpdateTitle: { title in
                        store.updateWhatIfCourse(id: course.id, title: title)
                    },
                    onSelectGrade: { grade in
                        let animation = VAUAnimation.reduced(
                            VAUAnimation.snappy,
                            reduceMotion: reduceMotion
                        )
                        withAnimation(animation) {
                            store.updateWhatIfCourse(id: course.id, expectedGrade: grade)
                        }
                        selectionPulse += 1
                    },
                    onUpdateCredits: { credits in
                        let animation = VAUAnimation.reduced(
                            VAUAnimation.snappy,
                            reduceMotion: reduceMotion
                        )
                        withAnimation(animation) {
                            store.updateWhatIfCourse(id: course.id, credits: credits)
                        }
                        selectionPulse += 1
                    },
                    onToggleRetake: { isRetake in
                        let animation = VAUAnimation.reduced(
                            VAUAnimation.snappy,
                            reduceMotion: reduceMotion
                        )
                        withAnimation(animation) {
                            store.updateWhatIfCourse(id: course.id, isRetake: isRetake)
                        }
                        selectionPulse += 1
                    },
                    onSelectPreviousGrade: { previous in
                        let animation = VAUAnimation.reduced(
                            VAUAnimation.snappy,
                            reduceMotion: reduceMotion
                        )
                        withAnimation(animation) {
                            store.updateWhatIfCourse(id: course.id, previousGrade: .some(previous))
                        }
                        selectionPulse += 1
                    },
                    onDelete: {
                        let animation = VAUAnimation.reduced(
                            VAUAnimation.snappy,
                            reduceMotion: reduceMotion
                        )
                        withAnimation(animation) {
                            store.removeWhatIfCourse(id: course.id)
                        }
                        actionPulse += 1
                    }
                )
            }
        }
    }

    private var loadingSkeleton: some View {
        VStack(spacing: VAUSpacing.md) {
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    VAUSkeletonBlock(width: 120, height: 14)
                    VAUSkeletonBlock(width: 180, height: 34)
                    VAUSkeletonBlock(height: 16)
                }
            }
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    VAUSkeletonBlock(width: 160, height: 18)
                    VAUSkeletonBlock(height: 36)
                }
            }
        }
    }

    private func deltaTone(_ delta: Double) -> StatusPillTone {
        if delta > 0.004 { return .success }
        if delta < -0.004 { return .danger }
        return .neutral
    }

    private func formatDelta(_ delta: Double) -> String {
        if abs(delta) < 0.005 {
            return "0.00"
        }
        return String(format: "%+.2f", delta)
    }
}

private struct WhatIfCourseEditorCard: View {
    @Environment(\.vauPalette) private var palette

    let index: Int
    let course: WhatIfCourse
    let language: AppLanguage
    let onUpdateTitle: (String) -> Void
    let onSelectGrade: (VietnameseLetterGrade) -> Void
    let onUpdateCredits: (Int) -> Void
    let onToggleRetake: (Bool) -> Void
    let onSelectPreviousGrade: (VietnameseLetterGrade) -> Void
    let onDelete: () -> Void

    var body: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                titleHeader
                letterGradeSelector
                ObsidianDivider()
                creditsRow
                retakeControls
            }
        }
    }

    private var titleHeader: some View {
        let titleBinding = Binding<String>(
            get: { course.title },
            set: { onUpdateTitle($0) }
        )
        let placeholder = language == .en ? "Course #\(index)" : "Học phần #\(index)"

        return HStack(spacing: VAUSpacing.xs) {
            TextField(placeholder, text: titleBinding)
                .vauTextStyle(.bodyMedium)
                .foregroundStyle(palette.primaryInk)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .font(VAUType.footnoteMedium)
                    .foregroundStyle(palette.danger)
                    .frame(width: 30, height: 30)
                    .background(palette.subtleDangerFill, in: Circle())
            }
            .buttonStyle(.obsidianPressable)
            .accessibilityLabel(language == .en ? "Remove course" : "Xóa học phần")
        }
    }

    private var letterGradeSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: VAUSpacing.xs) {
                ForEach(VietnameseLetterGrade.allCases, id: \.self) { grade in
                    let isSelected = course.expectedGrade == grade
                    Button {
                        onSelectGrade(grade)
                    } label: {
                        VStack(spacing: 2) {
                            Text(grade.rawValue)
                                .vauTextStyle(.metricCompact)
                            Text(String(format: "%.1f", grade.gradePoint4))
                                .vauTextStyle(.timestamp)
                        }
                        .foregroundStyle(
                            isSelected ? palette.accentBlue : palette.secondaryInk
                        )
                        .frame(minWidth: 42)
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? palette.subtleBlueFill : palette.elevatedSurface,
                            in: RoundedRectangle(cornerRadius: VAURadius.compact, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: VAURadius.compact, style: .continuous)
                                .strokeBorder(
                                    isSelected
                                        ? palette.accentBlue.opacity(palette.isDark ? 0.45 : 0.35)
                                        : palette.hairline,
                                    lineWidth: VAURadius.hairline
                                )
                        }
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }
    }

    private var creditsRow: some View {
        let creditBinding = Binding<Int>(
            get: { course.credits },
            set: { onUpdateCredits($0) }
        )

        return Stepper(
            value: creditBinding,
            in: GradesStore.validCreditRange
        ) {
            HStack(spacing: VAUSpacing.xs) {
                Text(L10n.string("grade.col_credits", language: language))
                    .vauTextStyle(.subheadline)
                    .foregroundStyle(palette.secondaryInk)

                Text("\(course.credits)")
                    .vauTextStyle(.metric)
                    .foregroundStyle(palette.primaryInk)
            }
        }
    }

    private var retakeControls: some View {
        let retakeBinding = Binding<Bool>(
            get: { course.isRetake },
            set: { onToggleRetake($0) }
        )

        return VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            Toggle(isOn: retakeBinding) {
                Text(L10n.string("grade.what_if_retake", language: language))
                    .vauTextStyle(.subheadline)
                    .foregroundStyle(palette.primaryInk)
            }
            .tint(palette.accentCopper)

            if course.isRetake {
                HStack(spacing: VAUSpacing.xs) {
                    Text(language == .en ? "Previous grade" : "Điểm chữ trước đó")
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Spacer(minLength: VAUSpacing.xs)

                    Menu {
                        ForEach(VietnameseLetterGrade.allCases.filter { $0 != .a }, id: \.self) { prev in
                            Button {
                                onSelectPreviousGrade(prev)
                            } label: {
                                Text("\(prev.rawValue) (\(String(format: "%.1f", prev.gradePoint4)))")
                            }
                        }
                    } label: {
                        HStack(spacing: VAUSpacing.xxs) {
                            Text(course.previousGrade?.rawValue ?? VietnameseLetterGrade.c.rawValue)
                                .vauTextStyle(.metricCompact)
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(VAUType.footnote)
                        }
                        .foregroundStyle(palette.accentCopper)
                        .padding(.horizontal, VAUSpacing.sm)
                        .padding(.vertical, 6)
                        .background(palette.subtleCopperFill, in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }
    }
}
