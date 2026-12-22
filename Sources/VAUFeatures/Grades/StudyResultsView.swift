import SwiftUI
import VAUCore
import VAUDesignSystem

public struct StudyResultsView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: GradesStore
    private let language: AppLanguage
    private let onOpenWhatIf: (() -> Void)?
    private let onSelectSemester: ((SemesterTranscript) -> Void)?

    @State private var hasAppeared = false

    public init(
        repository: any StudentDataRepository,
        language: AppLanguage = .vi,
        onOpenWhatIf: (() -> Void)? = nil,
        onSelectSemester: ((SemesterTranscript) -> Void)? = nil
    ) {
        self._store = State(initialValue: GradesStore(repository: repository))
        self.language = language
        self.onOpenWhatIf = onOpenWhatIf
        self.onSelectSemester = onSelectSemester
    }

    public init(
        store: GradesStore,
        language: AppLanguage = .vi,
        onOpenWhatIf: (() -> Void)? = nil,
        onSelectSemester: ((SemesterTranscript) -> Void)? = nil
    ) {
        self._store = State(initialValue: store)
        self.language = language
        self.onOpenWhatIf = onOpenWhatIf
        self.onSelectSemester = onSelectSemester
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                if store.isStale, let cachedAt = store.cachedAt {
                    StaleDataBanner(
                        cachedAt: cachedAt,
                        message: L10n.string("common.stale_data_title", language: language),
                        refreshTitle: L10n.string("common.refresh", language: language)
                    ) {
                        Task { await store.load(forceRefresh: true) }
                    }
                }

                contentBody
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L10n.string("grade.page_title", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            ToolbarItem(placement: .automatic) {
                whatIfToolbarButton
            }
        }
        .refreshable {
            await store.load(forceRefresh: true)
        }
        .task {
            await store.load()
            hasAppeared = true
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        if let transcript = store.transcript {
            gpaLedgerHero(overview: transcript.overview)
                .vauEntrance(visible: hasAppeared, index: 0)

            whatIfEntryCard
                .vauEntrance(visible: hasAppeared, index: 1)

            semestersSection(transcript.semesters)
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
                systemImage: "graduationcap",
                title: L10n.string("common.no_data", language: language)
            )
        }
    }

    @ViewBuilder
    private var whatIfToolbarButton: some View {
        if let onOpenWhatIf {
            Button(action: onOpenWhatIf) {
                Label(
                    L10n.string("grade.what_if_title", language: language),
                    systemImage: "slider.horizontal.3"
                )
            }
        } else {
            NavigationLink {
                GPAWhatIfView(store: store, language: language)
            } label: {
                Label(
                    L10n.string("grade.what_if_title", language: language),
                    systemImage: "slider.horizontal.3"
                )
            }
        }
    }

    private func gpaLedgerHero(overview: AcademicOverview) -> some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous)
        let ratio = overview.creditCompletionRatio
        let percent = Int((ratio * 100).rounded())
        let heroAnimation = VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion)
        let gpaTone: StatusPillTone = overview.cumulativeGPA4 >= 3.2 ? .success : .blue

        return VStack(alignment: .leading, spacing: VAUSpacing.md) {
            HStack(alignment: .center, spacing: VAUSpacing.xs) {
                Text(L10n.string("grade.cumulative_gpa_4", language: language).uppercased())
                    .font(VAUType.code)
                    .tracking(0.8)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .allowsTightening(true)

                Spacer(minLength: VAUSpacing.xs)

                if !overview.academicRank.isEmpty {
                    StatusPill(overview.academicRank, tone: gpaTone, compact: true)
                }
            }

            HStack(alignment: .lastTextBaseline, spacing: VAUSpacing.md) {
                HStack(alignment: .lastTextBaseline, spacing: VAUSpacing.xxs) {
                    Text(String(format: "%.2f", overview.cumulativeGPA4))
                        .font(.system(size: 42, weight: .bold, design: .default).monospacedDigit())
                        .tracking(-1.0)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText(value: overview.cumulativeGPA4))
                        .animation(heroAnimation, value: overview.cumulativeGPA4)

                    Text("/ 4.00")
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: VAUSpacing.xs)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(L10n.string("grade.cumulative_gpa_10", language: language))
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)

                    Text(String(format: "%.2f", overview.cumulativeGPA10))
                        .vauTextStyle(.metricLarge)
                        .foregroundStyle(palette.accentCopper)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText(value: overview.cumulativeGPA10))
                        .animation(heroAnimation, value: overview.cumulativeGPA10)
                }
            }

            ObsidianDivider()

            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.xs) {
                    Text(L10n.string("grade.progress_title", language: language))
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Spacer(minLength: VAUSpacing.xs)

                    Text(
                        L10n.string(
                            "grade.progress_credits",
                            language: language,
                            arguments: [
                                "current": "\(overview.cumulativeCredits)",
                                "required": "\(overview.requiredCredits)",
                            ]
                        )
                    )
                    .vauTextStyle(.metricCompact)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .contentTransition(.numericText(value: Double(overview.cumulativeCredits)))

                    Text("· \(percent)%")
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.accentCopper)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText(value: Double(percent)))
                }

                segmentedCreditBar(ratio: ratio, animation: heroAnimation)
                    .accessibilityLabel(L10n.string("grade.progress_title", language: language))
                    .accessibilityValue("\(percent)%")
            }

            ObsidianDivider()

            HStack(spacing: VAUSpacing.xs) {
                creditStatItem(
                    label: L10n.string("grade.cumulative_credits", language: language),
                    value: "\(overview.cumulativeCredits)",
                    tone: .neutral
                )
                ObsidianDivider(axis: .vertical)
                    .frame(height: 28)
                creditStatItem(
                    label: L10n.string("grade.registered_credits", language: language),
                    value: "\(overview.registeredCredits)",
                    tone: .neutral
                )
                ObsidianDivider(axis: .vertical)
                    .frame(height: 28)
                creditStatItem(
                    label: L10n.string("grade.debt_credits", language: language),
                    value: "\(overview.debtCredits)",
                    tone: overview.debtCredits > 0 ? .danger : .success
                )
            }
        }
        .padding(VAUSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: shape)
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

    private func segmentedCreditBar(ratio: Double, animation: Animation) -> some View {
        let totalSegments = 20
        let filledCount = Int((min(max(ratio, 0), 1) * Double(totalSegments)).rounded())

        return HStack(spacing: 3) {
            ForEach(0..<totalSegments, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(index < filledCount ? palette.accentCopper : palette.elevatedSurface)
                    .frame(maxWidth: .infinity)
                    .frame(height: 6)
                    .animation(animation, value: filledCount)
            }
        }
    }

    private func creditStatItem(
        label: String,
        value: String,
        tone: StatusPillTone
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.76)
                .allowsTightening(true)
            Text(value)
                .vauTextStyle(.metricCompact)
                .foregroundStyle(tone == .neutral ? palette.primaryInk : tone.foreground(in: palette))
                .lineLimit(1)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var whatIfEntryCard: some View {
        let cardContent = ObsidianCard(
            padding: VAUSpacing.md,
            cornerRadius: VAURadius.card,
            elevated: true
        ) {
            HStack(spacing: VAUSpacing.sm) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(palette.accentBlue)
                    .frame(width: 24, alignment: .center)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("grade.what_if_title", language: language))
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Text(L10n.string("grade.what_if_subtitle", language: language))
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: VAUSpacing.xs)

                if store.hasWhatIfChanges, let projected = store.projectedGPA {
                    StatusPill(
                        String(format: "%.2f", projected.projectedGPA4),
                        tone: projected.deltaGPA4 >= 0 ? .success : .warning,
                        compact: true
                    )
                }

                Image(systemName: "chevron.right")
                    .font(VAUType.footnoteMedium)
                    .foregroundStyle(palette.tertiaryInk)
                    .accessibilityHidden(true)
            }
        }

        if let onOpenWhatIf {
            Button(action: onOpenWhatIf) {
                cardContent
            }
            .buttonStyle(.obsidianPressable)
        } else {
            NavigationLink {
                GPAWhatIfView(store: store, language: language)
            } label: {
                cardContent
            }
            .buttonStyle(.obsidianPressable)
        }
    }

    private func semestersSection(_ semesters: [SemesterTranscript]) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.sm) {
            SectionHeader(
                language == .en ? "Transcript Ledger" : "Bảng điểm theo học kỳ",
                subtitle: "\(semesters.count)"
            )
            .padding(.top, VAUSpacing.xs)

            ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                VStack(spacing: 0) {
                    ForEach(Array(semesters.enumerated()), id: \.element.id) { index, semester in
                        if index > 0 {
                            ObsidianDivider(inset: VAUSpacing.md)
                        }

                        if let onSelectSemester {
                            Button {
                                onSelectSemester(semester)
                            } label: {
                                SemesterSummaryRow(semester: semester, language: language)
                            }
                            .buttonStyle(.obsidianPressable(scale: 0.99))
                        } else {
                            NavigationLink {
                                SemesterDetailView(semester: semester, language: language)
                            } label: {
                                SemesterSummaryRow(semester: semester, language: language)
                            }
                            .buttonStyle(.obsidianPressable(scale: 0.99))
                        }
                    }
                }
            }
        }
    }

    private var loadingSkeleton: some View {
        VStack(spacing: VAUSpacing.md) {
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    VAUSkeletonBlock(width: 120, height: 13)
                    VAUSkeletonBlock(width: 110, height: 38)
                    VAUSkeletonBlock(height: 8, cornerRadius: 4)
                    VAUSkeletonBlock(height: 22)
                }
            }

            ObsidianCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { idx in
                        if idx > 0 {
                            ObsidianDivider(inset: VAUSpacing.md)
                        }
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            VAUSkeletonBlock(width: 190, height: 16)
                            VAUSkeletonBlock(width: 130, height: 13)
                        }
                        .padding(VAUSpacing.md)
                    }
                }
            }
        }
    }
}

