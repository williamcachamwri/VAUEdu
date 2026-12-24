import SwiftUI
import VAUCore
import VAUDesignSystem

public struct GPAWhatIfView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: GradesStore
    private let language: AppLanguage

    @State private var hasAppeared = false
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

    private var isVI: Bool { language == .vi }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                FlightHeading(
                    L10n.string("grade.what_if_title", language: language),
                    route: .gpaWhatIf
                )

                if let overview = store.transcript?.overview, let projected = store.projectedGPA {
                    projectedHeroCard(overview: overview, projected: projected)
                        .vauEntrance(visible: hasAppeared, index: 0)

                    actionStrip
                        .vauEntrance(visible: hasAppeared, index: 1)

                    coursesSection(overview: overview)
                        .vauEntrance(visible: hasAppeared, index: 2)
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
            .padding(.top, VAUSpacing.xs)
            .padding(.bottom, VAUSpacing.xxl)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle("")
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
            hasAppeared = true
        }
    }

    // MARK: - Obsidian Flight Hero Instrument

    private func projectedHeroCard(
        overview: AcademicOverview,
        projected: ProjectedGPA
    ) -> some View {
        let smoothAnim = VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion)
        let delta4Color = deltaColor(projected.deltaGPA4)
        let delta10Color = deltaColor(projected.deltaGPA10)
        let hasDelta4 = abs(projected.deltaGPA4) >= 0.005
        let hasDelta10 = abs(projected.deltaGPA10) >= 0.005
        let required = overview.requiredCredits
        let creditPercent = required > 0
            ? Int((min(1, Double(projected.projectedCredits) / Double(required)) * 100).rounded())
            : nil
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.xs) {
                Text(L10n.string("grade.what_if_projected", language: language))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)

                Spacer(minLength: VAUSpacing.xs)

                Text(projected.projectedRank)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(rankColor(for: projected.projectedGPA4))
                    .contentTransition(reduceMotion ? .opacity : .interpolate)
                    .animation(smoothAnim, value: projected.projectedRank)
            }

            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(String(format: "%.2f", projected.projectedGPA4))
                    .font(.system(size: 52, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .tracking(-1.8)
                    .foregroundStyle(palette.primaryInk)
                    .contentTransition(reduceMotion ? .opacity : .numericText(value: projected.projectedGPA4))
                    .animation(smoothAnim, value: projected.projectedGPA4)

                Text("/ 4")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(palette.secondaryInk)

                if hasDelta4 {
                    Text(formatDelta(projected.deltaGPA4))
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(delta4Color)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(delta4Color.opacity(palette.isDark ? 0.16 : 0.12), in: Capsule())
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                        .contentTransition(reduceMotion ? .opacity : .numericText(value: projected.deltaGPA4))
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(String(format: "%.2f", projected.projectedGPA10))
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(palette.primaryInk)
                            .contentTransition(reduceMotion ? .opacity : .numericText(value: projected.projectedGPA10))
                            .animation(smoothAnim, value: projected.projectedGPA10)
                        Text("/ 10")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.tertiaryInk)
                    }
                    if hasDelta10 {
                        Text(formatDelta(projected.deltaGPA10))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(delta10Color)
                            .contentTransition(reduceMotion ? .opacity : .numericText(value: projected.deltaGPA10))
                            .transition(.opacity)
                    } else {
                        Text(isVI ? "Hệ 10 hiện tại" : "10-point scale")
                            .font(.caption2)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            DualRunwayScale(
                baseline: visibleFraction(overview.cumulativeGPA4 / 4.0),
                projected: visibleFraction(projected.projectedGPA4 / 4.0),
                accent: hasDelta4 ? delta4Color : palette.accentBlue
            )

            ObsidianDivider()

            HStack(spacing: VAUSpacing.xs) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("grade.cumulative_credits", language: language))
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                    if let milestone = nextRankHint(for: projected.projectedGPA4) {
                        Text(milestone)
                            .font(.caption)
                            .foregroundStyle(palette.tertiaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                    }
                }

                Spacer(minLength: VAUSpacing.xs)

                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 5) {
                        if projected.addedCredits > 0 {
                            Text("\(overview.cumulativeCredits)")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(palette.tertiaryInk)
                            Image(systemName: "arrow.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(palette.tertiaryInk)
                        }
                        Text(required > 0 ? "\(projected.projectedCredits)/\(required)" : "\(projected.projectedCredits)")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.primaryInk)
                            .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(projected.projectedCredits)))
                            .animation(smoothAnim, value: projected.projectedCredits)
                    }

                    HStack(spacing: 5) {
                        if projected.addedCredits > 0 {
                            Text("+\(projected.addedCredits) TC")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(palette.accentBlue)
                        }
                        if let creditPercent {
                            Text("\(creditPercent)%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.tertiaryInk)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: shape)
        .overlay {
            shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
        }
    }

    // MARK: - Hairline Action Strip (Matching Obsidian HIG)

    private var actionStrip: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return HStack(spacing: 0) {
            Button {
                addCourse(credits: 3, grade: .a)
            } label: {
                HStack(spacing: 7) {
                    VAUIcon("plus.circle.fill")
                        .font(.body)
                        .foregroundStyle(palette.accentBlue)
                    Text(L10n.string("grade.what_if_add_course", language: language))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.80)
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .padding(.horizontal, VAUSpacing.sm)
                .contentShape(Rectangle())
            }
            .buttonStyle(.obsidianPressable)

            if !store.retakeCandidateCourses.isEmpty {
                ObsidianDivider(axis: .vertical)
                    .frame(height: 26)

                Menu {
                    ForEach(store.retakeCandidateCourses.prefix(12)) { candidate in
                        Button {
                            let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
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
                    HStack(spacing: 6) {
                        VAUIcon("arrow.triangle.2.circlepath")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.accentCopper)
                        Text(L10n.string("grade.what_if_retake", language: language))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .padding(.horizontal, VAUSpacing.md)
                    .frame(minHeight: 50)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.obsidianPressable)
            }
        }
        .background(palette.surface, in: shape)
        .overlay {
            shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
        }
    }

    // MARK: - Courses Section & Quick Scenarios

    @ViewBuilder
    private func coursesSection(overview: AcademicOverview) -> some View {
        if store.whatIfCourses.isEmpty {
            quickStartCard
        } else {
            SectionHeader(
                isVI ? "Kịch bản giả định" : "Simulated Courses",
                subtitle: isVI
                    ? "\(store.whatIfCourses.count) học phần"
                    : "\(store.whatIfCourses.count) courses"
            )

            LazyVStack(spacing: VAUSpacing.sm) {
                ForEach(Array(store.whatIfCourses.enumerated()), id: \.element.id) { index, course in
                    WhatIfCourseEditorCard(
                        index: index + 1,
                        course: course,
                        language: language,
                        onUpdateTitle: { title in
                            store.updateWhatIfCourse(id: course.id, title: title)
                        },
                        onSelectGrade: { grade in
                            let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
                            withAnimation(animation) {
                                store.updateWhatIfCourse(id: course.id, expectedGrade: grade)
                            }
                            selectionPulse += 1
                        },
                        onUpdateCredits: { credits in
                            let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
                            withAnimation(animation) {
                                store.updateWhatIfCourse(id: course.id, credits: credits)
                            }
                            selectionPulse += 1
                        },
                        onToggleRetake: { isRetake in
                            let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
                            withAnimation(animation) {
                                store.updateWhatIfCourse(id: course.id, isRetake: isRetake)
                            }
                            selectionPulse += 1
                        },
                        onSelectPreviousGrade: { previous in
                            let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
                            withAnimation(animation) {
                                store.updateWhatIfCourse(id: course.id, previousGrade: .some(previous))
                            }
                            selectionPulse += 1
                        },
                        onDelete: {
                            let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
                            withAnimation(animation) {
                                store.removeWhatIfCourse(id: course.id)
                            }
                            actionPulse += 1
                        }
                    )
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .scale(scale: 0.95).combined(with: .opacity)
                            )
                    )
                }
            }
        }
    }

    private var quickStartCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    VAUIcon("slider.horizontal.3")
                        .font(.body)
                        .foregroundStyle(palette.accentBlue)
                    Text(isVI ? "Thử nhanh kịch bản học kỳ" : "Quick Scenarios")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryInk)
                }
                Text(L10n.string("grade.what_if_subtitle", language: language))
                    .font(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)

            ObsidianDivider()

            scenarioRow(
                icon: "sparkles",
                tint: palette.accentBlue,
                title: isVI ? "Thêm 1 học phần mới · 3 TC đạt A" : "Add 1 new course · 3 credits (A)",
                subtitle: isVI ? "Mô phỏng điểm học kỳ tiếp theo" : "Simulate an upcoming semester course"
            ) {
                addCourse(credits: 3, grade: .a)
            }

            if let lowest = store.retakeCandidateCourses.first {
                ObsidianDivider(inset: 16)
                scenarioRow(
                    icon: "arrow.triangle.2.circlepath",
                    tint: palette.accentCopper,
                    title: isVI ? "Cải thiện \(lowest.subjectName)" : "Retake \(lowest.subjectName)",
                    subtitle: isVI
                        ? "Nâng từ \(lowest.parsedLetterGrade?.rawValue ?? "--") lên A · \(lowest.credits) tín chỉ"
                        : "Upgrade from \(lowest.parsedLetterGrade?.rawValue ?? "--") to A · \(lowest.credits) credits"
                ) {
                    let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
                    withAnimation(animation) {
                        _ = store.addRetakeSimulation(for: lowest)
                    }
                    actionPulse += 1
                }
            }
        }
        .background(palette.surface, in: shape)
        .overlay {
            shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
        }
    }

    private func scenarioRow(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VAUIcon(icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VAUIcon.disclosure
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable(scale: 0.992))
    }

    private func addCourse(credits: Int, grade: VietnameseLetterGrade) {
        let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
        withAnimation(animation) {
            _ = store.addWhatIfCourse(credits: credits, expectedGrade: grade)
        }
        actionPulse += 1
    }

    private var loadingSkeleton: some View {
        VStack(spacing: VAUSpacing.md) {
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    VAUSkeletonBlock(width: 120, height: 14)
                    VAUSkeletonBlock(width: 180, height: 42)
                    VAUSkeletonBlock(height: 14)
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

    private func visibleFraction(_ value: Double) -> Double {
        guard hasAppeared else { return 0 }
        return min(1, max(0, value))
    }

    private func deltaColor(_ delta: Double) -> Color {
        if delta > 0.004 { return palette.success }
        if delta < -0.004 { return palette.danger }
        return palette.secondaryInk
    }

    private func rankColor(for gpa4: Double) -> Color {
        if gpa4 >= 3.60 { return palette.success }
        if gpa4 >= 3.20 { return palette.accentBlue }
        if gpa4 >= 2.50 { return palette.accentCopper }
        return palette.secondaryInk
    }

    private func nextRankHint(for gpa4: Double) -> String? {
        let thresholds: [(Double, String, String)] = [
            (2.00, "Trung bình", "Average"),
            (2.50, "Khá", "Good"),
            (3.20, "Giỏi", "Very Good"),
            (3.60, "Xuất sắc", "Excellent"),
        ]
        if let next = thresholds.first(where: { gpa4 < $0.0 - 0.004 }) {
            let gap = next.0 - gpa4
            let target = isVI ? next.1 : next.2
            return isVI
                ? String(format: "Còn +%.2f để lên mức %@ (%.2f)", gap, target, next.0)
                : String(format: "+%.2f to reach %@ (%.2f)", gap, target, next.0)
        }
        return isVI ? "Đạt mức học lực cao nhất (Xuất sắc)" : "Highest academic rank reached"
    }

    private func formatDelta(_ delta: Double) -> String {
        if abs(delta) < 0.005 { return "0.00" }
        return String(format: "%+.2f", delta)
    }
}

// MARK: - Animated Dual-Marker Runway Scale

private struct DualRunwayScale: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let baseline: Double
    let projected: Double
    let accent: Color

    var body: some View {
        let base = min(1, max(0, baseline))
        let target = min(1, max(0, projected))

        RunwayScale()
            .foregroundStyle(palette.tertiaryInk.opacity(0.35))
            .overlay {
                RunwayScale()
                    .foregroundStyle(accent)
                    .mask { Rectangle().scaleEffect(x: target, anchor: .leading) }
            }
            .overlay {
                GeometryReader { proxy in
                    let width = max(proxy.size.width - 3, 1)
                    // Subtle baseline marker when projected moves away from current GPA.
                    if abs(target - base) > 0.005, base > 0 {
                        Capsule()
                            .fill(palette.secondaryInk.opacity(0.55))
                            .frame(width: 2, height: 12)
                            .offset(x: width * base, y: -1)
                    }
                    Capsule()
                        .fill(accent)
                        .frame(width: 3, height: 18)
                        .offset(x: width * target, y: -4)
                        .opacity(target > 0 ? 1 : 0)
                }
            }
            .frame(height: 10)
            .padding(.vertical, 4)
            .animation(reduceMotion ? nil : .smooth(duration: 0.58), value: target)
            .animation(reduceMotion ? nil : .smooth(duration: 0.58), value: base)
            .accessibilityHidden(true)
    }
}

