import SwiftUI
import VAUCore
import VAUDesignSystem
#if os(iOS) && canImport(QuickLook)
import QuickLook
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Reusable Bell Trigger Button

struct LMSReminderBellButton: View {
    @Environment(\.vauPalette) private var palette

    let config: LMSDeadlineReminderConfig
    let language: AppLanguage
    let compact: Bool
    let action: () -> Void

    init(
        config: LMSDeadlineReminderConfig,
        language: AppLanguage,
        compact: Bool = true,
        action: @escaping () -> Void
    ) {
        self.config = config
        self.language = language
        self.compact = compact
        self.action = action
    }

    private var isArmed: Bool { !config.isEmpty }

    private var summaryLabel: String? {
        guard isArmed else { return nil }
        if config.totalCount > 1 {
            return "\(config.totalCount)"
        }
        if let firstLead = config.leadMinutesList.first {
            return LMSReminderFormatter.formatCompactLead(minutes: firstLead, language: language)
        }
        return language == .vi ? "Giờ" : "Set"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: isArmed ? "bell.badge.fill" : "bell")
                    .font(compact ? .caption.weight(.semibold) : .footnote.weight(.semibold))
                if let label = summaryLabel {
                    Text(label)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                } else if !compact {
                    Text(language == .vi ? "Nhắc nộp" : "Remind")
                        .vauTextStyle(.footnoteMedium)
                }
            }
            .foregroundStyle(isArmed ? palette.accentBlue : palette.secondaryInk)
            .padding(.horizontal, isArmed || !compact ? 9 : 8)
            .padding(.vertical, compact ? 6 : 7)
            .background(
                isArmed ? palette.subtleBlueFill : palette.elevatedSurface,
                in: Capsule()
            )
            .overlay {
                if isArmed {
                    Capsule().strokeBorder(palette.accentBlue.opacity(0.32), lineWidth: VAURadius.hairline)
                }
            }
        }
        .buttonStyle(.obsidianPressable)
        .accessibilityLabel(L10n.string("lms.reminder_title", language: language))
    }
}

// MARK: - Per-Deadline Notification Reminder Sheet

