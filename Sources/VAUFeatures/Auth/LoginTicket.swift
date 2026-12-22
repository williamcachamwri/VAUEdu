import SwiftUI
import VAUDesignSystem

struct LoginTicket<Fields: View, Actions: View>: View {
    @Environment(\.vauPalette) private var palette
    let detached: Bool
    @ViewBuilder let fields: () -> Fields
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            fields()
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .background(palette.surface)
                .clipShape(.rect(topLeadingRadius: 25, topTrailingRadius: 25))
                .clipShape(TornPaper(stub: false, fray: detached ? 1 : 0))
                .overlay(alignment: .bottom) {
                    Canvas { c, size in
                        var path = Path()
                        path.move(to: .init(x: 0, y: size.height))
                        path.addLine(to: .init(x: size.width, y: size.height))
                        c.stroke(path, with: .color(palette.primaryInk.opacity(0.32)),
                                 style: .init(lineWidth: 1, dash: [4, 4]))
                    }
                    .frame(height: 1).padding(.horizontal, 13)
                    .opacity(detached ? 0 : 1)
                }
                .zIndex(1)
            actions()
                .padding(20)
                .background(palette.surface)
                .clipShape(.rect(bottomLeadingRadius: 25, bottomTrailingRadius: 25))
                .clipShape(TornPaper(stub: true, fray: detached ? 1 : 0))
                .scaleEffect(x: 1, y: detached ? 0.97 : 1, anchor: .top)
                .rotationEffect(.degrees(detached ? -2.4 : 0), anchor: .topTrailing)
                .offset(y: detached ? 8 : 0)
        }
        .animation(.snappy(duration: detached ? 0.48 : 0.32), value: detached)
    }
}

struct LoginRoute: View {
    @Environment(\.vauPalette) private var palette
    let destination: String
    let departing: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            station("SGN", "Tân Sơn Nhất", .leading)
            GeometryReader { proxy in
                let width = proxy.size.width
                let x = departing ? max(width / 2, width - 18) : width * 0.5
                Path { path in
                    path.move(to: .init(x: 0, y: 22))
                    path.addLine(to: .init(x: width, y: 22))
                }
                .stroke(palette.secondaryInk.opacity(0.65), style: .init(lineWidth: 1.5, lineCap: .round, dash: [0.5, 5]))
                Image(systemName: "airplane")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(palette.primaryInk)
                    .padding(5).background(palette.surface)
                    .position(x: x, y: 22)
            }
            .frame(minWidth: 42, maxWidth: .infinity, minHeight: 44, maxHeight: 44)
            .animation(.smooth(duration: 0.66), value: departing)
            station("VAU", destination, .trailing)
        }
        .padding(.vertical, 5)
    }

    private func station(_ code: String, _ name: String, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(code)
                .font(.system(size: 39, weight: .heavy))
                .tracking(-1.3)
                .foregroundStyle(palette.primaryInk)
                .frame(height: 44)
            Text(name)
                .font(.subheadline)
                .foregroundStyle(palette.secondaryInk)
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .layoutPriority(1)
    }
}

/// Decorative stock marks only. Never encode a user's credentials on the pass.
struct LoginBars: View {
    var body: some View {
        Canvas { context, size in
            let widths: [CGFloat] = [3,1,1,2,2,1,1,3,1,1,4,2,1,1,2,2,1,3,3,1,1,1,2,2,4,1,1,2,2,1,1,2,3,1,1,1,2,2,3]
            let unit = size.width / widths.reduce(0, +)
            var x: CGFloat = 0
            for (index, w) in widths.enumerated() {
                if index.isMultiple(of: 2) {
                    context.fill(Path(CGRect(x: x, y: 0, width: w * unit, height: size.height)), with: .foreground)
                }
                x += w * unit
            }
        }
        .frame(width: 76, height: 39)
        .accessibilityHidden(true)
    }
}