// MARK: - Interactive Simulated Course Card

private struct WhatIfCourseEditorCard: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var gradeSelectionNamespace
    @Namespace private var creditSelectionNamespace

    let index: Int
    let course: WhatIfCourse
    let language: AppLanguage
    let onUpdateTitle: (String) -> Void
    let onSelectGrade: (VietnameseLetterGrade) -> Void
    let onUpdateCredits: (Int) -> Void
    let onToggleRetake: (Bool) -> Void
    let onSelectPreviousGrade: (VietnameseLetterGrade) -> Void
    let onDelete: () -> Void

    private var isVI: Bool { language == .vi }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            titleHeader
            letterGradeStrip
            ObsidianDivider()
            creditsRow
            retakeRow
        }
        .padding(16)
        .background(palette.surface, in: shape)
        .overlay {
            shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
        }
    }

    private var titleHeader: some View {
        let titleBinding = Binding<String>(
            get: { course.title },
            set: { onUpdateTitle($0) }
        )
        let placeholder = isVI ? "Học phần giả định #\(index)" : "Simulated course #\(index)"

        return HStack(spacing: VAUSpacing.xs) {
            Text("#\(index)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(course.isRetake ? palette.accentCopper : palette.accentBlue)
                .frame(minWidth: 22, alignment: .leading)

            TextField(placeholder, text: titleBinding)
                .font(.body.weight(.semibold))
                .foregroundStyle(palette.primaryInk)

            if course.isRetake, let prev = course.previousGrade {
                Text("\(prev.rawValue) → \(course.expectedGrade.rawValue)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.accentCopper)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(palette.subtleCopperFill, in: Capsule())
                    .fixedSize(horizontal: true, vertical: false)
            }

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.tertiaryInk)
                    .frame(width: 28, height: 28)
                    .background(palette.elevatedSurface, in: Circle())
            }
            .buttonStyle(.obsidianPressable)
            .accessibilityLabel(isVI ? "Xóa học phần" : "Remove course")
        }
    }

    private var letterGradeStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(VietnameseLetterGrade.allCases, id: \.self) { grade in
                    let isSelected = course.expectedGrade == grade
                    let tone = gradeTint(grade)
                    Button {
                        onSelectGrade(grade)
                    } label: {
                        VStack(spacing: 1) {
                            Text(grade.rawValue)
                                .font(.subheadline.weight(.bold).monospacedDigit())
                            Text(String(format: "%.1f", grade.gradePoint4))
                                .font(.caption2.monospacedDigit())
                                .opacity(isSelected ? 0.9 : 0.7)
                        }
                        .foregroundStyle(isSelected ? palette.onAccent : palette.secondaryInk)
                        .frame(minWidth: 42)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 7)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(tone)
                                    .matchedGeometryEffect(id: "grade-pill", in: gradeSelectionNamespace)
                            } else {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(palette.elevatedSurface)
                            }
                        }
                    }
                    .buttonStyle(.obsidianPressable)
                }
            }
        }
    }

    private var creditsRow: some View {
        HStack(spacing: VAUSpacing.xs) {
            Text(L10n.string("grade.col_credits", language: language))
                .font(.footnote.weight(.medium))
                .foregroundStyle(palette.secondaryInk)

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                ForEach(Array(GradesStore.validCreditRange), id: \.self) { credit in
                    let selected = course.credits == credit
                    Button {
                        onUpdateCredits(credit)
                    } label: {
                        Text("\(credit)")
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(selected ? palette.accentBlue : palette.secondaryInk)
                            .frame(width: 30, height: 28)
                            .background {
                                if selected {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(palette.subtleBlueFill)
                                        .matchedGeometryEffect(id: "credit-pill", in: creditSelectionNamespace)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var retakeRow: some View {
        let retakeBinding = Binding<Bool>(
            get: { course.isRetake },
            set: { onToggleRetake($0) }
        )

        return VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            Toggle(isOn: retakeBinding) {
                Text(L10n.string("grade.what_if_retake", language: language))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(palette.primaryInk)
            }
            .tint(palette.accentCopper)

            if course.isRetake {
                HStack(spacing: VAUSpacing.xs) {
                    Text(isVI ? "Điểm chữ trước đó" : "Previous grade")
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)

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
                        HStack(spacing: 4) {
                            Text(course.previousGrade?.rawValue ?? VietnameseLetterGrade.c.rawValue)
                                .font(.footnote.weight(.semibold).monospacedDigit())
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                        }
                        .foregroundStyle(palette.accentCopper)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(palette.subtleCopperFill, in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.obsidianPressable)
                }
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private func gradeTint(_ grade: VietnameseLetterGrade) -> Color {
        switch grade {
        case .a, .bPlus: palette.accentBlue
        case .b, .cPlus: palette.accentBlue.opacity(0.85)
        case .c, .dPlus, .d: palette.accentCopper
        case .f: palette.danger
        }
    }
}
