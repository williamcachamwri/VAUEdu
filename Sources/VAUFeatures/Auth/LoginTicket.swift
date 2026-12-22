import SwiftUI
import VAUDesignSystem

nonisolated enum LoginPull {
    // Vertical distance belongs to the login scroller, never to a submission.
    static func progress(x: CGFloat, width: CGFloat) -> CGFloat {
        TicketPull.distance(.init(width: x, height: 0), width: width, startsOnLeft: x >= 0)
    }
}

struct LoginTicket<Chart: View, Fields: View, Actions: View>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    @State private var direction: CGFloat = 1
    @Binding var pull: CGFloat
    let detached: Bool
    let loading: String
    let submit: () -> Void
    // Build content once per parent update, outside the live pull transform.
    @ViewBuilder let chart: Chart
    @ViewBuilder let fields: Fields
    @ViewBuilder let actions: Actions

    var body: some View {
        let progress = reduceMotion ? 0 : (detached ? direction : pull)
        let amount = abs(progress)
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                chart
                fields
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
            }
            .background(palette.surface)
            .clipShape(.rect(topLeadingRadius: 25, topTrailingRadius: 25))
            .clipShape(TornPaper(stub: false, fray: min(1, amount * 4)))
            .overlay(alignment: .bottom) {
                Perforation(vertical: false).frame(height: 1)
                    .opacity(1 - amount)
            }
            .rotation3DEffect(.degrees(-2.5 * amount), axis: (1, 0, 0), anchor: .top)

            actions
                .padding(20)
                .background(palette.surface)
                .modifier(TicketStubMotion(progress: progress, release: detached ? 1 : 0, width: width,
                                            radius: 25, ink: palette.accentBlue, paper: palette.surface))
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .contentShape(Rectangle())
                #if os(iOS)
                .gesture(StubPan(bidirectional: true,
                                 progress: { LoginPull.progress(x: $0, width: width) },
                                 update: { pull = $0 }, finish: finish))
                #else
                .simultaneousGesture(drag)
                #endif
                .allowsHitTesting(!detached)
                .accessibilityHidden(detached)
                .background {
                    if detached {
                        ProgressView(loading)
                            .foregroundStyle(palette.secondaryInk)
                            .transition(.opacity)
                    }
                }
        }
        .animation(reduceMotion ? nil : (detached ? .timingCurve(0.24, 0.12, 0.48, 1, duration: 0.44) : .smooth(duration: 0.38)),
                   value: detached)
        .sensoryFeedback(.impact(weight: .light), trigger: Int(amount * 6)) { old, new in
            new > old && new < 6 && !reduceMotion
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: detached) { !$0 && $1 }
    }

    private func finish(_ actual: CGFloat, _ predicted: CGFloat) {
        guard !detached else { return }
        if TicketPull.releases(actual, predicted: predicted) {
            direction = actual < 0 ? -1 : 1
            submit()
        }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.26)) { pull = 0 }
    }

    #if !os(iOS)
    private var drag: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                let delta = value.translation
                guard abs(delta.width) > 1.3 * abs(delta.height) else { pull = 0; return }
                pull = LoginPull.progress(x: delta.width, width: width)
            }
            .onEnded { value in
                finish(pull, LoginPull.progress(x: value.predictedEndTranslation.width, width: width))
            }
    }
    #endif
}

struct LoginRoute: View {
    @Environment(\.vauPalette) private var palette
    let destination: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            station("SGN", "Tân Sơn Nhất", .leading)
            Image(systemName: "arrow.right")
                .font(.title3.weight(.regular))
                .foregroundStyle(palette.tertiaryInk)
                .frame(maxWidth: .infinity, minHeight: 44)
            station("VAU", destination, .trailing)
        }
        .padding(.vertical, 5)
    }

    private func station(_ code: String, _ name: String, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(code)
                .font(.system(size: 36, weight: .bold))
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
        .frame(width: 76, height: 32)
        .accessibilityHidden(true)
    }
}
