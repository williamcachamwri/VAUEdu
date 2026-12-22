import SwiftUI
import VAUCore
import VAUDesignSystem

public struct LiveClassCountdownCard: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            activeSessionCard(
                entry: entry,
                statusLabel: L10n.string("home.live_now", language: language),
                isOngoing: true,
                countdownText: Self.formattedCountdown(
                    remainingSeconds: remainingSeconds,
                    isOngoing: true,
                    language: language
                ),
                countdownNumericValue: remainingSeconds,
                progress: Self.progressFraction(for: status, bellSchedule: bellSchedule),
                accentColor: palette.accentCopper
            )

        case let .upcoming(entry, _, remainingSeconds):
            let accent = entry.kind.isExam ? palette.accentCopper : palette.accentBlue
            activeSessionCard(
                entry: entry,
                statusLabel: L10n.string("home.next_class", language: language),
                isOngoing: false,
                countdownText: Self.formattedCountdown(
                    remainingSeconds: remainingSeconds,
                    isOngoing: false,
                    language: language
                ),
                countdownNumericValue: remainingSeconds,
                progress: nil,
                accentColor: accent
            )

        case let .finishedForDay(lastEntry):
            calmSummaryCard(
                systemImage: "checkmark.circle",
                iconColor: palette.success,
                title: L10n.string("home.finished_today", language: language),
                subtitle: lastEntry.subjectName
            )

        case .noClassesToday:
            calmSummaryCard(
                systemImage: "calendar",
                iconColor: palette.secondaryInk,
                title: L10n.string("home.no_schedule_today", language: language),
                subtitle: L10n.string("schedule.title", language: language)
            )
        }
    }

    private func activeSessionCard(
        entry: ScheduleEntry,
        statusLabel: String,
        isOngoing: Bool,
        countdownText: String,
        countdownNumericValue: TimeInterval,
        progress: Double?,
        accentColor: Color
    ) -> some View {
        let smoothAnim = VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion)

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(alignment: .top, spacing: VAUSpacing.sm) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(accentColor)
                        .frame(width: 3)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                        HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.xs) {
                            HStack(spacing: 6) {
                                if isOngoing {
                                    Circle()
                                        .fill(accentColor)
                                        .frame(width: 6, height: 6)
                                        .accessibilityHidden(true)
                                }

                                Text(statusHeaderText(statusLabel: statusLabel, isExam: entry.kind.isExam))
                                    .vauTextStyle(.footnoteMedium)
                                    .foregroundStyle(accentColor)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.84)
                            }

                            Spacer(minLength: VAUSpacing.xs)

                            Text(countdownText)
                                .vauTextStyle(.footnoteMedium)
                                .monospacedDigit()
                                .foregroundStyle(isOngoing ? accentColor : palette.secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .fixedSize(horizontal: true, vertical: false)
                                .contentTransition(.numericText(value: countdownNumericValue))
                                .animation(smoothAnim, value: countdownText)
                        }

                        Text(entry.subjectName)
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .truncationMode(.tail)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 1)

                        Text(scheduleMetaLine(for: entry))
                            .vauTextStyle(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                            .allowsTightening(true)

                        if let lecturer = entry.lecturerName, !lecturer.isEmpty {
                            Text(lecturer)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.tertiaryInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)

                if let progress {
                    progressBar(fraction: progress, accentColor: accentColor, animation: smoothAnim)
                }

                if entry.roomCode != nil || entry.effectiveLMSCourseID != nil {
                    ObsidianDivider()

                    HStack(spacing: VAUSpacing.md) {
                        if let roomCode = entry.roomCode, !roomCode.isEmpty {
                            inlineActionButton(
                                title: roomCode,
                                systemImage: "mappin.and.ellipse",
                                tint: palette.primaryInk
                            ) {
                                onOpenRoom(roomCode)
                            }
                        }

                        if let lmsID = entry.effectiveLMSCourseID {
                            inlineActionButton(
                                title: L10n.string("schedule.open_lms", language: language),
                                systemImage: "arrow.up.forward.app",
                                tint: palette.accentBlue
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

    private func progressBar(
        fraction: Double,
        accentColor: Color,
        animation: Animation
    ) -> some View {
        let clamped = min(max(fraction, 0.02), 1.0)
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.hairline)
                Capsule()
                    .fill(accentColor)
                    .frame(width: max(4, proxy.size.width * clamped))
                    .animation(animation, value: clamped)
            }
        }
        .frame(height: 2.5)
        .accessibilityHidden(true)
    }

    private func inlineActionButton(
        title: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
                Text(title)
                    .vauTextStyle(.footnoteMedium)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
            }
            .foregroundStyle(tint)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable)
    }

    private func calmSummaryCard(
        systemImage: String,
        iconColor: Color,
        title: String,
        subtitle: String
    ) -> some View {
        Button(action: onOpenSchedule) {
            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                HStack(spacing: VAUSpacing.sm) {
                    Image(systemName: systemImage)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(iconColor)
                        .frame(width: 24, alignment: .center)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(subtitle)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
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

    private func statusHeaderText(statusLabel: String, isExam: Bool) -> String {
        guard isExam else { return statusLabel }
        let examTag = L10n.string("schedule.exam_badge", language: language)
        return "\(statusLabel) · \(examTag)"
    }

    private func scheduleMetaLine(for entry: ScheduleEntry) -> String {
        var segments: [String] = []
        if let timeRange = bellSchedule.formattedTimeRange(for: entry), !timeRange.isEmpty {
            segments.append(timeRange.replacingOccurrences(of: " - ", with: " – "))
        }
        segments.append(periodLabel(for: entry))
        if let roomCode = entry.roomCode, !roomCode.isEmpty {
            segments.append(roomCode)
        }
        return segments.joined(separator: " · ")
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

    nonisolated public static func progressFraction(
        for status: LiveClassStatus,
        bellSchedule: PeriodClockSchedule,
        calendar: Calendar = .current
    ) -> Double? {
        guard case let .ongoing(entry, _, remainingSeconds) = status,
              let interval = bellSchedule.resolveTimeInterval(for: entry, calendar: calendar),
              interval.duration > 0
        else {
            return nil
        }
        let elapsed = interval.duration - remainingSeconds
        return min(max(elapsed / interval.duration, 0.0), 1.0)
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
