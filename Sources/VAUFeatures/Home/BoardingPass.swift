import CoreImage
import SwiftUI
import VAUCore
import VAUDesignSystem

enum PassPrint {
    static let blue = Color(red: 0.035, green: 0.205, blue: 0.51)
    static let signal = Color(red: 1, green: 0.46, blue: 0.19)
    static let navy = Color(red: 0.045, green: 0.103, blue: 0.206)
    static let paper = Color(red: 0.992, green: 0.989, blue: 0.968)
    static let stubPaper = Color(red: 0.962, green: 0.956, blue: 0.930)
    static let muted = Color(red: 0.31, green: 0.37, blue: 0.48)

    /// Extracts the compact class identifier (e.g. "26IT202" from "26IT202 - Công nghệ thông tin")
    /// so narrow boarding-pass stubs never clip mid-word.
    nonisolated static func shortClassCode(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "--" else { return nil }
        for separator in [" - ", " – ", " — ", " ("] {
            if let range = trimmed.range(of: separator) {
                let prefix = trimmed[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if !prefix.isEmpty { return prefix }
            }
        }
        return trimmed
    }
}

/// Cut the paper at the exact ends of the tear line, including when text grows.
nonisolated struct TicketOutline: Shape {
    var stub: CGFloat
    var vertical: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: 19, style: .continuous)
        let edge = vertical ? rect.maxX - stub : rect.maxY - stub
        for side in [CGFloat.zero, vertical ? rect.maxY : rect.maxX] {
            let x = vertical ? edge : side
            let y = vertical ? side : edge
            path.addEllipse(in: CGRect(x: x - 8, y: y - 8, width: 16, height: 16))
        }
        return path
    }
}

struct Perforation: View {
    var vertical: Bool

