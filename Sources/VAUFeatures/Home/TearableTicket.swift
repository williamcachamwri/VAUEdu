import SwiftUI
import VAUDesignSystem

/// Progress is signed so the same motion can start at either notch.
nonisolated enum TicketPull {
    static func distance(_ translation: CGSize, width: CGFloat, startsOnLeft: Bool) -> CGFloat {
        guard width.isFinite, width > 0, translation.width.isFinite, translation.height.isFinite else { return 0 }
        let sign: CGFloat = startsOnLeft ? 1 : -1
        let forward = max(0, translation.width * sign)
        return sign * min(1, (forward + max(0, translation.height) * 0.42) / (width * 0.66))
    }

    static func releases(_ value: CGFloat, predicted: CGFloat) -> Bool {
        abs(value) >= 0.72 || (abs(value) >= 0.35 && abs(predicted) >= 0.95 && value.sign == predicted.sign)
    }
}

/// The two halves share one cut. Its fibers are deterministic, avoiding flicker on drag.
nonisolated struct TornPaper: Shape {
    let stub: Bool
    var fray: CGFloat
    var animatableData: CGFloat {
        get { fray }
        set { fray = newValue }
    }

    func path(in r: CGRect) -> Path {
        var path = Path()
        let top = stub ? r.maxY : r.minY
        let cut = stub ? r.minY : r.maxY
        let sign: CGFloat = stub ? 1 : -1
        path.move(to: CGPoint(x: 0, y: top))
        path.addLine(to: CGPoint(x: r.maxX, y: top))
        path.addLine(to: CGPoint(x: r.maxX, y: cut + sign * 9))
        path.addQuadCurve(to: CGPoint(x: r.maxX - 9, y: cut),
                          control: CGPoint(x: r.maxX - 9, y: cut + sign * 9))
        for i in stride(from: Int(r.width) - 10, through: 10, by: -2) {
            let fiber = CGFloat((i * 31 + i * i) % 13) / 7 * fray
            path.addLine(to: CGPoint(x: CGFloat(i), y: cut + sign * fiber))
        }
        path.addLine(to: CGPoint(x: 9, y: cut))
        path.addQuadCurve(to: CGPoint(x: 0, y: cut + sign * 9),
                          control: CGPoint(x: 9, y: cut + sign * 9))
        path.closeSubpath()
        return path
    }
}

struct TearableTicket<Body: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction: Transaction(animation: .smooth(duration: 0.28))) private var pull: CGFloat = 0
    @State private var released: CGFloat = 0
    let code: String
    let flipped: Bool
    let reveal: () -> Void
    @ViewBuilder let ticket: () -> Body

    var body: some View {
        let progress = released == 0 ? pull : released
        let amount = abs(progress)
        let detached = released != 0
        VStack(spacing: 0) {
            ticket()
                .background(PassPrint.paper)
                .clipShape(TornPaper(stub: false, fray: min(1, amount * 4)))
                .clipShape(.rect(topLeadingRadius: 20, topTrailingRadius: 20))
                .overlay(alignment: .bottom) {
                    Perforation(vertical: false).frame(height: 1)
                }
                .rotation3DEffect(.degrees(reduceMotion ? 0 : -2.5 * amount), axis: (1, 0, 0), anchor: .top)
            GeometryReader { proxy in
                let width = proxy.size.width
                let direction: CGFloat = progress >= 0 ? 1 : -1
                let hinge = UnitPoint(x: progress >= 0 ? amount : 1 - amount, y: 0)
                StudentBarcode(code: code)
                    .clipShape(TornPaper(stub: true, fray: min(1, amount * 4)))
                    .clipShape(.rect(bottomLeadingRadius: 20, bottomTrailingRadius: 20))
                    .overlay(alignment: .top) {
                        Image(systemName: "scissors")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(PassPrint.blue)
                            .frame(width: 30, height: 20)
                            .background(.white, in: Capsule())
                            .offset(x: reduceMotion ? 0 : progress * width * 0.38, y: -10)
                            .accessibilityHidden(true)
                    }
                    .overlay {
                        LinearGradient(colors: [.clear, .black.opacity(0.12 * amount), .white.opacity(0.32 * amount), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: 52)
                            .offset(x: width * (hinge.x - 0.5))
                            .allowsHitTesting(false)
                    }
                    .shadow(color: .black.opacity(0.18 * amount), radius: 12 * amount, y: 9 * amount)
                    .rotation3DEffect(.degrees(reduceMotion ? 0 : -24 * amount), axis: (1, 0, 0),
                                      anchor: .top, perspective: 0.42)
                    .rotationEffect(.degrees(reduceMotion ? 0 : -direction * (detached ? 22 : 10 * amount)), anchor: hinge)
                    .offset(x: reduceMotion ? 0 : progress * (detached ? 42 : 4),
                            y: reduceMotion ? 0 : detached ? 130 : amount * 8)
                    .opacity(detached ? 0 : 1)
                    .contentShape(Rectangle())
                    .highPriorityGesture(drag(width: width), including: flipped || detached ? .none : .all)
            }
            .frame(height: 96)
        }
        .shadow(color: .black.opacity(0.09), radius: 14, y: 7)
        .sensoryFeedback(.impact(weight: .light), trigger: Int(amount * 6)) { old, new in
            new > old && new < 6 && !reduceMotion
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: detached) { !$0 && $1 }
        .onChange(of: flipped) { _, back in
            if !back { released = 0 }
        }
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($pull) { value, state, _ in
                // A rightward pull tears from the left edge, and vice versa.
                let left = state == 0 ? value.translation.width >= 0 : state > 0
                state = TicketPull.distance(value.translation, width: width, startsOnLeft: left)
            }
            .onEnded { value in
                let left = pull == 0 ? value.translation.width >= 0 : pull > 0
                let current = TicketPull.distance(value.translation, width: width, startsOnLeft: left)
                let predicted = TicketPull.distance(value.predictedEndTranslation, width: width, startsOnLeft: left)
                guard !flipped, released == 0, TicketPull.releases(current, predicted: predicted) else { return }
                withAnimation(reduceMotion ? nil : .easeIn(duration: 0.24)) {
                    released = left ? 1 : -1
                } completion: {
                    if !flipped { reveal() }
                }
            }
    }
}
