import SwiftUI
import VAUCore
import VAUDesignSystem

public struct ScheduleDetailSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    private let entry: ScheduleEntry
    private let bellSchedule: PeriodClockSchedule
    private let language: AppLanguage
    private let onOpenRoom: (String) -> Void
    private let onOpenLMS: (String) -> Void

    public init(
        entry: ScheduleEntry,
        bellSchedule: PeriodClockSchedule,
        language: AppLanguage,
        onOpenRoom: @escaping (String) -> Void,
        onOpenLMS: @escaping (String) -> Void
    ) {
        self.entry = entry
        self.bellSchedule = bellSchedule
        self.language = language
        self.onOpenRoom = onOpenRoom
        self.onOpenLMS = onOpenLMS
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: VAUSpacing.md) {
                    headerCard
                    sessionInfoCard

                    if let exam = entry.kind.examMetadata {
                        examInfoCard(exam)
                    }

                    if let note = entry.note, !note.isEmpty, entry.kind.examMetadata == nil {
                        ObsidianCard {
                            VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                                Text(L10n.string("grade.col_note", language: language))
                                    .vauTextStyle(.footnoteMedium)
                                    .foregroundStyle(palette.secondaryInk)
                                Text(note)
                                    .vauTextStyle(.subheadline)
                                    .foregroundStyle(palette.primaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    actionButtons
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.md)
            }
            .background(palette.canvas)
            .navigationTitle(
                L10n.string(
                    entry.kind.isExam ? "schedule.exam_badge" : "schedule.lesson_badge",
                    language: language
                )
            )
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) {
                        dismiss()
                    }
                }
            }
        }
    }

    private var headerCard: some View {
        ObsidianCard(
            borderColor: entry.kind.isExam
                ? palette.accentCopper.opacity(palette.isDark ? 0.36 : 0.28)
                : nil
        ) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                HStack(spacing: VAUSpacing.xs) {
                    StatusPill(
                        L10n.string(
                            entry.kind.isExam ? "schedule.exam_badge" : "schedule.lesson_badge",
                            language: language
                        ),
                        tone: entry.kind.isExam ? .copper : .blue,
                        compact: true
                    )

                    if !entry.courseCode.isEmpty {
                        Text(entry.courseCode)
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.tertiaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }

                Text(entry.subjectName)
                    .vauTextStyle(.title)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var sessionInfoCard: some View {
        ObsidianCard(padding: 0) {
            VStack(spacing: 0) {
                detailRow(
                    icon: "calendar",
                    label: formattedDate(entry.date),
                    value: periodLabel
                )

                if let timeRange = bellSchedule.formattedTimeRange(for: entry) {
                    ObsidianDivider(inset: VAUSpacing.md)
                    detailRow(
                        icon: "clock",
                        label: timeRange,
                        value: entry.campusName
                    )
                }

                if let roomCode = entry.displayRoomCode, !roomCode.isEmpty {
                    ObsidianDivider(inset: VAUSpacing.md)
                    let canonical = entry.resolvedRoom?.canonicalCode
                    detailRow(
                        icon: "mappin.and.ellipse",
                        label: L10n.string("schedule.room", language: language, arguments: ["room": roomCode]),
                        value: canonical != roomCode ? canonical : nil
                    )
                }

                if let lecturer = entry.lecturerName, !lecturer.isEmpty {
                    ObsidianDivider(inset: VAUSpacing.md)
                    detailRow(
                        icon: "person",
                        label: L10n.string("schedule.lecturer", language: language, arguments: ["name": lecturer]),
                        value: nil
                    )
                }
            }
        }
    }

    private func examInfoCard(_ exam: ExamMetadata) -> some View {
        ObsidianCard(
            elevated: true,
            borderColor: palette.accentCopper.opacity(palette.isDark ? 0.34 : 0.24)
        ) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: VAUSpacing.xs) {
                        if let seat = exam.seatNumber, !seat.isEmpty {
                            StatusPill(
                                L10n.string("schedule.seat_no", language: language, arguments: ["seat": seat]),
                                tone: .copper,
                                compact: true
                            )
                        }
                        if let sitting = exam.sitting {
                            StatusPill(
                                L10n.string("schedule.exam_sitting", language: language, arguments: ["sitting": "\(sitting)"]),
                                tone: .neutral,
                                compact: true
                            )
                        }
                        if let duration = exam.durationMinutes, duration > 0 {
                            StatusPill(
                                L10n.string("schedule.duration_minutes", language: language, arguments: ["minutes": "\(duration)"]),
                                tone: .neutral,
                                compact: true
                            )
                        }
                    }
                }

                if let format = exam.formatTitle, !format.isEmpty {
                    Text(format)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                }

                if let notes = exam.notes, !notes.isEmpty {
                    Text(notes)
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var actionButtons: some View {
        VStack(spacing: VAUSpacing.sm) {
            let buttonShape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)

            if let roomCode = entry.displayRoomCode, !roomCode.isEmpty {
                Button {
                    dismiss()
                    onOpenRoom(roomCode)
                } label: {
                    HStack(spacing: VAUSpacing.xs) {
                        VAUIcon("location.north.line.fill")
                            .font(VAUType.subheadline)
                        Text(L10n.string("schedule.directions", language: language))
                            .vauTextStyle(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .foregroundStyle(palette.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(palette.accentCopper, in: buttonShape)
                }
                .buttonStyle(.obsidianPressable)
            }

            if let lmsID = entry.effectiveLMSCourseID {
                Button {
                    dismiss()
                    onOpenLMS(lmsID)
                } label: {
                    HStack(spacing: VAUSpacing.xs) {
                        VAUIcon(AppRoute.webPortal(.lms(courseID: lmsID)).navigationSymbol)
                            .font(VAUType.subheadline)
                        Text(L10n.string("schedule.open_lms", language: language))
                            .vauTextStyle(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .foregroundStyle(palette.accentBlue)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(palette.subtleBlueFill, in: buttonShape)
                    .overlay {
                        buttonShape.strokeBorder(
                            palette.accentBlue.opacity(0.26),
                            lineWidth: VAURadius.hairline
                        )
                    }
                }
                .buttonStyle(.obsidianPressable)
            } else {
                Text(L10n.string("schedule.lms_missing_course", language: language))
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.tertiaryInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func detailRow(icon: String, label: String, value: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.sm) {
            VAUIcon(icon)
                .font(VAUType.subheadline)
                .foregroundStyle(palette.secondaryInk)
                .frame(width: 22)

            Text(label)
                .vauTextStyle(.subheadline)
                .foregroundStyle(palette.primaryInk)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: VAUSpacing.xs)

            if let value, !value.isEmpty {
                Text(value)
                    .vauTextStyle(.code)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(VAUSpacing.md)
    }

    private var periodLabel: String {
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

    private func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language == .vi ? "vi_VN" : "en_US")
        formatter.dateFormat = language == .vi ? "EEEE, dd/MM/yyyy" : "EEEE, MMM d, yyyy"
        return formatter.string(from: date).capitalized
    }
}