private struct SemesterSummaryRow: View {
    @Environment(\.vauPalette) private var palette

    let semester: SemesterTranscript
    let language: AppLanguage

    var body: some View {
        let computed = GPACalculator.semesterSummary(for: semester.courses)
        let gpa4 = semester.semesterGPA4 ?? computed.gpa4
        let gpa10 = semester.semesterGPA10 ?? computed.gpa10

        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            HStack(alignment: .top, spacing: VAUSpacing.sm) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(semester.semesterName)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(
                        L10n.string(
                            "grade.semester_items",
                            language: language,
                            arguments: [
                                "count": "\(semester.courses.count)",
                                "credits": "\(semester.registeredCredits)",
                            ]
                        )
                    )
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: VAUSpacing.xs) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(String(format: "%.2f", gpa4))
                            .vauTextStyle(.metricLarge)
                            .foregroundStyle(gpa4 >= 3.2 ? palette.success : palette.accentBlue)
                            .lineLimit(1)

                        Text(String(format: "%.2f / 10", gpa10))
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                    }

                    Image(systemName: "chevron.right")
                        .font(VAUType.footnoteMedium)
                        .foregroundStyle(palette.tertiaryInk)
                        .accessibilityHidden(true)
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            if semester.conductScore != nil || semester.semesterRank != nil {
                HStack(spacing: VAUSpacing.xs) {
                    if let conductScore = semester.conductScore {
                        HStack(spacing: 4) {
                            Image(systemName: "shield.lefthalf.filled")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(conductScore >= 80 ? palette.accentCopper : palette.secondaryInk)
                                .accessibilityHidden(true)

                            let conductText = if let rank = semester.conductRank, !rank.isEmpty {
                                "\(L10n.string("grade.conduct_score", language: language)): \(conductScore) · \(rank)"
                            } else {
                                "\(L10n.string("grade.conduct_score", language: language)): \(conductScore)"
                            }

                            Text(conductText)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.80)
                                .allowsTightening(true)
                        }
                    }

                    Spacer(minLength: VAUSpacing.xs)

                    if let rank = semester.semesterRank, !rank.isEmpty {
                        StatusPill(rank, tone: .blue, compact: true)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(VAUSpacing.md)
        .contentShape(Rectangle())
    }
}
