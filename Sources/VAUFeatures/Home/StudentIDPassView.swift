import SwiftUI
import VAUCore
import VAUDesignSystem

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct StudentIDCardPreview: View {
    @Environment(\.vauPalette) private var palette
    private let profile: StudentSummaryProfile
    private let language: AppLanguage
    private let onTap: () -> Void

    public init(
        profile: StudentSummaryProfile,
        language: AppLanguage,
        onTap: @escaping () -> Void
    ) {
        self.profile = profile
        self.language = language
        self.onTap = onTap
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous)

        Button(action: onTap) {
            ZStack {
                shape
                    .fill(palette.elevatedSurface)

                AerospaceCoordinateBackdrop(
                    inkColor: palette.primaryInk,
                    copperColor: palette.accentCopper,
                    isDark: palette.isDark,
                    dense: false
                )
                .clipShape(shape)

                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    HStack(spacing: VAUSpacing.xs) {
                        VAUCrestMark()
                            .fill(palette.accentCopper)
                            .frame(width: 18, height: 18)
                            .accessibilityHidden(true)

                        Text(L10n.string("home.electronic_student_card", language: language).uppercased())
                            .font(VAUType.code)
                            .tracking(0.8)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .allowsTightening(true)

                        Spacer(minLength: VAUSpacing.xs)

                        HStack(spacing: VAUSpacing.xxs) {
                            Image(systemName: "qrcode")
                                .font(VAUType.footnoteMedium)
                            Text("QR")
                                .vauTextStyle(.code)
                                .lineLimit(1)
                        }
                        .foregroundStyle(palette.accentCopper)
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, VAUSpacing.xxs)
                        .background(palette.subtleCopperFill, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(
                                palette.accentCopper.opacity(palette.isDark ? 0.30 : 0.24),
                                lineWidth: VAURadius.hairline
                            )
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    PerforationRule(color: palette.hairline)

                    HStack(alignment: .bottom, spacing: VAUSpacing.sm) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(profile.fullName)
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .allowsTightening(true)

                            Text("\(profile.className)  ·  \(profile.major)")
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(L10n.string("home.student_id_short", language: language).uppercased())
                                .font(VAUType.code)
                                .tracking(0.6)
                                .foregroundStyle(palette.tertiaryInk)
                                .lineLimit(1)

                            Text(profile.trimmedStudentCode)
                                .vauTextStyle(.codeLarge)
                                .foregroundStyle(palette.primaryInk)
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(VAUSpacing.md)
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(palette.accentCopper.opacity(palette.isDark ? 0.85 : 0.72))
                    .frame(height: 1.5)
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    palette.accentCopper.opacity(palette.isDark ? 0.30 : 0.22),
                    lineWidth: VAURadius.hairline
                )
            }
        }
        .buttonStyle(.obsidianPressable)
    }
}

