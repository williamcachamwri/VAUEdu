import SwiftUI
import VAUCore
import VAUDesignSystem

public struct AttendanceHistoryView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: AttendanceStore
    private let language: AppLanguage

    @State private var selectedRecord: AttendanceSessionRecord?
    @State private var hasAppeared = false
    @State private var filterPulse = 0

    public init(
        repository: any StudentDataRepository,
        language: AppLanguage = .vi
    ) {
        self._store = State(initialValue: AttendanceStore(repository: repository))
        self.language = language
    }

    public init(
        store: AttendanceStore,
        language: AppLanguage = .vi
    ) {
        self._store = State(initialValue: store)
        self.language = language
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
        .navigationTitle(L10n.string("attendance.title", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .refreshable {
            await store.load(forceRefresh: true)
        }
        .sheet(item: $selectedRecord) { record in
            AttendanceComplaintSheet(
                record: record,
                store: store,
                language: language
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .vauSensoryFeedback(trigger: filterPulse, style: .selection)
        .task {
            await store.load()
            hasAppeared = true
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        if store.history != nil {
            attendanceRateHeroCard(stats: store.activeStats)
                .vauEntrance(visible: hasAppeared, index: 0)

            statusMetricGrid(stats: store.activeStats)
                .vauEntrance(visible: hasAppeared, index: 1)

            if !store.availableSubjects.isEmpty {
                subjectFilterBar
                    .vauEntrance(visible: hasAppeared, index: 2)
            }

            temporalTimelineSection
                .vauEntrance(visible: hasAppeared, index: 3)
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
                systemImage: "checklist",
                title: L10n.string("common.no_data", language: language)
            )
        }
    }

    private func attendanceRateHeroCard(stats: AttendanceStats) -> some View {
        let rate = stats.attendanceRate
        let percentage = Int((rate * 100).rounded())
        let ringColor: Color = if rate >= 0.85 {
            palette.success
        } else if rate >= 0.70 {
            palette.warning
        } else {
            palette.danger
        }
        let ringAnimation = VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion)

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card, elevated: true) {
            HStack(spacing: VAUSpacing.md) {
                ZStack {
                    Circle()
                        .stroke(palette.elevatedSurface, lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: rate)
                        .stroke(
                            ringColor,
                            style: StrokeStyle(lineWidth: 8, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(ringAnimation, value: rate)

                    Text("\(percentage)%")
                        .vauTextStyle(.metric)
                        .foregroundStyle(palette.primaryInk)
                        .contentTransition(.numericText(value: Double(percentage)))
                        .animation(ringAnimation, value: percentage)
                }
                .frame(width: 76, height: 76)
                .accessibilityLabel(L10n.string("attendance.rate", language: language))
                .accessibilityValue("\(percentage)%")

                VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                    Text(L10n.string("attendance.rate", language: language))
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Text(
                        store.selectedSubject
                            ?? L10n.string("common.all", language: language)
                    )
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                    Text("\(stats.presentCount + stats.lateCount)/\(stats.totalMarkedSessions)")
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
        }
    }

    private func statusMetricGrid(stats: AttendanceStats) -> some View {
        let columns = [
            GridItem(.flexible(), spacing: VAUSpacing.xs),
            GridItem(.flexible(), spacing: VAUSpacing.xs),
        ]
        return LazyVGrid(columns: columns, spacing: VAUSpacing.xs) {
            MetricTile(
                label: L10n.string("attendance.present", language: language),
                value: "\(stats.presentCount)",
                tone: .success,
                compact: true
            )
            MetricTile(
                label: L10n.string("attendance.late", language: language),
                value: "\(stats.lateCount)",
                tone: .warning,
                compact: true
            )
            MetricTile(
                label: L10n.string("attendance.excused", language: language),
                value: "\(stats.excusedCount)",
                tone: .blue,
                compact: true
            )
            MetricTile(
                label: L10n.string("attendance.absent", language: language),
                value: "\(stats.absentCount)",
                tone: .danger,
                compact: true
            )
        }
    }

    private var subjectFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: VAUSpacing.xs) {
                filterChip(
                    title: L10n.string("common.all", language: language),
                    isSelected: store.selectedSubject == nil
                ) {
                    selectSubject(nil)
                }

                ForEach(store.availableSubjects, id: \.self) { subject in
                    filterChip(
                        title: subject,
                        isSelected: store.selectedSubject == subject
                    ) {
                        selectSubject(subject)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func filterChip(
        title: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .vauTextStyle(.footnoteMedium)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .allowsTightening(true)
                .foregroundStyle(isSelected ? palette.accentBlue : palette.secondaryInk)
                .padding(.horizontal, VAUSpacing.sm)
                .padding(.vertical, VAUSpacing.xs)
                .background(
                    isSelected ? palette.subtleBlueFill : palette.surface,
                    in: Capsule()
                )
                .overlay {
                    Capsule()
                        .strokeBorder(
                            isSelected
                                ? palette.accentBlue.opacity(palette.isDark ? 0.38 : 0.30)
                                : palette.hairline,
                            lineWidth: VAURadius.hairline
                        )
                }
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.obsidianPressable)
    }

    @ViewBuilder
    private var temporalTimelineSection: some View {
        let sections = store.groupedSections
        if sections.isEmpty {
            VAUEmptyStateView(
                systemImage: "calendar.badge.exclamationmark",
                title: L10n.string("common.no_data", language: language)
            )
        } else {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    SectionHeader(
                        bucketTitle(for: section.bucket),
                        subtitle: "\(section.records.count)"
                    )
                    .padding(.top, VAUSpacing.xs)

                    ForEach(section.records) { record in
                        Button {
                            selectedRecord = record
                        } label: {
                            AttendanceSessionRow(record: record, language: language)
                        }
                        .buttonStyle(.obsidianPressable)
                    }
                }
            }
        }
    }

    private var loadingSkeleton: some View {
        VStack(spacing: VAUSpacing.md) {
            ObsidianCard {
                HStack(spacing: VAUSpacing.md) {
                    VAUSkeletonBlock(width: 72, height: 72, cornerRadius: 36)
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        VAUSkeletonBlock(width: 130, height: 18)
                        VAUSkeletonBlock(width: 90, height: 14)
                    }
                }
            }

            ForEach(0..<3, id: \.self) { _ in
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        VAUSkeletonBlock(width: 180, height: 16)
                        VAUSkeletonBlock(width: 120, height: 13)
                    }
                }
            }
        }
    }

    private func selectSubject(_ subject: String?) {
        let animation = VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)
        withAnimation(animation) {
            store.selectSubject(subject)
        }
        filterPulse += 1
    }

    private func bucketTitle(for bucket: AttendanceTemporalBucket) -> String {
        switch bucket {
        case .today: L10n.string("attendance.section_today", language: language)
        case .thisWeek: L10n.string("attendance.section_this_week", language: language)
        case .lastWeek: L10n.string("attendance.section_last_week", language: language)
        case .older: L10n.string("attendance.section_older", language: language)
        case .other: L10n.string("attendance.section_other", language: language)
        }
    }
}