    var body: some View {
        GeometryReader { proxy in
            Path { p in
                p.move(to: vertical ? CGPoint(x: 0, y: 10) : CGPoint(x: 10, y: 0))
                p.addLine(to: vertical ? CGPoint(x: 0, y: proxy.size.height - 10)
                                       : CGPoint(x: proxy.size.width - 10, y: 0))
            }
            .stroke(PassPrint.muted.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// A plan view printed on the ticket stock. Draw one half of each component,
/// then mirror along the fuselage so the wings stay aligned at every size.
struct AirframePrint: View {
    var body: some View {
        Canvas { context, size in
            let unit = min(size.width, size.height) / 260
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: unit, y: unit)
            let line = Color.white.opacity(0.74)
            let steel = Color(red: 0.61, green: 0.81, blue: 1)
            func draw(_ points: [CGPoint], fill: Color? = nil, stroke: Color = .white, width: CGFloat = 0.85) {
                var path = Path()
                path.addLines(points)
                if let fill {
                    path.closeSubpath()
                    context.fill(path, with: .color(fill))
                }
                context.stroke(path, with: .color(stroke), lineWidth: width)
            }
            for side in [1.0, -1.0] {
                context.scaleBy(x: side, y: 1)
                draw([.init(x: 0, y: 88), .init(x: 45, y: 111), .init(x: 46, y: 118),
                      .init(x: 0, y: 108)], fill: steel.opacity(0.52), stroke: line)
                let engine = Path(roundedRect: CGRect(x: 32, y: -27, width: 14, height: 31), cornerRadius: 4)
                context.fill(engine, with: .color(PassPrint.blue))
                context.stroke(engine, with: .color(line), lineWidth: 1.2)
                draw([.init(x: 33, y: -22), .init(x: 45, y: -22)], stroke: line)
                draw([.init(x: 7, y: -33), .init(x: 118, y: 27), .init(x: 120, y: 35),
                      .init(x: 41, y: 15), .init(x: 8, y: 14)], fill: steel.opacity(0.57), stroke: line)
                draw([.init(x: 10, y: 6), .init(x: 43, y: 9), .init(x: 115, y: 32)], stroke: line)
                for x: CGFloat in [29, 55, 81] {
                    let y = x < 40 ? 9 : 10 + (x - 44) * 0.3
                    draw([.init(x: x, y: y - 2), .init(x: x + 0.5, y: y + 9)], stroke: line, width: 1.25)
                }
                draw([.init(x: 116, y: 28), .init(x: 123, y: 19), .init(x: 120, y: 35)],
                     fill: PassPrint.signal, stroke: PassPrint.signal)
                context.scaleBy(x: side, y: 1)
            }
            var hull = Path()
            hull.move(to: .init(x: 0, y: -124))
            hull.addCurve(to: .init(x: 12, y: -90), control1: .init(x: 6, y: -124), control2: .init(x: 12, y: -109))
            hull.addLine(to: .init(x: 12, y: 59))
            hull.addQuadCurve(to: .init(x: 0, y: 121), control: .init(x: 11, y: 85))
            hull.addQuadCurve(to: .init(x: -12, y: 59), control: .init(x: -11, y: 85))
            hull.addLine(to: .init(x: -12, y: -90))
            hull.addCurve(to: .init(x: 0, y: -124), control1: .init(x: -12, y: -109), control2: .init(x: -6, y: -124))
            context.fill(hull, with: .color(.white))
            draw([.init(x: -7, y: -104), .init(x: 0, y: -107), .init(x: 7, y: -104)],
                 stroke: PassPrint.navy, width: 3)
            draw([.init(x: 0, y: 57), .init(x: 3, y: 114), .init(x: 0, y: 123), .init(x: -3, y: 114)],
                 fill: PassPrint.signal, stroke: PassPrint.signal)
        }
        .accessibilityHidden(true)
    }
}

struct PassMasthead: View {
    let language: AppLanguage
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var aligned = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 0 : 26) {
            VAUSchoolLogo(height: compact ? 19 : 31, appearance: .white)
            if !compact {
                Text(L10n.string("home.view_student_card", language: language).uppercased())
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(1.5).foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, compact ? 14 : 21)
        .frame(height: compact ? 38 : 116)
        .background {
            GeometryReader { proxy in
                let center = proxy.size.width * (compact ? 0.78 : 0.77)
                let diameter = compact ? 72.0 : min(161.0, proxy.size.width * 0.47)
                let span = compact ? 44.0 : min(130.0, diameter)
                let y = proxy.size.height * 0.5
                ZStack {
                    ForEach([0.81, 1.08], id: \.self) { scale in
                        Circle().stroke(.white.opacity(0.22), lineWidth: 0.55)
                            .frame(width: diameter * scale, height: diameter * scale)
                    }
                    Circle()
                        .stroke(.white.opacity(0.46), style: StrokeStyle(lineWidth: 4, dash: [0.7, 5.4]))
                        .frame(width: diameter * 1.02, height: diameter * 1.02)
                    AirframePrint().frame(width: span, height: span)
                        .rotationEffect(.degrees(aligned || reduceMotion || compact ? 36 : 26))
                        .offset(x: aligned || reduceMotion || compact ? 0 : -8, y: aligned || reduceMotion || compact ? 0 : 11)
                        .animation(reduceMotion || compact ? nil : .smooth(duration: 0.62), value: aligned)
                }
                .position(x: center, y: y)
            }
        }
        .background(PassPrint.blue).clipped()
        .onAppear { aligned = true }
    }
}

struct PassPortrait: View {
    let data: Data?
    let name: String
    var compact = false

    var body: some View {
        let size: CGFloat = compact ? 44 : 68
        Group {
            if let image = portrait {
                image.resizable().interpolation(.high).scaledToFill()
            } else {
                ZStack {
                    Color(red: 0.88, green: 0.912, blue: 0.95)
                    Text(StudentAvatarView.initials(from: name))
                        .font(.system(size: size * 0.39, weight: .semibold, design: .rounded))
                        .foregroundStyle(PassPrint.blue)
                }
            }
        }
        .frame(width: size, height: size * 1.18)
        .clipShape(.rect(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(PassPrint.navy.opacity(0.12), lineWidth: 0.7) }
        .accessibilityHidden(true)
    }

    private var portrait: Image? {
        guard let data else { return nil }
        #if canImport(UIKit)
        return UIImage(data: data).map { Image(uiImage: $0) }
        #else
        return NSImage(data: data).map { Image(nsImage: $0) }
        #endif
    }
}

struct CompactBoardingPass: View {
    let profile: StudentSummaryProfile
    let avatarData: Data?
    let language: AppLanguage

    private let stubWidth: CGFloat = 88

    var body: some View {
        let shortClass = PassPrint.shortClassCode(from: profile.className)

        VStack(spacing: 0) {
            // Unified full-width navy masthead across both ticket body and QR stub
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    VAUSchoolLogo(height: 19, appearance: .white)
                    Spacer(minLength: 4)
                    Text(L10n.string("home.view_student_card", language: language).uppercased())
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 13)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                ZStack {
                    ForEach([0.78, 1.08], id: \.self) { scale in
                        Circle()
                            .stroke(.white.opacity(0.2), lineWidth: 0.55)
                            .frame(width: 56 * scale, height: 56 * scale)
                    }
                    AirframePrint()
                        .frame(width: 34, height: 34)
                        .rotationEffect(.degrees(36))
                }
                .frame(width: stubWidth, height: 40)
                .clipped()
                .overlay(alignment: .leading) {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: 10))
                        p.addLine(to: CGPoint(x: 0, y: 38))
                    }
                    .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .frame(width: 1)
                }
            }
            .frame(height: 40)
            .background(PassPrint.blue)

