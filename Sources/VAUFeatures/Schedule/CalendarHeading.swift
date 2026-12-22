import SwiftUI
import VAUCore
import VAUDesignSystem

struct CalendarHeading: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let date: Date
    let language: AppLanguage
    let showToday: Bool
    let shift: (Int) -> Void
    let jumpToToday: () -> Void

    var body: some View {
        let locale = Locale(identifier: language == .vi ? "vi_VN" : "en_US")
        let title = date.formatted(.dateTime.month(.wide).year().locale(locale))
        HStack(spacing: 2) {
            Text(title.prefix(1).uppercased() + title.dropFirst())
                .font(.title3.weight(.semibold))
                .foregroundStyle(palette.primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.76)
                .contentTransition(reduceMotion ? .opacity : .numericText())
            Spacer(minLength: 0)
            if showToday {
                Button(L10n.string("schedule.today", language: language), action: jumpToToday)
                    .font(.subheadline.weight(.medium)).foregroundStyle(palette.accentBlue)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(minHeight: 44)
            }
            ForEach([-1, 1], id: \.self) { step in
                Button { shift(step) } label: {
                    Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                        .font(.subheadline.bold()).foregroundStyle(palette.primaryInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(L10n.string(step < 0 ? "schedule.previous" : "schedule.next", language: language))
            }
        }
        .buttonStyle(.plain)
    }
}

struct AgendaHeading: View {
    @Environment(\.vauPalette) private var palette
    let date: Date
    let language: AppLanguage
    let count: Int

    var body: some View {
        let locale = Locale(identifier: language == .vi ? "vi_VN" : "en_US")
        let label = date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(locale))
        HStack {
            Text(label.prefix(1).uppercased() + label.dropFirst())
                .font(.headline).foregroundStyle(palette.primaryInk)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if count > 0 {
                Text(L10n.string(count == 1 ? "schedule.one_session" : "schedule.sessions",
                                 language: language, arguments: ["count": "\(count)"]))
                    .font(.subheadline).foregroundStyle(palette.secondaryInk)
            }
        }
        .padding(.top, 6)
    }
}
