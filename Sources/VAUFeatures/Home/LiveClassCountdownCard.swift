import SwiftUI
import VAUCore
import VAUDesignSystem

public struct LiveClassCountdownCard: View {
    @Environment(\.vauPalette) private var palette

    private let status: LiveClassStatus
    private let bellSchedule: PeriodClockSchedule
    private let language: AppLanguage
    private let onOpenRoom: (String) -> Void
    private let onOpenLMS: (String) -> Void
    private let onOpenSchedule: () -> Void

    public init(
        status: LiveClassStatus,
        bellSchedule: PeriodClockSchedule = .defaultVAU,
        language: AppLanguage,
        onOpenRoom: @escaping (String) -> Void,
        onOpenLMS: @escaping (String) -> Void,
        onOpenSchedule: @escaping () -> Void
    ) {
        self.status = status
        self.bellSchedule = bellSchedule
        self.language = language
        self.onOpenRoom = onOpenRoom
        self.onOpenLMS = onOpenLMS
        self.onOpenSchedule = onOpenSchedule
    }

    public var body: some View {
        switch status {
        case let .ongoing(entry, _, remainingSeconds):
            activeCard(
                entry: entry,
                badgeTitle: L10n.string("home.live_now", language: language),
                badgeTone: .copper,
                countdownText: Self.formattedCountdown(
                    remainingSeconds: remainingSeconds,
                    isOngoing: true,
                    language: language
                ),
                borderTint: palette.accentCopper.opacity(palette.isDark ? 0.34 : 0.28)
            )

        case let .upcoming(entry, _, remainingSeconds):
            activeCard(
                entry: entry,
                badgeTitle: L10n.string("home.next_class", language: language),
                badgeTone: entry.kind.isExam ? .copper : .blue,
                countdownText: Self.formattedCountdown(
                    remainingSeconds: remainingSeconds,
                    isOngoing: false,
                    language: language
                ),
                borderTint: entry.kind.isExam
                    ? palette.accentCopper.opacity(palette.isDark ? 0.30 : 0.24)
                    : nil
            )

        case let .finishedForDay(lastEntry):
            calmSummaryCard(
                systemImage: "checkmark.circle",
                iconColor: palette.success,
                iconBackground: palette.subtleSuccessFill,
                title: L10n.string("home.finished_today", language: language),
                subtitle: lastEntry.subjectName
            )

        case .noClassesToday:
            calmSummaryCard(
                systemImage: "calendar",
                iconColor: palette.secondaryInk,
                iconBackground: palette.elevatedSurface,
                title: L10n.string("home.no_schedule_today", language: language),
                subtitle: L10n.string("schedule.title", language: language)
            )
        }
    }

    private func activeCard(
        entry: ScheduleEntry,
        badgeTitle: String,
        badgeTone: StatusPillTone,
        countdownText: String,
        borderTint: Color?
    ) -> some View {
        ObsidianCard(
            padding: VAUSpacing.md,
            cornerRadius: VAURadius.card,
            borderColor: borderTint
        ) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(spacing: VAUSpacing.xs) {
                    StatusPill(
                        badgeTitle,
                        tone: badgeTone,
                        systemImage: badgeTone == .copper ? "dot.radiowaves.left.and.right" : "clock",
                        compact: true
                    )

                    if entry.kind.isExam {
                        StatusPill(
                            L10n.string("schedule.exam_badge", language: language),
                            tone: .copper,
                            compact: true
                        )
                    }

                    Spacer(minLength: VAUSpacing.xs)

                    Text(countdownText)
                        .vauTextStyle(.metricCompact)
                        .foregroundStyle(badgeTone.foreground(in: palette))
                        .lineLimit(1)
                }

                VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                    Text(entry.subjectName)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(2)

                    HStack(spacing: VAUSpacing.sm) {
                        if let timeRange = bellSchedule.formattedTimeRange(for: entry) {
                            Label(timeRange, systemImage: "clock")
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(palette.secondaryInk)
                        }

                        Text(periodLabel(for: entry))
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.tertiaryInk)
                    }
                }

                if entry.roomCode != nil || entry.effectiveLMSCourseID != nil {
                    ObsidianDivider()

                    HStack(spacing: VAUSpacing.xs) {
                        if let roomCode = entry.roomCode, !roomCode.isEmpty {
                            actionChip(
                                title: roomCode,
                                systemImage: "mappin.and.ellipse",
                                tint: palette.accentCopper,
                                fill: palette.subtleCopperFill
                            ) {
                                onOpenRoom(roomCode)
                            }
                        }

                        if let lmsID = entry.effectiveLMSCourseID {
                            actionChip(
                                title: L10n.string("schedule.open_lms", language: language),
                                systemImage: "arrow.up.forward.app",
                                tint: palette.accentBlue,
                                fill: palette.subtleBlueFill
                            ) {
                                onOpenLMS(lmsID)
                            }
                        }

                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private func calmSummaryCard(
        systemImage: String,
        iconColor: Color,
        iconBackground: Color,
        title: String,
        subtitle: String
    ) -> some View {
        Button(action: onOpenSchedule) {
            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                HStack(spacing: VAUSpacing.sm) {
                    ZStack {
                        RoundedRectangle(cornerRadius: VAURadius.compact, style: .continuous)
                            .fill(iconBackground)
                        Image(systemName: systemImage)
                            .font(VAUType.headline)
                            .foregroundStyle(iconColor)
                    }
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)

                        Text(subtitle)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                    }

                    Spacer(minLength: VAUSpacing.xs)

                    Image(systemName: "chevron.right")
                        .font(VAUType.footnoteMedium)
                        .foregroundStyle(palette.tertiaryInk)
                }
            }
        }
        .buttonStyle(.obsidianPressable)
    }

    private func actionChip(
        title: String,
        systemImage: String,
        tint: Color,
        fill: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: VAUSpacing.xxs) {
                Image(systemName: systemImage)
                    .font(VAUType.footnoteMedium)
                Text(title)
                    .vauTextStyle(.footnoteMedium)
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, VAUSpacing.sm)
            .padding(.vertical, 7)
            .background(fill, in: Capsule())
            .overlay {
                Capsule().strokeBorder(tint.opacity(0.24), lineWidth: VAURadius.hairline)
            }
        }
        .buttonStyle(.obsidianPressable)
    }

    private func periodLabel(for entry: ScheduleEntry) -> String {
        if entry.startPeriod == entry.endPeriod {
            return L10n.string(
                "schedule.period_single",
                language: language,
                arguments: ["period": "\(entry.startPeriod)"]
            )
        }
        return L10n.string(
            "schedule.period_range",
            language: language,
            arguments: ["from": "\(entry.startPeriod)", "to": "\(entry.endPeriod)"]
        )
    }

    nonisolated public static func formattedCountdown(
        remainingSeconds: TimeInterval,
        isOngoing: Bool,
        language: AppLanguage
    ) -> String {
        let totalMinutes = max(1, Int(ceil(remainingSeconds / 60.0)))
        if totalMinutes < 60 {
            let key = isOngoing ? "home.remaining_minutes" : "home.starts_in_minutes"
            return L10n.string(key, language: language, arguments: ["minutes": "\(totalMinutes)"])
        }

        let hours = totalMinutes / 60
        let remainder = totalMinutes % 60
        if remainder == 0 {
            return "\(hours)h"
        }
        return "\(hours)h \(remainder)m"
    }
}