            // Unified warm cream ticket stock split cleanly by perforation into info + QR stub
            HStack(spacing: 0) {
                HStack(spacing: 11) {
                    PassPortrait(data: avatarData, name: profile.fullName, compact: true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.fullName)
                            .font(.headline)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(profile.trimmedStudentCode)
                            .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                            .foregroundStyle(PassPrint.blue)
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 6) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.white)
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(PassPrint.navy.opacity(0.12), lineWidth: 0.7)
                            }
                        Image(systemName: "qrcode")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(PassPrint.navy)
                    }
                    .frame(width: 42, height: 42)

                    Text(shortClass ?? "QR")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(shortClass != nil ? PassPrint.blue : PassPrint.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 6)
                }
                .frame(width: stubWidth)
                .frame(maxHeight: .infinity)
                .background(PassPrint.stubPaper)
                .overlay(alignment: .leading) { Perforation(vertical: true) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(PassPrint.navy)
        .background(PassPrint.paper)
        .clipShape(TicketOutline(stub: stubWidth, vertical: true), style: FillStyle(eoFill: true))
        .clipped()
        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
    }
}

struct StudentBarcode: View {
    let code: String
    @State private var bars: CGImage?

    var body: some View {
        VStack(spacing: 5) {
            if let pattern = StudentBarcodePattern(code) {
                Canvas { context, size in
                    let scale = size.width / CGFloat(pattern.width)
                    var path = Path()
                    for bar in pattern.bars {
                        path.addRect(CGRect(x: CGFloat(bar.lowerBound) * scale, y: 0,
                                            width: CGFloat(bar.count) * scale, height: size.height))
                    }
                    context.fill(path, with: .color(.black))
                }
                .frame(maxWidth: 290).frame(height: 44)
                .accessibilityHidden(true)
            } else if let bars {
                Image(decorative: bars, scale: 1)
                    .resizable().interpolation(.none)
                    .frame(maxWidth: 290, maxHeight: 45)
                    .accessibilityHidden(true)
            }
            Text(code)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .tracking(3)
                .foregroundStyle(.black)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 96)
        .background(.white)
        .task(id: code) {
            bars = nil
            guard StudentBarcodePattern(code) == nil else { return }
            let image = await Self.render(code)
            guard !Task.isCancelled else { return }
            bars = image
        }
    }

    @concurrent
    static func render(_ code: String) async -> CGImage? {
        guard code != "--", !code.isEmpty, let bytes = code.data(using: .ascii),
              let filter = CIFilter(name: "CICode128BarcodeGenerator") else { return nil }
        filter.setValue(bytes, forKey: "inputMessage")
        filter.setValue(12, forKey: "inputQuietSpace")
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}
