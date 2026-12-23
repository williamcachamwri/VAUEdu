import SwiftUI
import VAUDesignSystem

/// Each pictogram uses the same 32-point plate, blue ink and a single contrasting detail.
struct UtilityMark: View {
    @Environment(\.vauPalette) private var palette
    let item: UtilitiesGridView.UtilityItem

    var body: some View {
        if let mark = Mark(rawValue: item.id), UtilitiesGridView.defaultItems.contains(item) {
            let ink = palette.accentBlue
            let detail = palette.primaryInk
            let paper = palette.surface
            Canvas { context, size in
                let scale = min(size.width, size.height) / 32
                context.scaleBy(x: scale, y: scale)
                func line(_ points: [CGPoint], _ color: Color, _ width: CGFloat = 2.3) {
                    var path = Path()
                    path.addLines(points)
                    context.stroke(path, with: .color(color),
                                   style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                }
                func polygon(_ points: [CGPoint], _ color: Color) {
                    var path = Path()
                    path.addLines(points)
                    path.closeSubpath()
                    context.fill(path, with: .color(color))
                }
                func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: Color) {
                    context.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r),
                                 with: .color(color))
                }

                switch mark {
                case .grades:
                    box(3, 18, 7, 11, 1.8, ink)
                    box(12.5, 11, 7, 18, 1.8, ink)
                    box(22, 4, 7, 25, 1.8, detail)
                case .attendance:
                    for x: CGFloat in [1, -1] {
                        for y: CGFloat in [1, -1] {
                            line([.init(x: 16 + 6*x, y: 16 + 12*y), .init(x: 16 + 12*x, y: 16 + 12*y),
                                  .init(x: 16 + 12*x, y: 16 + 6*y)], ink, 2.8)
                        }
                    }
                    line([.init(x: 9, y: 16), .init(x: 14, y: 21), .init(x: 23, y: 11)], detail, 3.3)
                case .tuition:
                    box(1, 6, 30, 21, 4, ink)
                    box(1, 11, 30, 3, 0, paper)
                    box(5, 19, 8, 4, 1, paper)
                    box(22, 20, 5, 2, 1, paper)
                case .map:
                    polygon([.init(x: 2, y: 9), .init(x: 10, y: 5), .init(x: 10, y: 25), .init(x: 2, y: 29)], ink)
                    polygon([.init(x: 12, y: 5), .init(x: 20, y: 9), .init(x: 20, y: 29), .init(x: 12, y: 25)], ink.opacity(0.70))
                    polygon([.init(x: 22, y: 9), .init(x: 30, y: 5), .init(x: 30, y: 25), .init(x: 22, y: 29)], ink)
                    var pin = Path()
                    pin.move(to: .init(x: 22, y: 19))
                    pin.addCurve(to: .init(x: 15, y: 9), control1: .init(x: 20, y: 17), control2: .init(x: 15, y: 13))
                    pin.addArc(center: .init(x: 22, y: 9), radius: 7, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                    pin.addCurve(to: .init(x: 22, y: 19), control1: .init(x: 29, y: 13), control2: .init(x: 24, y: 17))
                    context.stroke(pin, with: .color(paper), lineWidth: 3)
                    context.fill(pin, with: .color(detail))
                    box(19.5, 6.5, 5, 5, 2.5, paper)
                case .library:
                    box(2, 6, 6, 22, 1.5, ink)
                    box(10, 3, 7, 25, 1.5, ink)
                    box(10, 8, 7, 2, 0, paper)
                    box(10, 23, 7, 2, 0, paper)
                    context.translateBy(x: 18, y: 8)
                    context.rotate(by: .degrees(-14))
                    box(0, 0, 7, 21, 1.5, detail)
                    box(0, 4, 7, 2, 0, paper)
                case .news:
                    box(6, 4, 24, 24, 3, ink)
                    box(1.5, 10, 3, 16, 1.5, detail)
                    box(10, 8, 16, 3, 0.8, paper)
                    box(10, 14, 7, 9, 1, paper)
                    for y: CGFloat in [14, 17.5, 21] { box(19, y, 7, 2, 0.6, paper) }
                case .training:
                    polygon([.init(x: 10, y: 18), .init(x: 22, y: 18), .init(x: 24, y: 31),
                             .init(x: 16, y: 27), .init(x: 8, y: 31)], detail)
                    box(4, 0, 24, 24, 12, paper)
                    box(6, 2, 20, 20, 10, ink)
                    let points = (0..<10).map { i -> CGPoint in
                        let angle = CGFloat(i) * .pi / 5 - .pi / 2
                        let radius: CGFloat = i.isMultiple(of: 2) ? 6.6 : 3.2
                        return CGPoint(x: 16 + radius * cos(angle), y: 12 + radius * sin(angle))
                    }
                    polygon(points, paper)
                case .portals:
                    polygon([.init(x: 0, y: 12), .init(x: 16, y: 4), .init(x: 32, y: 12), .init(x: 16, y: 20)], ink)
                    var cap = Path()
                    cap.move(to: .init(x: 7, y: 18))
                    cap.addLines([.init(x: 16, y: 22.5), .init(x: 25, y: 18), .init(x: 25, y: 24)])
                    cap.addQuadCurve(to: .init(x: 7, y: 24), control: .init(x: 16, y: 31))
                    context.fill(cap, with: .color(ink))
                    line([.init(x: 3, y: 17), .init(x: 3, y: 24)], detail)
                    box(1, 22, 4, 5, 2, detail)
                }
            }
        } else {
            Image(systemName: item.systemImage)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(item.accentTone.foreground(in: palette))
        }
    }

    private enum Mark: String, Sendable {
        case grades, attendance, tuition, library, news, portals
        case map = "campus-map"
        case training = "training-days"
    }
}
