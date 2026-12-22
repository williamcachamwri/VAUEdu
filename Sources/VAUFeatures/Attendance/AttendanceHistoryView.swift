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
                FlightHeading(L10n.string("attendance.title", language: language), symbol: "checkmark")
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
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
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
            if !store.availableSubjects.isEmpty {
                subjectFilterBar
                    .vauEntrance(visible: hasAppeared, index: 0)
            }
            attendanceRateHeroCard(stats: store.activeStats)
                .vauEntrance(visible: hasAppeared, index: 1)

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
        let measured = stats.totalMarkedSessions > 0 || stats.reportedRate != nil
        let records = store.filteredRecords.sorted { $0.sessionDate < $1.sessionDate }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.string("attendance.rate", language: language))
                        .font(.subheadline.weight(.medium)).foregroundStyle(palette.secondaryInk)
                    Text(measured ? stats.attendanceRate.formatted(.percent.precision(.fractionLength(0))) : "—")
                        .font(.system(size: 46, weight: .semibold, design: .rounded))
                        .contentTransition(reduceMotion ? .opacity : .numericText())
                        .foregroundStyle(palette.primaryInk)
                }
                Spacer()
                if stats.totalMarkedSessions > 0 {
                    Text("\(stats.presentCount + stats.lateCount)/\(stats.totalMarkedSessions)")
                        .font(.title3.monospacedDigit()).foregroundStyle(palette.secondaryInk)
                }
            }
            if !records.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 4) {
                        ForEach(records) { item in
                            let mark = AttendanceComplaintSheet.statusPresentation(for: item.status, language: language)
                            let ink = mark.tone.foreground(in: palette)
                            Button { selectedRecord = item } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: mark.icon).font(.body.weight(.medium))
                                    Text(item.sessionDate, format: .dateTime.day().month(.twoDigits))
                                        .font(.system(size: 11, weight: .medium)).minimumScaleFactor(0.7)
                                }
                                .foregroundStyle(ink)
                                .frame(width: 45, height: 63)
                                .background(ink.opacity(0.10), in: .rect(cornerRadius: 14))
                            }
                            .buttonStyle(.obsidianPressable)
                            .accessibilityLabel("\(item.subjectName), \(item.sessionDate.formatted(date: .abbreviated, time: .omitted)), \(mark.title)")
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content.opacity(phase.isIdentity ? 1 : 0.8)
                            }
                        }
                    }
                }
                .defaultScrollAnchor(.trailing)
                .scrollIndicators(.hidden)
                .id(store.selectedSubject)
            }
            Divider()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 20)], spacing: 12) {
                statistic("attendance.present", stats.presentCount, .success)
                statistic("attendance.late", stats.lateCount, .warning)
                statistic("attendance.excused", stats.excusedCount, .blue)
                statistic("attendance.absent", stats.absentCount, .danger)
                if stats.unmarkedCount > 0 { statistic("attendance.unmarked", stats.unmarkedCount, .neutral) }
            }
        }
        .padding(18)
        .background(palette.surface, in: .rect(cornerRadius: 24))
    }

    private func statistic(_ key: String, _ count: Int, _ tone: StatusPillTone) -> some View {
        HStack(spacing: 6) {
            Circle().fill(tone.foreground(in: palette)).frame(width: 6, height: 6)
            Text(L10n.string(key, language: language))
                .font(.footnote).foregroundStyle(palette.secondaryInk)
            Spacer(minLength: 0)
            Text("\(count)").font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(palette.primaryInk)
                .contentTransition(reduceMotion ? .opacity : .numericText())
        }
        .accessibilityElement(children: .combine)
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
        FlightFilter(title, selected: isSelected, action: action)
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
