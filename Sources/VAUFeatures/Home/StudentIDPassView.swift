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
        Button(action: onTap) {
            ObsidianCard(
                padding: VAUSpacing.md,
                cornerRadius: VAURadius.card,
                elevated: true,
                borderColor: palette.accentCopper.opacity(palette.isDark ? 0.28 : 0.22)
            ) {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    HStack(spacing: VAUSpacing.xs) {
                        VAUCrestMark()
                            .fill(palette.accentCopper)
                            .frame(width: 20, height: 20)
                            .accessibilityHidden(true)

                        Text(L10n.string("home.electronic_student_card", language: language))
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.secondaryInk)

                        Spacer(minLength: VAUSpacing.xs)

                        HStack(spacing: VAUSpacing.xxs) {
                            Image(systemName: "qrcode")
                                .font(VAUType.footnoteMedium)
                            Text("QR")
                                .vauTextStyle(.code)
                        }
                        .foregroundStyle(palette.accentCopper)
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, VAUSpacing.xxs)
                        .background(palette.subtleCopperFill, in: Capsule())
                    }

                    HStack(alignment: .bottom, spacing: VAUSpacing.sm) {
                        VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                            Text(profile.fullName)
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)
                                .lineLimit(1)

                            Text("\(profile.className)  |  \(profile.major)")
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                        }

                        Spacer(minLength: VAUSpacing.xs)

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(L10n.string("home.student_id_short", language: language))
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.tertiaryInk)
                            Text(profile.trimmedStudentCode)
                                .vauTextStyle(.codeLarge)
                                .foregroundStyle(palette.primaryInk)
                        }
                    }
                }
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

                    Spacer(minLength: VAUSpacing.xs)

                    floatingControls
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
            .contentShape(RoundedRectangle(cornerRadius: VAURadius.card + 6, style: .continuous))
            .onTapGesture {
                toggleFlip()
            }
    }

    private var frontFace: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.card + 6, style: .continuous)
        return VStack(alignment: .leading, spacing: VAUSpacing.lg) {
            HStack(alignment: .top, spacing: VAUSpacing.sm) {
                ZStack {
                    RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        .fill(palette.subtleCopperFill)
                    VAUCrestMark()
                        .fill(palette.accentCopper)
                        .padding(8)
                }
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("brand.ministry", language: language).uppercased())
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.accentCopper)

                    Text(L10n.string("brand.school_name", language: language))
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.primaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: VAUSpacing.xs)

                if let status = profile.academicStatus, !status.isEmpty {
                    StatusPill(status, tone: .success, compact: true)
                }
            }

            ObsidianDivider()

            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                Text(L10n.string("home.electronic_student_card", language: language))
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)

                Text(profile.fullName)
                    .vauTextStyle(.title)
                    .foregroundStyle(palette.primaryInk)

                Text(profile.trimmedStudentCode)
                    .vauTextStyle(.metricLarge)
                    .foregroundStyle(palette.accentCopper)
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
                            value: dob
                        )
                    }
                }

                passField(
                    label: L10n.string("home.student_card_major", language: language),
                    value: profile.major
                )
            }

            HStack {
                Text(profile.faculty)
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.tertiaryInk)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "qrcode")
                    .font(VAUType.subheadline)
                    .foregroundStyle(palette.secondaryInk)
            }
        }
        .padding(VAUSpacing.lg)
        .frame(maxWidth: .infinity, minHeight: 356, alignment: .topLeading)
        .background(palette.surface, in: shape)
        .overlay {
            shape.strokeBorder(
                palette.accentCopper.opacity(palette.isDark ? 0.34 : 0.24),
                lineWidth: 1.0
            )
        }
    }

    private var backFace: some View {
        let shape = RoundedRectangle(cornerRadius: VAURadius.card + 6, style: .continuous)
        return VStack(spacing: VAUSpacing.md) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("home.student_card_qr", language: language))
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                    Text(profile.fullName)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }
                Spacer()
                Text(profile.trimmedStudentCode)
                    .vauTextStyle(.codeLarge)
                    .foregroundStyle(palette.accentCopper)
            }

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

            HStack(spacing: VAUSpacing.xs) {
                Image(systemName: "sun.max")
                    .font(VAUType.footnote)
                    .foregroundStyle(palette.accentCopper)
                Text(L10n.string("home.student_card_privacy_note", language: language))
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.secondaryInk)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(VAUSpacing.lg)
        .frame(maxWidth: .infinity, minHeight: 356)
        .background(palette.surface, in: shape)
        .overlay {
            shape.strokeBorder(palette.hairline, lineWidth: 1.0)
        }
    }

    private var floatingControls: some View {
        VAUFloatingGlassBar(spacing: VAUSpacing.sm) {
            Button(action: toggleFlip) {
                Label(
                    isFlipped
                        ? L10n.string("home.view_student_card", language: language)
                        : L10n.string("home.student_card_qr", language: language),
                    systemImage: isFlipped ? "creditcard" : "qrcode"
                )
                .vauTextStyle(.footnoteMedium)
                .foregroundStyle(palette.primaryInk)
                .padding(.horizontal, VAUSpacing.md)
                .padding(.vertical, VAUSpacing.sm)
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
                Label(
                    showCopiedState
                        ? L10n.string("common.copied", language: language)
                        : L10n.string("home.copy_student_code", language: language),
                    systemImage: showCopiedState ? "checkmark" : "doc.on.doc"
                )
                .vauTextStyle(.footnoteMedium)
                .foregroundStyle(showCopiedState ? palette.success : palette.primaryInk)
                .padding(.horizontal, VAUSpacing.md)
                .padding(.vertical, VAUSpacing.sm)
                .vauFloatingGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.obsidianPressable)
        }
    }

    private func passField(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.tertiaryInk)
            Text(value)
                .vauTextStyle(.subheadline)
                .foregroundStyle(palette.primaryInk)
                .lineLimit(2)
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
