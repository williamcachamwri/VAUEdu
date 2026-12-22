import CoreImage
import SwiftUI
import VAUCore
import VAUDesignSystem

enum PassPrint {
    static let blue = Color(red: 0.035, green: 0.265, blue: 0.72)
    static let navy = Color(red: 0.045, green: 0.103, blue: 0.206)
    static let paper = Color(red: 0.972, green: 0.977, blue: 0.982)
    static let muted = Color(red: 0.31, green: 0.37, blue: 0.48)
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

struct PassMasthead: View {
    let language: AppLanguage
    var compact = false

    var body: some View {
        HStack(spacing: 10) {
            VAUSchoolLogo(height: compact ? 19 : 28, appearance: .white)
            Spacer(minLength: 0)
            Text(L10n.string("home.view_student_card", language: language).uppercased())
                .font(.system(size: compact ? 10 : 12, weight: .bold))
                .tracking(1.2)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, compact ? 14 : 20)
        .frame(height: compact ? 39 : 58)
        .background {
            GeometryReader { proxy in
                let width = proxy.size.width
                let height = proxy.size.height
                PassPrint.blue.overlay {
                    Path { p in
                        p.move(to: .init(x: width * 0.22, y: height))
                        p.addLine(to: .init(x: width * 0.34, y: 0))
                        p.addLine(to: .init(x: width * 0.45, y: 0))
                        p.addLine(to: .init(x: width * 0.33, y: height))
                    }.fill(.white.opacity(0.09))
                }
            }
        }
    }
}

struct CompactBoardingPass: View {
    let profile: StudentSummaryProfile
    let avatarData: Data?
    let language: AppLanguage

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                PassMasthead(language: language, compact: true)
                HStack(spacing: 11) {
                    StudentAvatarView(imageData: avatarData, fullName: profile.fullName, size: 42)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.fullName)
                            .font(.headline).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(profile.trimmedStudentCode)
                            .font(.system(.subheadline, design: .monospaced, weight: .medium))
                            .foregroundStyle(PassPrint.muted)
                            .lineLimit(1).minimumScaleFactor(0.76)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
            }
            VStack(spacing: 0) {
                Image(systemName: "airplane")
                    .font(.system(size: 19)).frame(maxWidth: .infinity).frame(height: 39)
                    .foregroundStyle(.white).background(PassPrint.blue)
                VStack(spacing: 5) {
                    Image(systemName: "qrcode").font(.system(size: 27, weight: .medium))
                    if !profile.className.isEmpty && profile.className != "--" {
                        Text(profile.className).font(.system(size: 11, weight: .bold, design: .monospaced))
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                .foregroundStyle(PassPrint.navy)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: 0.88, green: 0.92, blue: 0.98))
            }
            .frame(width: 84)
            .overlay(alignment: .leading) { Perforation(vertical: true) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(PassPrint.navy)
        .background(PassPrint.paper)
        .clipShape(TicketOutline(stub: 84, vertical: true), style: FillStyle(eoFill: true))
        .clipped()
        .shadow(color: .black.opacity(0.07), radius: 9, y: 4)
        .accessibilityElement(children: .combine)
    }
}

struct StudentBarcode: View {
    let code: String
    @State private var bars: CGImage?

    var body: some View {
        VStack(spacing: 5) {
            if let bars {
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