public struct StudentIDPassView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    @State private var isFlipped: Bool
    @State private var qrImageData: Data?
    @State private var copiedTrigger: Int = 0
    @State private var showCopiedState: Bool = false

    private let profile: StudentSummaryProfile
    private let language: AppLanguage
    private let platformBridge: any PlatformBridge

    public init(
        profile: StudentSummaryProfile,
        language: AppLanguage,
        platformBridge: any PlatformBridge,
        initiallyShowingQR: Bool = false
    ) {
        self.profile = profile
        self.language = language
        self.platformBridge = platformBridge
        self._isFlipped = State(initialValue: initiallyShowingQR)
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                palette.canvas
                    .ignoresSafeArea()

                VStack(spacing: VAUSpacing.xl) {
                    Spacer(minLength: VAUSpacing.xs)

                    passCardContainer
                        .padding(.horizontal, VAUSpacing.screenHorizontal)

                    Text(L10n.string("home.flip_card", language: language))
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)

                    Spacer(minLength: VAUSpacing.xs)

                    floatingControls
                        .padding(.horizontal, VAUSpacing.screenHorizontal)
                        .padding(.bottom, VAUSpacing.lg)
                }
                .frame(maxWidth: 460)
            }
            .navigationTitle(L10n.string("home.view_student_card", language: language))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.done", language: language)) {
                        dismiss()
                    }
                }
            }
        }
        .task(id: profile.trimmedStudentCode) {
            if profile.hasValidQRCode {
                qrImageData = await platformBridge.generateQRCodePNGData(
                    payload: profile.trimmedStudentCode,
                    pixelSize: 512
                )
            }
            if isFlipped {
                await platformBridge.setScreenBrightnessBoost(enabled: true)
            }
        }
        .onChange(of: isFlipped) { _, showingQR in
            Task {
                await platformBridge.setScreenBrightnessBoost(enabled: showingQR)
            }
        }
        .onDisappear {
            Task {
                await platformBridge.setScreenBrightnessBoost(enabled: false)
            }
        }
        .vauSensoryFeedback(trigger: isFlipped, style: .lightImpact)
        .vauSensoryFeedback(trigger: copiedTrigger, style: .success)
    }

    @ViewBuilder
    private var passCardContainer: some View {
        let cardContent = ZStack {
            frontFace
                .opacity(isFlipped ? 0 : 1)
                .accessibilityHidden(isFlipped)

            backFace
                .opacity(isFlipped ? 1 : 0)
                .rotation3DEffect(
                    .degrees(reduceMotion ? 0 : 180),
                    axis: (x: 0, y: 1, z: 0)
                )
                .accessibilityHidden(!isFlipped)
        }
        .rotation3DEffect(
            .degrees(reduceMotion ? 0 : (isFlipped ? 180 : 0)),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.45
        )
        .animation(
            VAUAnimation.reduced(VAUAnimation.cardFlip, reduceMotion: reduceMotion),
            value: isFlipped
        )

        cardContent
            .contentShape(BoardingPassNotchShape(cornerRadius: VAURadius.card + 6))
            .onTapGesture {
                toggleFlip()
            }
    }

    private var frontFace: some View {
        let shape = BoardingPassNotchShape(cornerRadius: VAURadius.card + 6, notchRadius: 7, notchYFraction: 0.28)
        return ZStack {
            shape.fill(palette.surface)

            AerospaceCoordinateBackdrop(
                inkColor: palette.primaryInk,
                copperColor: palette.accentCopper,
                isDark: palette.isDark,
                dense: true
            )
            .clipShape(shape)

            VStack(alignment: .leading, spacing: VAUSpacing.lg) {
                HStack(alignment: .top, spacing: VAUSpacing.sm) {
                    VAUCrestMark()
                        .fill(palette.accentCopper)
                        .frame(width: 30, height: 30)
                        .padding(.top, 2)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.string("brand.ministry", language: language).uppercased())
                            .font(VAUType.code)
                            .tracking(0.8)
                            .foregroundStyle(palette.accentCopper)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)

                        Text(L10n.string("brand.school_name", language: language))
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let status = profile.academicStatus, !status.isEmpty {
                        StatusPill(status, tone: .success, compact: true)
                    }
                }

                PerforationRule(color: palette.hairline)

                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                    Text(L10n.string("home.electronic_student_card", language: language).uppercased())
                        .font(VAUType.code)
                        .tracking(0.9)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Text(profile.fullName)
                        .font(.system(.title2, design: .default, weight: .bold))
                        .tracking(-0.4)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(profile.trimmedStudentCode)
                        .vauTextStyle(.metricLarge)
                        .foregroundStyle(palette.accentCopper)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                VStack(spacing: VAUSpacing.sm) {
                    HStack(alignment: .top, spacing: VAUSpacing.md) {
                        passField(
                            label: L10n.string("home.student_card_class", language: language),
                            value: profile.className
                        )
                        if let dob = profile.dateOfBirth, !dob.isEmpty {
                            passField(
                                label: L10n.string("home.student_card_dob", language: language),
                                value: dob,
                                monospaced: true
                            )
                        }
                    }

                    passField(
                        label: L10n.string("home.student_card_major", language: language),
                        value: profile.major
                    )
                }

                HStack(spacing: VAUSpacing.xs) {
                    Text(profile.faculty)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: VAUSpacing.xs)

                    HStack(spacing: 4) {
                        Text("VAU · PASS")
                            .font(VAUType.code)
                            .tracking(0.8)
                            .foregroundStyle(palette.tertiaryInk)
                            .lineLimit(1)
                        Image(systemName: "qrcode")
                            .font(VAUType.subheadline)
                            .foregroundStyle(palette.secondaryInk)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(VAUSpacing.lg)
        }
        .frame(maxWidth: .infinity, minHeight: 364, alignment: .topLeading)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(palette.accentCopper.opacity(palette.isDark ? 0.88 : 0.74))
                .frame(height: 1.5)
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                palette.accentCopper.opacity(palette.isDark ? 0.34 : 0.24),
                lineWidth: 1.0
            )
        }
    }

    private var backFace: some View {
        let shape = BoardingPassNotchShape(cornerRadius: VAURadius.card + 6, notchRadius: 7, notchYFraction: 0.28)
        return VStack(spacing: VAUSpacing.md) {
            HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("home.student_card_qr", language: language))
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Text(profile.fullName)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(profile.trimmedStudentCode)
                    .vauTextStyle(.codeLarge)
                    .foregroundStyle(palette.accentCopper)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            PerforationRule(color: palette.hairline)

            ZStack {
                RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous)
                    .fill(Color.white)

                if let qrImage = Self.decodeQRImage(from: qrImageData) {
                    qrImage
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(VAUSpacing.md)
                } else {
                    VStack(spacing: VAUSpacing.xs) {
                        Image(systemName: "qrcode")
                            .font(.system(size: 76, weight: .light))
                            .foregroundStyle(Color.black.opacity(0.85))
                        Text(profile.trimmedStudentCode)
                            .vauTextStyle(.codeLarge)
                            .foregroundStyle(Color.black)
                    }
                    .padding(VAUSpacing.lg)
                }
            }
            .frame(width: 210, height: 210)
            .overlay {
                RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.08), lineWidth: VAURadius.hairline)
            }

            HStack(alignment: .top, spacing: VAUSpacing.xs) {
                Image(systemName: "sun.max")
                    .font(VAUType.footnote)
                    .foregroundStyle(palette.accentCopper)
                    .padding(.top, 2)
                Text(L10n.string("home.student_card_privacy_note", language: language))
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(VAUSpacing.lg)
        .frame(maxWidth: .infinity, minHeight: 364)
        .background(palette.surface, in: shape)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(palette.accentCopper.opacity(palette.isDark ? 0.88 : 0.74))
                .frame(height: 1.5)
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(palette.hairline, lineWidth: 1.0)
        }
    }

    private var floatingControls: some View {
        VAUFloatingGlassBar(spacing: VAUSpacing.xs) {
            Button(action: toggleFlip) {
                HStack(spacing: VAUSpacing.xxs) {
                    Image(systemName: isFlipped ? "creditcard" : "qrcode")
                        .font(VAUType.footnoteMedium)
                    Text(
                        isFlipped
                            ? L10n.string("home.view_student_card", language: language)
                            : L10n.string("home.student_card_qr", language: language)
                    )
                    .vauTextStyle(.footnoteMedium)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
                    .allowsTightening(true)
                }
                .foregroundStyle(palette.primaryInk)
                .padding(.horizontal, VAUSpacing.md)
                .padding(.vertical, VAUSpacing.sm)
                .fixedSize(horizontal: true, vertical: false)
                .vauFloatingGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.obsidianPressable)

            Button {
                Task {
                    await platformBridge.copyToClipboard(profile.trimmedStudentCode)
                    copiedTrigger += 1
                    showCopiedState = true
                    try? await Task.sleep(for: .seconds(1.8))
                    showCopiedState = false
                }
            } label: {
                HStack(spacing: VAUSpacing.xxs) {
                    Image(systemName: showCopiedState ? "checkmark" : "doc.on.doc")
                        .font(VAUType.footnoteMedium)
                    Text(
                        showCopiedState
                            ? L10n.string("common.copied", language: language)
                            : L10n.string("home.copy_student_code", language: language)
                    )
                    .vauTextStyle(.footnoteMedium)
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
                    .allowsTightening(true)
                }
                .foregroundStyle(showCopiedState ? palette.success : palette.primaryInk)
                .padding(.horizontal, VAUSpacing.md)
                .padding(.vertical, VAUSpacing.sm)
                .fixedSize(horizontal: true, vertical: false)
                .vauFloatingGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.obsidianPressable)
        }
    }

    private func passField(label: String, value: String, monospaced: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.tertiaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(value)
                .vauTextStyle(monospaced ? .codeLarge : .subheadline)
                .foregroundStyle(palette.primaryInk)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toggleFlip() {
        isFlipped.toggle()
    }

    private static func decodeQRImage(from data: Data?) -> Image? {
        guard let data, !data.isEmpty else { return nil }
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        return Image(uiImage: image)
        #elseif canImport(AppKit)
        guard let image = NSImage(data: data) else { return nil }
        return Image(nsImage: image)
        #else
        return nil
        #endif
    }
}

