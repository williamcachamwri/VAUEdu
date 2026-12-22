import SwiftUI
import VAUCore
import VAUDesignSystem

public struct AttendanceComplaintSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    private let record: AttendanceSessionRecord
    @Bindable private var store: AttendanceStore
    private let language: AppLanguage

    @State private var draftContent: String = ""
    @State private var successPulse = 0
    @State private var errorPulse = 0

    public init(
        record: AttendanceSessionRecord,
        store: AttendanceStore,
        language: AppLanguage = .vi
    ) {
        self.record = record
        self._store = Bindable(store)
        self.language = language
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                    sessionSummaryCard
                    auditTrailSection
                    if let complaint = activeRecord.complaint {
                        existingComplaintCard(complaint)
                    }
                    composerCard
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, VAUSpacing.md)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(L10n.string("attendance.complaint_title", language: language))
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
        .vauSensoryFeedback(trigger: successPulse, style: .success)
        .vauSensoryFeedback(trigger: errorPulse, style: .error)
        .task(id: record.id) {
            store.resetComplaintState()
            _ = await store.fetchAttendanceRecordHistory(recordID: record.id)
        }
    }

    private var activeRecord: AttendanceSessionRecord {
        store.record(withID: record.id) ?? record
    }

    private var trimmedLength: Int {
        draftContent.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    private var isOverLimit: Bool {
        trimmedLength > AttendanceComplaint.maxContentLength
    }

    private var isSubmitting: Bool {
        if case .submitting = store.complaintSubmissionState {
            return true
        }
        return false
    }

    private var canSubmit: Bool {
        trimmedLength > 0 && !isOverLimit && !isSubmitting
    }

    private var sessionSummaryCard: some View {
        let item = activeRecord
        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card, elevated: true) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(alignment: .top, spacing: VAUSpacing.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.subjectName)
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(item.courseSectionCode)
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.tertiaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    statusPill(for: item.status)
                }

                ObsidianDivider()

                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    metadataRow(
                        systemImage: "calendar",
                        text: formattedSessionDate(item)
                    )

                    if let room = item.roomCode, !room.isEmpty {
                        metadataRow(
                            systemImage: "mappin.and.ellipse",
                            text: L10n.string(
                                "schedule.room",
                                language: language,
                                arguments: ["room": room]
                            )
                        )
                    }

                    if let lecturer = item.lecturerName, !lecturer.isEmpty {
                        metadataRow(
                            systemImage: "person",
                            text: lecturer
                        )
                    }

                    if let note = item.note, !note.isEmpty {
                        metadataRow(
                            systemImage: "note.text",
                            text: note
                        )
                    }
                }
            }
        }
    }

    private var auditTrailSection: some View {
        let entries = store.auditLog(for: activeRecord)
        return VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(L10n.string("attendance.audit_trail", language: language))

            if store.isLoadingAuditLog && entries.isEmpty {
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        VAUSkeletonBlock(width: 140, height: 14)
                        VAUSkeletonBlock(height: 14)
                    }
                }
            } else if entries.isEmpty {
                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.control) {
                    Text(
                        language == .en
                            ? "No status changes recorded yet."
                            : "Chưa có lịch sử cập nhật điểm danh."
                    )
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                }
            } else {
                ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                    VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 {
                                ObsidianDivider()
                            }
                            auditEntryRow(entry)
                        }
                    }
                }
            }
        }
    }

    private func auditEntryRow(_ entry: AttendanceAuditEntry) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.xs) {
                Text(entry.actorName)
                    .vauTextStyle(.subheadline)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: VAUSpacing.xs)

                Text(entry.timestamp.formatted(date: .abbreviated, time: .shortened))
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(palette.tertiaryInk)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: VAUSpacing.xs) {
                    if let previous = entry.previousStatus {
                        statusPill(for: previous)
                        Image(systemName: "arrow.right")
                            .font(VAUType.footnote)
                            .foregroundStyle(palette.tertiaryInk)
                            .accessibilityHidden(true)
                    }
                    statusPill(for: entry.newStatus)
                }
            }

            if let note = entry.note, !note.isEmpty {
                Text(note)
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)
            }
        }
    }

    private func existingComplaintCard(_ complaint: AttendanceComplaint) -> some View {
        let tone: StatusPillTone = switch complaint.status {
        case .pending: .warning
        case .approved: .success
        case .rejected: .danger
        }
        let statusLabel: String = switch complaint.status {
        case .pending: language == .en ? "Pending" : "Đang xử lý"
        case .approved: language == .en ? "Approved" : "Đã chấp nhận"
        case .rejected: language == .en ? "Rejected" : "Từ chối"
        }

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                HStack {
                    Text(L10n.string("attendance.complaint_title", language: language))
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.secondaryInk)

                    Spacer(minLength: VAUSpacing.xs)

                    StatusPill(statusLabel, tone: tone, compact: true)
                }

                Text(complaint.content)
                    .vauTextStyle(.callout)
                    .foregroundStyle(palette.primaryInk)

                Text(complaint.submittedAt.formatted(date: .abbreviated, time: .shortened))
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(palette.tertiaryInk)

                if let resolution = complaint.resolutionNote, !resolution.isEmpty {
                    ObsidianDivider()
                    Text(resolution)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }
            }
        }
    }

    private var composerCard: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack {
                    Text(L10n.string("attendance.complaint_action", language: language))
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Spacer(minLength: VAUSpacing.xs)

                    Text("\(trimmedLength)/\(AttendanceComplaint.maxContentLength)")
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(isOverLimit ? palette.danger : palette.secondaryInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                ZStack(alignment: .topLeading) {
                    if draftContent.isEmpty {
                        Text(L10n.string("attendance.complaint_placeholder", language: language))
                            .vauTextStyle(.callout)
                            .foregroundStyle(palette.tertiaryInk)
                            .padding(.horizontal, VAUSpacing.xs)
                            .padding(.vertical, VAUSpacing.sm)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $draftContent)
                        .vauTextStyle(.callout)
                        .foregroundStyle(palette.primaryInk)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 112)
                        .padding(VAUSpacing.xxs)
                }
                .background(
                    palette.elevatedSurface,
                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        .strokeBorder(
                            isOverLimit ? palette.danger : palette.hairline,
                            lineWidth: VAURadius.hairline
                        )
                }

                submissionStatusBanner

                Button {
                    Task {
                        let submitted = await store.submitAttendanceComplaint(
                            recordID: record.id,
                            content: draftContent,
                            language: language
                        )
                        if submitted {
                            draftContent = ""
                            successPulse += 1
                        } else {
                            errorPulse += 1
                        }
                    }
                } label: {
                    HStack(spacing: VAUSpacing.xs) {
                        if isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "paperplane.fill")
                                .font(VAUType.footnoteMedium)
                        }
                        Text(L10n.string("attendance.complaint_submit", language: language))
                            .vauTextStyle(.bodyMedium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .foregroundStyle(canSubmit ? palette.warmIvory : palette.tertiaryInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, VAUSpacing.sm)
                    .background(
                        canSubmit ? palette.accentBlue : palette.elevatedSurface,
                        in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                    )
                }
                .buttonStyle(.obsidianPressable)
                .disabled(!canSubmit)
            }
        }
    }

    @ViewBuilder
    private var submissionStatusBanner: some View {
        switch store.complaintSubmissionState {
        case .idle, .submitting:
            EmptyView()
        case .submitted:
            HStack(spacing: VAUSpacing.xs) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(palette.success)
                Text(L10n.string("attendance.complaint_submitted", language: language))
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.success)
            }
        case let .failed(message):
            HStack(spacing: VAUSpacing.xs) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(palette.danger)
                Text(message)
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.danger)
            }
        }
    }

    private func metadataRow(systemImage: String, text: String) -> some View {
        HStack(spacing: VAUSpacing.xs) {
            Image(systemName: systemImage)
                .font(VAUType.footnote)
                .foregroundStyle(palette.secondaryInk)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(text)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
        }
    }

    private func formattedSessionDate(_ record: AttendanceSessionRecord) -> String {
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

    private func statusPill(for status: AttendanceStatus) -> some View {
        let config = Self.statusPresentation(for: status, language: language)
        return StatusPill(config.title, tone: config.tone, systemImage: config.icon, compact: true)
    }

    static func statusPresentation(
        for status: AttendanceStatus,
        language: AppLanguage
    ) -> (title: String, tone: StatusPillTone, icon: String) {
        switch status {
        case .present:
            return (L10n.string("attendance.present", language: language), .success, "checkmark.circle.fill")
        case .late:
            let minutes = status.lateMinutes ?? 1
            let title = L10n.string(
                "attendance.late_minutes",
                language: language,
                arguments: ["minutes": "\(minutes)"]
            )
            return (title, .warning, "clock.fill")
        case .excused:
            return (L10n.string("attendance.excused", language: language), .blue, "doc.text.fill")
        case .absent:
            return (L10n.string("attendance.absent", language: language), .danger, "xmark.circle.fill")
        case .unmarked:
            return (L10n.string("attendance.unmarked", language: language), .neutral, "minus.circle")
        }
    }
}