struct LMSDeadlineReminderSheet: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let item: LMSDeadlineItem
    let feed: LMSFeed
    let language: AppLanguage
    let onSaved: ((String) -> Void)?

    @State private var config: LMSDeadlineReminderConfig
    @State private var customMode: CustomMode = .offset
    @State private var customDays = 0
    @State private var customHours = 2
    @State private var customMinutes = 0
    @State private var customDate: Date
    @State private var isSaving = false
    @State private var hapticTick = 0

    private enum CustomMode: String, CaseIterable {
        case offset
        case exactTime

        func title(_ language: AppLanguage) -> String {
            switch self {
            case .offset: language == .en ? "Before due" : "Trước hạn"
            case .exactTime: language == .en ? "Exact time" : "Chọn ngày giờ"
            }
        }
    }

    init(
        item: LMSDeadlineItem,
        feed: LMSFeed,
        language: AppLanguage,
        onSaved: ((String) -> Void)? = nil
    ) {
        self.item = item
        self.feed = feed
        self.language = language
        self.onSaved = onSaved
        let existing = feed.reminderConfig(for: item.id)
        self._config = State(initialValue: existing)
        let defaultCustom = max(
            Date().addingTimeInterval(600),
            item.dueDate.addingTimeInterval(-3600 * 3)
        )
        self._customDate = State(initialValue: defaultCustom)
    }

    private var isVI: Bool { language == .vi }
    private var now: Date { Date() }

    private var customOffsetTotalMinutes: Int {
        customDays * 1440 + customHours * 60 + customMinutes
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                deadlineHeaderCard
                presetsCard
                customReminderCard
                if !config.isEmpty {
                    armedRemindersCard
                }
                actionButtons
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(L10n.string("lms.reminder_title", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.string("common.close", language: language)) { dismiss() }
            }
        }
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
    }

    private var deadlineHeaderCard: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: item.kind.symbolName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.accentBlue)
                    Text(item.courseName.isEmpty ? item.kind.label(language: language) : item.courseName)
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.accentBlue)
                        .lineLimit(1)
                }

                Text(item.title)
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)

                HStack(spacing: 8) {
                    Label(
                        (isVI ? "Hạn nộp: " : "Due: ") + item.dueDate.formatted(date: .abbreviated, time: .shortened),
                        systemImage: "clock"
                    )
                    .vauTextStyle(.footnote)
                    .foregroundStyle(item.isOverdue(at: now) ? palette.danger : palette.secondaryInk)

                    Spacer(minLength: 0)

                    Text(item.countdownLabel(at: now, language: language))
                        .vauTextStyle(.code)
                        .foregroundStyle(item.isOverdue(at: now) ? palette.danger : palette.accentCopper)
                }
            }
        }
    }

    private var presetsCard: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                Text(isVI ? "Nhắc nhanh trước hạn nộp" : "Quick Presets")
                    .vauTextStyle(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(palette.primaryInk)

                Text(
                    isVI
                        ? "Có thể bật nhiều mốc cùng lúc (ví dụ 1 ngày và 30 phút trước hạn)."
                        : "Select one or multiple reminders before the due date."
                )
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 100), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(LMSReminderPreset.allCases) { preset in
                        let selected = config.leadMinutesList.contains(preset.minutes)
                        let fireDate = item.dueDate.addingTimeInterval(-TimeInterval(preset.minutes * 60))
                        let isPast = fireDate <= now

                        Button {
                            guard !isPast else { return }
                            hapticTick += 1
                            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                                config.toggleLeadMinutes(preset.minutes)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: selected ? "checkmark.circle.fill" : "bell")
                                    .font(.caption.weight(.semibold))
                                Text(preset.label(language: language))
                                    .vauTextStyle(.footnoteMedium)
                                    .lineLimit(1)
                            }
                            .foregroundStyle(
                                isPast
                                    ? palette.tertiaryInk
                                    : (selected ? palette.onAccent : palette.primaryInk)
                            )
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 8)
                            .background(
                                selected ? palette.accentBlue : palette.elevatedSurface,
                                in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                            )
                            .opacity(isPast ? 0.48 : 1)
                        }
                        .buttonStyle(.obsidianPressable)
                        .disabled(isPast)
                    }
                }
            }
        }
    }

    private var customReminderCard: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack {
                    Text(L10n.string("lms.reminder_custom", language: language))
                        .vauTextStyle(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(palette.primaryInk)
                    Spacer()
                }

                FlightSelector(CustomMode.allCases, value: $customMode) { mode in
                    mode.title(language)
                }

                if customMode == .offset {
                    HStack(spacing: VAUSpacing.xs) {
                        offsetStepper(
                            title: isVI ? "Ngày" : "Days",
                            value: $customDays,
                            range: 0...14
                        )
                        offsetStepper(
                            title: isVI ? "Giờ" : "Hours",
                            value: $customHours,
                            range: 0...23
                        )
                        offsetStepper(
                            title: isVI ? "Phút" : "Min",
                            value: $customMinutes,
                            range: 0...55,
                            step: 5
                        )
                    }

                    let total = customOffsetTotalMinutes
                    let fireDate = item.dueDate.addingTimeInterval(-TimeInterval(total * 60))
                    let canAdd = total > 0 && fireDate > now

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                total > 0
                                    ? (isVI ? "Trước hạn \(LMSReminderFormatter.formatLead(minutes: total, language: language))"
                                        : "\(LMSReminderFormatter.formatLead(minutes: total, language: language)) before due")
                                    : (isVI ? "Chọn thời lượng lớn hơn 0" : "Pick a duration > 0")
                            )
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(canAdd ? palette.primaryInk : palette.tertiaryInk)

                            if total > 0 {
                                Text(
                                    canAdd
                                        ? fireDate.formatted(date: .abbreviated, time: .shortened)
                                        : (isVI ? "Mốc nhắc này đã qua" : "This alert time is in the past")
                                )
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(canAdd ? palette.secondaryInk : palette.danger)
                            }
                        }
                        Spacer()
                        Button {
                            guard canAdd else { return }
                            hapticTick += 1
                            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                                config.addLeadMinutes(total)
                            }
                        } label: {
                            Label(isVI ? "Thêm" : "Add", systemImage: "plus")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.accentBlue)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(palette.subtleBlueFill, in: Capsule())
                        }
                        .buttonStyle(.obsidianPressable)
                        .disabled(!canAdd)
                    }
                } else {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        DatePicker(
                            isVI ? "Thời điểm nhắc" : "Alert time",
                            selection: $customDate,
                            in: Date().addingTimeInterval(60)...,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .vauTextStyle(.callout)
                        .tint(palette.accentBlue)

                        Button {
                            guard customDate > now else { return }
                            hapticTick += 1
                            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                                config.addCustomFireDate(customDate)
                            }
                        } label: {
                            Label(isVI ? "Thêm mốc giờ này" : "Add Custom Time", systemImage: "plus.circle.fill")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.accentBlue)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(palette.subtleBlueFill, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                        }
                        .buttonStyle(.obsidianPressable)
                    }
                }
            }
        }
    }

    private func offsetStepper(title: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int = 1) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .vauTextStyle(.timestamp)
                .foregroundStyle(palette.secondaryInk)
            HStack(spacing: 6) {
                Button {
                    if value.wrappedValue - step >= range.lowerBound {
                        value.wrappedValue -= step
                    }
                } label: {
                    Image(systemName: "minus")
                        .font(.caption.weight(.bold))
                        .frame(width: 24, height: 24)
                        .background(palette.surface, in: Circle())
                }
                .buttonStyle(.plain)

                Text("\(value.wrappedValue)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.primaryInk)
                    .frame(minWidth: 22)

                Button {
                    if value.wrappedValue + step <= range.upperBound {
                        value.wrappedValue += step
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.caption.weight(.bold))
                        .frame(width: 24, height: 24)
                        .background(palette.surface, in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
    }

    private var armedRemindersCard: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                Text(
                    isVI
                        ? "Các mốc đã bật (\(config.totalCount))"
                        : "Scheduled Alerts (\(config.totalCount))"
                )
                .vauTextStyle(.footnoteMedium)
                .foregroundStyle(palette.accentBlue)

                ForEach(config.leadMinutesList, id: \.self) { mins in
                    let fire = item.dueDate.addingTimeInterval(-TimeInterval(mins * 60))
                    HStack {
                        Image(systemName: "bell.fill")
                            .font(.caption)
                            .foregroundStyle(palette.accentBlue)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(
                                isVI
                                    ? "Trước hạn \(LMSReminderFormatter.formatLead(minutes: mins, language: language))"
                                    : "\(LMSReminderFormatter.formatLead(minutes: mins, language: language)) before due"
                            )
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.primaryInk)
                            Text(fire.formatted(date: .abbreviated, time: .shortened))
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(fire > now ? palette.secondaryInk : palette.danger)
                        }
                        Spacer()
                        Button {
                            hapticTick += 1
                            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                                config.removeLeadMinutes(mins)
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(palette.tertiaryInk)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }

                ForEach(config.customFireDates, id: \.self) { date in
                    HStack {
                        Image(systemName: "alarm.fill")
                            .font(.caption)
                            .foregroundStyle(palette.accentCopper)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(isVI ? "Mốc giờ tùy chỉnh" : "Custom Alert")
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.primaryInk)
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                .vauTextStyle(.timestamp)
                                .foregroundStyle(date > now ? palette.secondaryInk : palette.danger)
                        }
                        Spacer()
                        Button {
                            hapticTick += 1
                            withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                                config.removeCustomFireDate(date)
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(palette.tertiaryInk)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var actionButtons: some View {
        HStack(spacing: VAUSpacing.xs) {
            if !config.isEmpty {
                Button {
                    hapticTick += 1
                    config = LMSDeadlineReminderConfig()
                    Task { await saveAndDismiss() }
                } label: {
                    Text(L10n.string("lms.reminder_clear", language: language))
                        .vauTextStyle(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(palette.danger)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                }
                .buttonStyle(.obsidianPressable)
                .disabled(isSaving)
            }

            Button {
                hapticTick += 1
                Task { await saveAndDismiss() }
            } label: {
                HStack(spacing: 6) {
                    if isSaving { ProgressView().controlSize(.small).tint(palette.onAccent) }
                    Text(isVI ? "Lưu thông báo" : "Save Alerts")
                        .vauTextStyle(.subheadline)
                        .fontWeight(.semibold)
                }
                .foregroundStyle(palette.onAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(palette.accentBlue, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
            }
            .buttonStyle(.obsidianPressable)
            .disabled(isSaving)
        }
    }

    private func saveAndDismiss() async {
        isSaving = true
        defer { isSaving = false }
        await feed.updateReminderConfig(config.isEmpty ? nil : config, for: item.id)
        let msg: String
        if config.isEmpty {
            msg = isVI ? "Đã tắt thông báo hạn nộp" : "Deadline reminders turned off"
        } else {
            msg = isVI
                ? "Đã bật \(config.totalCount) mốc thông báo cho bài này"
                : "Scheduled \(config.totalCount) reminder(s)"
        }
        onSaved?(msg)
        dismiss()
    }
}

// MARK: - Universal In-App File Preview (QuickLook on iOS + Native Fallback on macOS)

#if os(iOS) && canImport(QuickLook)
struct LMSQuickLookPreview: UIViewControllerRepresentable {
    let fileURL: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(fileURL: fileURL)
    }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {
        if context.coordinator.fileURL != fileURL {
            context.coordinator.fileURL = fileURL
            uiViewController.reloadData()
        }
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var fileURL: URL
        init(fileURL: URL) { self.fileURL = fileURL }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
            fileURL as NSURL
        }
    }
}
#else
struct LMSQuickLookPreview: View {
    @Environment(\.vauPalette) private var palette
    let fileURL: URL

    var body: some View {
        let ext = fileURL.pathExtension.lowercased()
        if ["png", "jpg", "jpeg", "gif", "webp", "heic"].contains(ext),
           let data = try? Data(contentsOf: fileURL),
           let nsImg = NSImage(data: data)
        {
            ScrollView([.horizontal, .vertical]) {
                Image(nsImage: nsImg)
                    .resizable()
                    .scaledToFit()
                    .padding()
            }
        } else if ["txt", "md", "json", "csv", "c", "cpp", "h", "py", "swift", "js", "ts", "html", "xml", "sql"].contains(ext),
                  let text = try? String(contentsOf: fileURL, encoding: .utf8)
        {
            ScrollView {
                Text(text)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(palette.primaryInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .textSelection(.enabled)
            }
        } else {
            VStack(spacing: VAUSpacing.md) {
                Image(systemName: "doc.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(palette.accentBlue)
                Text(fileURL.lastPathComponent)
                    .vauTextStyle(.headline)
                    .foregroundStyle(palette.primaryInk)
                    .multilineTextAlignment(.center)
                ShareLink(item: fileURL) {
                    Label("Mở hoặc chia sẻ tệp", systemImage: "square.and.arrow.up")
                        .vauTextStyle(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(palette.accentBlue, in: Capsule())
                }
            }
            .padding(VAUSpacing.xl)
        }
    }
}
#endif
