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
            departureBoardCard(
                entry: entry,
                badgeTitle: L10n.string("home.live_now", language: language),
                badgeTone: .copper,
                countdownText: Self.formattedCountdown(
                    remainingSeconds: remainingSeconds,
                    isOngoing: true,
                    language: language
                ),
                countdownNumericValue: remainingSeconds,
                progress: Self.progressFraction(for: status, bellSchedule: bellSchedule),
                accentColor: palette.accentCopper,
                borderTint: palette.accentCopper.opacity(palette.isDark ? 0.36 : 0.28)
            )

        case let .upcoming(entry, _, remainingSeconds):
            let isExam = entry.kind.isExam
            let accent = isExam ? palette.accentCopper : palette.accentBlue
            departureBoardCard(
                entry: entry,
                badgeTitle: L10n.string("home.next_class", language: language),
                badgeTone: isExam ? .copper : .blue,
                countdownText: Self.formattedCountdown(
                    remainingSeconds: remainingSeconds,
                    isOngoing: false,
                    language: language
                ),
                countdownNumericValue: remainingSeconds,
                progress: nil,
                accentColor: accent,
                borderTint: isExam
                    ? palette.accentCopper.opacity(palette.isDark ? 0.30 : 0.24)
                    : nil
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

    private func departureBoardCard(
        entry: ScheduleEntry,
        badgeTitle: String,
        badgeTone: StatusPillTone,
        countdownText: String,
        countdownNumericValue: TimeInterval,
        progress: Double?,
        accentColor: Color,
        borderTint: Color?
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous)
        let timeBounds = splitTimeRange(for: entry)
        let progressAnimation = VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion)

        return VStack(alignment: .leading, spacing: VAUSpacing.sm) {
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
                    .minimumScaleFactor(0.80)
                    .allowsTightening(true)
                    .fixedSize(horizontal: true, vertical: false)
                    .contentTransition(.numericText(value: countdownNumericValue))
                    .animation(progressAnimation, value: countdownText)
            }

            HStack(alignment: .center, spacing: VAUSpacing.sm) {
                Text(timeBounds.start)
                    .vauTextStyle(.metricLarge)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                flightVectorTrack(progress: progress, accentColor: accentColor, animation: progressAnimation)

                Text(timeBounds.end)
                    .vauTextStyle(.metricLarge)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.top, 2)

            VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                Text(entry.subjectName)
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: VAUSpacing.xs) {
                    Text(periodLabel(for: entry))
                        .vauTextStyle(.code)
                        .foregroundStyle(accentColor)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    if let lecturer = entry.lecturerName, !lecturer.isEmpty {
                        Text("·")
                            .foregroundStyle(palette.tertiaryInk)

                        Text(lecturer)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }

            if entry.roomCode != nil || entry.effectiveLMSCourseID != nil {
                ObsidianDivider()

                HStack(spacing: VAUSpacing.xs) {
                    if let roomCode = entry.roomCode, !roomCode.isEmpty {
                        actionChip(
                            title: roomCode,
                            systemImage: "mappin.and.ellipse",
                            trailingSymbol: "arrow.up.right",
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
                            trailingSymbol: nil,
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
        .padding(VAUSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface, in: shape)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(accentColor.opacity(palette.isDark ? 0.85 : 0.72))
                .frame(height: 1.5)
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(borderTint ?? palette.hairline, lineWidth: VAURadius.hairline)
        }
    }

    private func flightVectorTrack(
        progress: Double?,
        accentColor: Color,
        animation: Animation
    ) -> some View {
        GeometryReader { proxy in
            let width = max(24, proxy.size.width)
            let clamped = min(max(progress ?? 0, 0), 1)
            let dotSize: CGFloat = 7
            let dotOffset = (width - dotSize) * clamped

            ZStack(alignment: .leading) {
                if progress != nil {
                    Capsule()
                        .fill(palette.hairline)
                        .frame(height: 2)

                    Capsule()
                        .fill(accentColor)
                        .frame(width: max(dotSize, width * clamped), height: 2)
                        .animation(animation, value: clamped)

                    Circle()
                        .fill(accentColor)
                        .frame(width: dotSize, height: dotSize)
                        .overlay {
                            Circle().strokeBorder(palette.surface, lineWidth: 1.5)
                        }
                        .offset(x: dotOffset)
                        .animation(animation, value: clamped)
                } else {
                    Canvas { context, size in
                        let midY = size.height * 0.5
                        var line = Path()
                        line.move(to: CGPoint(x: 0, y: midY))
                        line.addLine(to: CGPoint(x: max(0, size.width - 7), y: midY))
                        context.stroke(
                            line,
                            with: .color(palette.secondaryInk.opacity(0.45)),
                            style: StrokeStyle(lineWidth: 1.0, lineCap: .round, dash: [3, 3])
                        )

                        var arrow = Path()
                        arrow.move(to: CGPoint(x: size.width - 6, y: midY - 3.5))
                        arrow.addLine(to: CGPoint(x: size.width - 1, y: midY))
                        arrow.addLine(to: CGPoint(x: size.width - 6, y: midY + 3.5))
                        context.stroke(
                            arrow,
                            with: .color(accentColor.opacity(0.85)),
                            style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round)
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 14)
        .accessibilityHidden(true)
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

    private func actionChip(
        title: String,
        systemImage: String,
        trailingSymbol: String?,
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
                    .minimumScaleFactor(0.82)
                    .allowsTightening(true)
                if let trailingSymbol {
                    Image(systemName: trailingSymbol)
                        .font(.system(size: 10, weight: .semibold))
                }
            }
            .foregroundStyle(tint)
            .padding(.horizontal, VAUSpacing.sm)
            .padding(.vertical, 7)
            .background(fill, in: Capsule())
            .overlay {
                Capsule().strokeBorder(tint.opacity(0.24), lineWidth: VAURadius.hairline)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.obsidianPressable)
    }

    private func splitTimeRange(for entry: ScheduleEntry) -> (start: String, end: String) {
        guard let range = bellSchedule.formattedTimeRange(for: entry) else {
            return ("--:--", "--:--")
        }
        let parts = range.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2 else {
            return (range, "--:--")
        }
        return (parts[0], parts[1])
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
