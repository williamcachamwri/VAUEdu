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
        Group {
            switch status {
            case let .ongoing(entry, _, seconds):
                boardingPass(entry, ongoing: true, seconds: seconds)
            case let .upcoming(entry, _, seconds):
                boardingPass(entry, ongoing: false, seconds: seconds)
            case let .finishedForDay(lastEntry):
                daySummary("home.finished_today", subtitle: lastEntry.subjectName, symbol: "checkmark")
            case .noClassesToday:
                daySummary("home.no_schedule_today", subtitle: L10n.string("schedule.title", language: language), symbol: "calendar")
            }
        }
        .frame(maxWidth: 600)
    }

    private func boardingPass(_ entry: ScheduleEntry, ongoing: Bool, seconds: TimeInterval) -> some View {
        let title = L10n.string(ongoing ? "home.live_now" : "home.next_class", language: language)
        let label = statusHeaderText(statusLabel: title, isExam: entry.kind.isExam)
        let countdown = Self.formattedCountdown(remainingSeconds: seconds, isOngoing: ongoing, language: language)
        let progress = Self.progressFraction(for: status, bellSchedule: bellSchedule)
        let range = bellSchedule.formattedTimeRange(for: entry)?.replacingOccurrences(of: " - ", with: " – ")

        return VStack(spacing: 0) {
            Button(action: onOpenSchedule) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 6) {
                        Image(systemName: ongoing ? "waveform" : "clock")
                        Text(label)
                            .font(VAUType.footnoteMedium)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 2)
                        Text(countdown)
                            .font(VAUType.code)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
                            .animation(reduceMotion ? nil : VAUAnimation.smooth, value: countdown)
                    }
                    .foregroundStyle(palette.accentBlue)
                    Text(entry.subjectName)
                        .vauTextStyle(.title)
                        .foregroundStyle(palette.primaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    if let lecturer = entry.lecturerName, !lecturer.isEmpty {
                        Text(lecturer).font(VAUType.subheadline).foregroundStyle(palette.secondaryInk)
                    }
                    if let progress {
                        ProgressView(value: progress).tint(palette.accentBlue)
                            .accessibilityLabel(Text(label))
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.obsidianPressable)

            Divider().padding(.horizontal, 18).padding(.vertical, 6)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    timeBlock(range, entry).fixedSize()
                    Spacer(minLength: 4)
                    actions(entry).fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    timeBlock(range, entry)
                    actions(entry)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 14)
        }
        .background(palette.surface, in: .rect(cornerRadius: 22))
    }

    private func timeBlock(_ range: String?, _ entry: ScheduleEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let range { Text(range).font(VAUType.codeLarge).foregroundStyle(palette.primaryInk) }
            Text(periodLabel(for: entry)).font(VAUType.footnote).foregroundStyle(palette.secondaryInk)
        }
    }

    private func actions(_ entry: ScheduleEntry) -> some View {
        HStack(spacing: 12) {
            if let room = entry.roomCode, !room.isEmpty {
                Button { onOpenRoom(room) } label: {
                    Label(room, systemImage: "mappin").font(VAUType.codeLarge)
                        .foregroundStyle(palette.canvas)
                        .padding(.horizontal, 11).frame(minHeight: 44)
                        .background(palette.primaryInk, in: .rect(cornerRadius: 10))
                }
            }
            if let course = entry.effectiveLMSCourseID {
                Button { onOpenLMS(course) } label: {
                    Text("LMS ↗").font(VAUType.code).foregroundStyle(palette.accentBlue)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(L10n.string("schedule.open_lms", language: language))
            }
        }
        .buttonStyle(.obsidianPressable)
    }

    private func daySummary(_ key: String, subtitle: String, symbol: String) -> some View {
        Button(action: onOpenSchedule) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .foregroundStyle(palette.signInk)
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(palette.signFill, in: Circle())
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.string(key, language: language))
                        .font(VAUType.headline).foregroundStyle(palette.primaryInk)
                    Text(subtitle)
                        .font(VAUType.subheadline).foregroundStyle(palette.secondaryInk)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").foregroundStyle(palette.primaryInk)
            }
            .padding(18)
            .background(palette.surface, in: .rect(cornerRadius: 22))
        }
        .buttonStyle(.obsidianPressable)
    }

    private func statusHeaderText(statusLabel: String, isExam: Bool) -> String {
        guard isExam else { return statusLabel }
        let examTag = L10n.string("schedule.exam_badge", language: language)
        return "\(statusLabel) · \(examTag)"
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