private struct PerforationRule: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            var path = Path()
            let y = size.height * 0.5
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: 0.75, dash: [4, 4])
            )
        }
        .frame(height: 1)
        .accessibilityHidden(true)
    }
}

private struct AerospaceCoordinateBackdrop: View {
    let inkColor: Color
    let copperColor: Color
    let isDark: Bool
    let dense: Bool

    var body: some View {
        Canvas { context, size in
            guard size.width > 20, size.height > 20 else { return }
            let gridOpacity = isDark ? 0.05 : 0.045
            let accentOpacity = isDark ? 0.075 : 0.06
            let step: CGFloat = dense ? 24 : 28

            var grid = Path()
            var x: CGFloat = step
            while x < size.width {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = step
            while y < size.height {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            context.stroke(grid, with: .color(inkColor.opacity(gridOpacity)), lineWidth: 0.5)

            // Etched aerospace runway ticks and coordinate arc anchored off the trailing edge.
            let arcCenter = CGPoint(x: size.width * 0.92, y: size.height * 0.16)
            for radius in [size.height * 0.42, size.height * 0.64] {
                let circle = Path(
                    ellipseIn: CGRect(
                        x: arcCenter.x - radius,
                        y: arcCenter.y - radius,
                        width: radius * 2,
                        height: radius * 2
                    )
                )
                context.stroke(circle, with: .color(copperColor.opacity(accentOpacity)), lineWidth: 0.75)
            }

            var ticks = Path()
            let tickY = size.height - 10
            var tx: CGFloat = 16
            while tx < size.width - 16 {
                let tall = Int(tx / 8) % 4 == 0
                ticks.move(to: CGPoint(x: tx, y: tickY))
                ticks.addLine(to: CGPoint(x: tx, y: tickY - (tall ? 5 : 2.5)))
                tx += 8
            }
            context.stroke(ticks, with: .color(inkColor.opacity(gridOpacity * 1.4)), lineWidth: 0.6)
        }
        .accessibilityHidden(true)
    }
}

nonisolated private struct BoardingPassNotchShape: InsettableShape, Sendable {
    let cornerRadius: CGFloat
    var notchRadius: CGFloat = 7
    var notchYFraction: CGFloat = 0.28
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> Self {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rawRect: CGRect) -> Path {
        let rect = rawRect.insetBy(dx: insetAmount, dy: insetAmount)
        guard rect.width > 1, rect.height > 1 else { return Path() }

        let cr = min(cornerRadius, min(rect.width, rect.height) * 0.5)
        let nr = min(notchRadius, rect.height * 0.12)
        let notchY = min(
            max(rect.minY + cr + nr + 6, rect.minY + rect.height * notchYFraction),
            rect.maxY - cr - nr - 6
        )

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + cr, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - cr, y: rect.minY))
        path.addArc(
            center: CGPoint(x: rect.maxX - cr, y: rect.minY + cr),
            radius: cr,
            startAngle: .degrees(-90),
            endAngle: .degrees(0),
            clockwise: false
        )

        // Right boarding-pass notch cutout.
        path.addLine(to: CGPoint(x: rect.maxX, y: notchY - nr))
        path.addArc(
            center: CGPoint(x: rect.maxX, y: notchY),
            radius: nr,
            startAngle: .degrees(-90),
            endAngle: .degrees(90),
            clockwise: true
        )

        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - cr))
        path.addArc(
            center: CGPoint(x: rect.maxX - cr, y: rect.maxY - cr),
            radius: cr,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: rect.minX + cr, y: rect.maxY))
        path.addArc(
            center: CGPoint(x: rect.minX + cr, y: rect.maxY - cr),
            radius: cr,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )

        // Left boarding-pass notch cutout.
        path.addLine(to: CGPoint(x: rect.minX, y: notchY + nr))
        path.addArc(
            center: CGPoint(x: rect.minX, y: notchY),
            radius: nr,
            startAngle: .degrees(90),
            endAngle: .degrees(-90),
            clockwise: true
        )

        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cr))
        path.addArc(
            center: CGPoint(x: rect.minX + cr, y: rect.minY + cr),
            radius: cr,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}
