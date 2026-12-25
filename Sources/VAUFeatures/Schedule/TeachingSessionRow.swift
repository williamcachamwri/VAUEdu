import SwiftUI
import VAUCore
import VAUDesignSystem

/// Shared by registration sheets and the semester schedule.
struct TeachingSessionRow: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let day: Int?
    let start: Int?
    let end: Int?
    let dates: String
    let kind: ScheduleVisualKind
    let room: String?
    let language: AppLanguage
    let onFocusRoom: (String) -> Void
    var lecturer: String?
    var location: String?
    var examTime: String?
    var description: String?
    var cancelled = false

    private var isVI: Bool { language == .vi }
    private var tint: Color {
        if cancelled { return palette.danger }
        switch kind {
        case .theory: return palette.accentBlue
        case .practice: return palette.success
        case .online: return palette.accentCopper
        case .exam: return palette.warning
        case .other: return palette.secondaryInk
        }
    }

    private var heading: String {
        var parts: [String] = []
        if let day, (2...8).contains(day) {
            let names = ["Thứ Hai", "Thứ Ba", "Thứ Tư", "Thứ Năm", "Thứ Sáu", "Thứ Bảy", "Chủ nhật"]
            parts.append(isVI ? names[day - 2] : CourseScheduleConflict.dayLabel(day, language: language))
        }
        if let examTime, !examTime.isEmpty {
            parts.append(examTime)
        } else if let start, start > 0 {
            let range = (end ?? start) > start ? "\(start)–\(end ?? start)" : "\(start)"
            parts.append(isVI ? "Tiết \(range)" : "Periods \(range)")
        }
        return parts.isEmpty ? kind.label(language: language) : parts.joined(separator: " · ")
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        HStack(alignment: .top, spacing: VAUSpacing.sm) {
            Image(systemName: kind == .online ? "video" : (kind == .exam ? "pencil.and.list.clipboard" : "clock"))
                .font(VAUType.subheadline).foregroundStyle(tint)
                .frame(width: VAUSpacing.lg).padding(.top, 2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                layout {
                    Text(heading).font(VAUType.bodyMedium).foregroundStyle(palette.primaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    if let room, !room.isEmpty {
                        if kind == .online || room.localizedCaseInsensitiveContains("online") {
                            Text(room).font(VAUType.code).foregroundStyle(tint)
                        } else {
                            Button { onFocusRoom(room) } label: {
                                Label(room, systemImage: "mappin").font(VAUType.footnoteMedium)
                                    .foregroundStyle(palette.accentBlue)
                                    .padding(.vertical, VAUSpacing.sm).contentShape(Rectangle())
                            }
                            .buttonStyle(.obsidianPressable)
                            .padding(.vertical, -VAUSpacing.sm)
                            .accessibilityHint(isVI ? "Xem phòng trên bản đồ" : "Locate room on map")
                        }
                    }
                }
                if !dates.isEmpty { Text(dates).font(VAUType.timestamp) }
                let label = description ?? kind.label(language: language)
                Text(cancelled ? label + (isVI ? " · Đã hủy" : " · Cancelled") : label)
                    .font(VAUType.footnoteMedium).foregroundStyle(tint)
                if let location, !location.isEmpty { Text(location) }
                if let lecturer, !lecturer.isEmpty { Label(lecturer, systemImage: "person") }
            }
            .font(VAUType.footnote)
            .foregroundStyle(palette.secondaryInk)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, VAUSpacing.sm)
    }
}

extension SVScheduleSlot {
    var teachingKind: ScheduleVisualKind {
        if [room, building, sessionType].compactMap({ $0 }).contains(where: {
            $0.localizedCaseInsensitiveContains("online") || $0.localizedCaseInsensitiveContains("trực tuyến")
        }) { return .online }
        return sessionType.lowercased() == "th" || sessionType.localizedCaseInsensitiveContains("thực hành")
            || sessionType.localizedCaseInsensitiveContains("practice") ? .practice : .theory
    }

    var teachingLocation: String? {
        guard teachingKind != .online else { return nil }
        let name = building?.replacingOccurrences(of: "CH_", with: "")
        return [name, campus].compactMap { $0 }.filter { !$0.isEmpty && $0 != "Học viện Hàng không Việt Nam" }
            .joined(separator: " · ")
    }

    var teachingDate: String {
        let parts = (startDate ?? "").split(separator: "/")
        return parts.count == 3 ? parts.reversed().joined(separator: "-") : startDate ?? ""
    }
}
