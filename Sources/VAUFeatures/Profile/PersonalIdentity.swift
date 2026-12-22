import SwiftUI
import VAUCore
import VAUDesignSystem

struct PersonalIdentity: View {
    @Environment(\.dynamicTypeSize) private var type
    let name: String
    let code: String?
    let portrait: Data?
    let summary: StudentSummaryProfile?
    let language: AppLanguage
    let pull: CGFloat
    let hasQR: Bool

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    VAUSchoolLogo(height: 20, appearance: .white)
                    Spacer(minLength: 0)
                    Text("BOARDING PASS")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .tracking(1.3)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 15)
                .frame(height: 40)
                .background(PassPrint.blue)
                VStack(alignment: .leading, spacing: 15) {
                    PassRoute()
                    passenger
                    details
                }
                .padding(15)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(PassPrint.paper)
            }
            .clipShape(StubEdge(stub: false, progress: pull))
            .clipShape(.rect(topLeadingRadius: 19, bottomLeadingRadius: 19))
            stub
                .modifier(PaperFold(progress: pull))
                .frame(width: StubPull.width)
                .accessibilityHidden(true)
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(PassPrint.navy)
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(L10n.string("personal.full_profile", language: language))
    }

    private var passenger: some View {
        let layout = type >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 11))
        return layout {
            PassPortrait(data: portrait, name: name, compact: true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.headline).fixedSize(horizontal: false, vertical: true)
                if let code, !code.isEmpty, code != "--" {
                    Text(code).font(.system(.subheadline, design: .monospaced, weight: .semibold))
                        .foregroundStyle(PassPrint.blue)
                        .accessibilityLabel(Text("\(L10n.string("home.student_id_short", language: language)) \(Text(code).speechSpellsOutCharacters())"))
                }
            }
        }
    }

    private var details: some View {
        let major = summary?.major.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let group = PassPrint.shortClassCode(from: summary?.className ?? "")
        let layout = type >= .xLarge || (group?.count ?? 0) > 9 || major.count > 26
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(PassPrint.navy.opacity(0.16)).frame(height: 0.5)
            layout {
                if !major.isEmpty && major != "--" {
                    field("home.student_card_major", major)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let group {
                    field("home.student_card_class", group).layoutPriority(1)
                } else if major.isEmpty || major == "--" {
                    Text(L10n.string("personal.full_profile", language: language)).font(.subheadline)
                }
            }
        }
    }

    private func field(_ key: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L10n.string(key, language: language).uppercased())
                .font(.caption2.monospaced().weight(.semibold)).tracking(0.8)
                .foregroundStyle(PassPrint.muted)
            Text(value).font(.footnote.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var stub: some View {
        VStack(spacing: 0) {
            Image(systemName: "airplane.departure")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40)
                .background(PassPrint.blue)
            VStack(spacing: 10) {
                if let code, let pattern = StudentBarcodePattern(code) {
                    Canvas { context, size in
                        let unit = size.height / CGFloat(pattern.width)
                        var path = Path()
                        for bar in pattern.bars {
                            path.addRect(CGRect(x: 0, y: CGFloat(bar.lowerBound) * unit,
                                                width: size.width, height: CGFloat(bar.count) * unit))
                        }
                        context.fill(path, with: .color(PassPrint.navy))
                    }
                    .frame(width: 48).frame(minHeight: 108, maxHeight: 190)
                } else {
                    AirframePrint().frame(width: 54, height: 54)
                        .padding(5).background(PassPrint.blue, in: Circle())
                }
                if hasQR {
                    Image(systemName: "qrcode").font(.system(size: 25, weight: .medium))
                    Image(systemName: "arrow.left").font(.caption.bold())
                        .foregroundStyle(PassPrint.blue)
                }
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PassPrint.stubPaper)
        }
    }
}

private struct PassRoute: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var aligned = false

    var body: some View {
        HStack(spacing: 8) {
            Text("SGN")
            Canvas { context, size in
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height / 2))
                path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                context.stroke(path, with: .color(PassPrint.muted.opacity(0.6)),
                               style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
            .frame(height: 20)
            .overlay {
                Image(systemName: "airplane")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(PassPrint.blue)
                    .padding(.horizontal, 3).background(PassPrint.paper)
                    .offset(x: aligned || reduceMotion ? 0 : -10)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: aligned)
            }
            .onAppear { aligned = true }
            Text("VAU")
        }
        .font(.system(size: 29, weight: .heavy))
        .tracking(-0.7)
        .lineLimit(1)
        .minimumScaleFactor(0.76)
        .accessibilityHidden(true)
    }
}
