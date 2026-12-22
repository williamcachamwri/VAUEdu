import SwiftUI
import VAUDesignSystem

/// A side elevation drawn in a 320 × 96 coordinate system.
struct Airliner: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 320, size.height / 96)
            context.translateBy(x: (size.width - 320 * scale) / 2, y: (size.height - 96 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            let blue = Color(red: 0.018, green: 0.27, blue: 0.75)
            let navy = Color(red: 0.038, green: 0.10, blue: 0.24)
            let aluminum = Color(red: 0.62, green: 0.72, blue: 0.85)
            func panel(_ color: Color, _ points: [CGPoint]) {
                var path = Path()
                path.addLines(points)
                path.closeSubpath()
                context.fill(path, with: .color(color))
            }
            // Far wing, swept fin and two diagonal bands of the livery.
            panel(aluminum, [.init(x: 141,y: 50), .init(x: 94,y: 27), .init(x: 104,y: 26), .init(x: 188,y: 49)])
            panel(blue, [.init(x: 24,y: 48), .init(x: 8,y: 4), .init(x: 23,y: 4), .init(x: 70,y: 48)])
            panel(.cyan, [.init(x: 16,y: 27), .init(x: 33,y: 13), .init(x: 40,y: 20), .init(x: 20,y: 37)])
            panel(.white, [.init(x: 21,y: 39), .init(x: 42,y: 22), .init(x: 45,y: 25), .init(x: 23,y: 45)])
            let hull = Path { p in
                p.move(to: CGPoint(x: 3, y: 45))
                p.addQuadCurve(to: CGPoint(x: 71, y: 39), control: CGPoint(x: 38,y: 39))
                p.addLine(to: CGPoint(x: 265,y: 39))
                p.addCurve(to: CGPoint(x: 308,y: 53), control1: CGPoint(x: 295,y: 39), control2: CGPoint(x: 294,y: 47))
                p.addCurve(to: CGPoint(x: 277,y: 71), control1: CGPoint(x: 330,y: 62), control2: CGPoint(x: 300,y: 71))
                p.addLine(to: CGPoint(x: 82,y: 71))
                p.addQuadCurve(to: CGPoint(x: 3,y: 45), control: CGPoint(x: 48,y: 68))
                p.closeSubpath()
            }
            context.fill(hull, with: .linearGradient(Gradient(colors: [.white, .white, aluminum]),
                                                     startPoint: CGPoint(x: 0,y: 38), endPoint: CGPoint(x: 0,y: 72)))
            context.stroke(hull, with: .color(aluminum.opacity(0.65)), lineWidth: 0.8)
            context.drawLayer { layer in
                layer.clip(to: hull)
                layer.fill(Path { p in
                    p.move(to: .zero)
                    p.addLine(to: CGPoint(x: 70,y: 0))
                    p.addQuadCurve(to: CGPoint(x: 297,y: 68), control: CGPoint(x: -25,y: 70))
                    p.addLine(to: CGPoint(x: 0,y: 82))
                }, with: .color(blue))
            }
            panel(navy, [.init(x: 285,y: 45), .init(x: 296,y: 45), .init(x: 305,y: 52), .init(x: 289,y: 51)])
            for index in 0..<37 where ![1, 19, 20, 35].contains(index) {
                let rect = CGRect(x: 63 + CGFloat(index) * 5.9, y: 51, width: 2.8, height: 3.8)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.3), with: .color(navy))
            }
            for x: CGFloat in [69, 176, 269] {
                context.stroke(Path(roundedRect: CGRect(x: x,y: 47,width: 6,height: 14),cornerRadius: 2),
                               with: .color(aluminum), lineWidth: 1)
            }
            panel(navy, [.init(x: 6,y: 49), .init(x: 43,y: 53), .init(x: 18,y: 55), .init(x: 2,y: 54)])
            panel(aluminum, [.init(x: 111,y: 58), .init(x: 180,y: 61), .init(x: 144,y: 71), .init(x: 56,y: 84), .init(x: 50,y: 80)])
            panel(.white, [.init(x: 134,y: 59), .init(x: 180,y: 61), .init(x: 61,y: 81)])
            panel(blue, [.init(x: 56,y: 84), .init(x: 43,y: 74), .init(x: 49,y: 74), .init(x: 63,y: 82)])
            panel(navy, [.init(x: 170,y: 66), .init(x: 208,y: 66), .init(x: 197,y: 81), .init(x: 184,y: 81)])
            context.fill(Path(roundedRect: CGRect(x: 172,y: 70,width: 41,height: 20),cornerRadius: 8),
                         with: .linearGradient(Gradient(colors: [.blue, blue, navy]),
                                               startPoint: CGPoint(x: 0,y: 70), endPoint: CGPoint(x: 0,y: 91)))
            let intake = Path(ellipseIn: CGRect(x: 207,y: 71,width: 8,height: 18))
            context.fill(intake, with: .color(navy))
            context.stroke(intake, with: .color(aluminum), lineWidth: 1.8)
        }
        .aspectRatio(320 / 96, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct DepartureArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false
    let departing: Bool
    var animateEntrance = true

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let offset = departing ? 1.1 : (arrived || !animateEntrance) ? 0.0 : -0.85
            Airliner()
                .frame(width: width * 0.71)
                .shadow(color: Color.blue.opacity(0.13), radius: 9, y: 10)
                .rotationEffect(.degrees(reduceMotion ? -6 : departing ? -16 : (arrived || !animateEntrance) ? -7 : 1))
                .position(x: width * 0.5, y: proxy.size.height * 0.52)
                .offset(x: reduceMotion ? 0 : width * offset, y: reduceMotion ? 0 : -offset * 46)
                .animation(reduceMotion ? nil : .smooth(duration: 0.85), value: arrived)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.68), value: departing)
                .onAppear { arrived = true }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}
