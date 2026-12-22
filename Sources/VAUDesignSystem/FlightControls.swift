import SwiftUI

public struct ChartHorizon: View {
    let route: FlightChart.Route
    let progress: CGFloat

    public init(route: FlightChart.Route = .manila, progress: CGFloat = 0.56) {
        self.route = route
        self.progress = progress
    }

    public var body: some View {
        FlightChart(route: route, progress: progress)
            .clipShape(.rect(cornerRadius: 24))
    }
}

public struct TicketSeam: View {
    @Environment(\.vauPalette) private var palette
    public init() {}

    public var body: some View {
        GeometryReader { proxy in
            Path { line in
                line.move(to: CGPoint(x: 14, y: 8))
                line.addLine(to: CGPoint(x: proxy.size.width - 14, y: 8))
            }.stroke(palette.secondaryInk.opacity(0.36), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            ForEach([CGFloat.zero, proxy.size.width], id: \.self) { x in
                Circle().fill(palette.canvas).frame(width: 16, height: 16).position(x: x, y: 8)
            }
        }
        .frame(height: 16)
        .clipped()
        .accessibilityHidden(true)
    }
}

public struct RunwayScale: View {
    public init() {}

    public var body: some View {
        Canvas { context, size in
            let count = Int(size.width / 12)
            var path = Path()
            for tick in -count...count {
                let x = size.width / 2 + CGFloat(tick) * 6
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x, y: tick.isMultiple(of: 5) ? 0 : size.height * 0.62))
            }
            context.stroke(path, with: .foreground, lineWidth: 1)
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

/// Semantic progress bars share the same tick spacing as the decorative scales.
public struct RunwayProgress: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let fraction: CGFloat
    private let tint: Color?

    public init(_ fraction: CGFloat, tint: Color? = nil) {
        self.fraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        self.tint = tint
    }

    public var body: some View {
        RunwayScale()
            .foregroundStyle(palette.tertiaryInk.opacity(0.42))
            .overlay {
                RunwayScale()
                    .foregroundStyle(tint ?? palette.accentCopper)
                    .mask { Rectangle().scaleEffect(x: fraction, anchor: .leading) }
            }
            .animation(reduceMotion ? nil : VAUAnimation.smooth, value: fraction)
            .accessibilityElement(children: .ignore)
            .accessibilityValue(Text(Double(fraction), format: .percent.precision(.fractionLength(0))))
    }
}

public struct FlightHeading: View {
    @Environment(\.vauPalette) private var palette
    let title: String
    let symbol: String

    public init(_ title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(.title2, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(palette.accentBlue)
                .accessibilityHidden(true)
            Text(title)
                .vauTextStyle(.display)
                .foregroundStyle(palette.primaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }
}

public struct FlightSelector<Value: Hashable>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection
    let options: [Value]
    @Binding var value: Value
    let label: (Value) -> String

    public init(_ options: [Value], value: Binding<Value>, label: @escaping (Value) -> String) {
        self.options = options
        self._value = value
        self.label = label
    }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let selected = value == option
                Button { value = option } label: {
                    Text(label(option))
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(selected ? palette.canvas : palette.secondaryInk)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if selected {
                                Capsule().fill(palette.primaryInk)
                                    .matchedGeometryEffect(id: "highlight", in: selection)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(palette.surface, in: Capsule())
        .animation(reduceMotion ? nil : VAUAnimation.smooth, value: value)
    }
}

public struct FlightFilter: View {
    @Environment(\.vauPalette) private var palette
    let title: String
    let selected: Bool
    let action: () -> Void

    public init(_ title: String, selected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.selected = selected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(title)
                .font(VAUType.subheadline)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(selected ? palette.canvas : palette.secondaryInk)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(selected ? palette.primaryInk : palette.surface, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.obsidianPressable)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