private struct AttendanceSessionRow: View {
    @Environment(\.vauPalette) private var palette

    let record: AttendanceSessionRecord
    let language: AppLanguage

    var body: some View {
        let status = AttendanceComplaintSheet.statusPresentation(
            for: record.status,
            language: language
        )

        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                HStack(alignment: .top, spacing: VAUSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.subjectName)
                            .vauTextStyle(.bodyMedium)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .truncationMode(.tail)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(formattedDateAndPeriods)
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    StatusPill(
                        status.title,
                        tone: status.tone,
                        systemImage: status.icon,
                        compact: true
                    )
                }

                HStack(spacing: VAUSpacing.xs) {
                    if let room = record.roomCode, !room.isEmpty {
                        StatusPill(
                            room,
                            tone: .neutral,
                            systemImage: "mappin",
                            compact: true
                        )
                    }

                    if let lecturer = record.lecturerName, !lecturer.isEmpty {
                        Text(lecturer)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                    }

                    Spacer(minLength: VAUSpacing.xs)

                    if let complaint = record.complaint {
                        let tone: StatusPillTone = switch complaint.status {
                        case .pending: .warning
                        case .approved: .success
                        case .rejected: .danger
                        }
                        StatusPill(
                            L10n.string("attendance.complaint_title", language: language),
                            tone: tone,
                            systemImage: "doc.badge.clock",
                            compact: true
                        )
                    }

                    Image(systemName: "chevron.right")
                        .font(VAUType.footnoteMedium)
                        .foregroundStyle(palette.tertiaryInk)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private var formattedDateAndPeriods: String {
        let dateText = record.sessionDate.formatted(date: .abbreviated, time: .omitted)
        guard let start = record.startPeriod else { return dateText }
        let end = record.endPeriod ?? start
        let periodText = if start == end {
            L10n.string(
                "schedule.period_single",
                language: language,
                arguments: ["period": "\(start)"]
            )
        } else {
            L10n.string(
                "schedule.period_range",
                language: language,
                arguments: ["from": "\(start)", "to": "\(end)"]
            )
        }
        return "\(dateText) · \(periodText)"
    }
}
