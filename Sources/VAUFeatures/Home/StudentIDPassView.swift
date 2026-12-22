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
    private let avatarData: Data?
    private let language: AppLanguage
    private let onTap: () -> Void

    public init(
        profile: StudentSummaryProfile,
        avatarData: Data? = nil,
        language: AppLanguage,
        onTap: @escaping () -> Void
    ) {
        self.profile = profile
        self.avatarData = avatarData
        self.language = language
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                HStack(spacing: VAUSpacing.sm) {
                    StudentAvatarView(
                        imageData: avatarData,
                        fullName: profile.fullName,
                        size: 46
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        Text(profile.fullName)
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                            .allowsTightening(true)

                        HStack(spacing: VAUSpacing.xs) {
                            Text(profile.trimmedStudentCode)
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.accentBlue)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)

                            if !profile.className.isEmpty, profile.className != "--" {
                                Text("·")
                                    .foregroundStyle(palette.tertiaryInk)
                                Text(profile.className)
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.84)
                            }
                        }

                        if !profile.major.isEmpty {
                            Text(profile.major)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.tertiaryInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "qrcode")
                        .font(.system(size: 19, weight: .regular))
                        .foregroundStyle(palette.secondaryInk)
                        .frame(width: 34, height: 34)
                        .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                        }
                        .accessibilityHidden(true)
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
    private let avatarData: Data?
    private let language: AppLanguage
    private let platformBridge: any PlatformBridge

    public init(
        profile: StudentSummaryProfile,
        avatarData: Data? = nil,
        language: AppLanguage,
        platformBridge: any PlatformBridge,
        initiallyShowingQR: Bool = false
    ) {
        self.profile = profile
        self.avatarData = avatarData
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
        let shape = RoundedRectangle(cornerRadius: VAURadius.card + 4, style: .continuous)
        let cardContent = ZStack {
            frontFace(shape: shape)
                .opacity(isFlipped ? 0 : 1)
                .accessibilityHidden(isFlipped)

            backFace(shape: shape)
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
            .contentShape(shape)
            .onTapGesture {
                toggleFlip()
            }
    }

    private func frontFace(shape: RoundedRectangle) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.lg) {
            HStack(alignment: .center, spacing: VAUSpacing.sm) {
                VAUSchoolLogo(height: 28)

                Spacer(minLength: VAUSpacing.xs)

                if let status = profile.academicStatus, !status.isEmpty {
                    StatusPill(status, tone: .success, compact: true)
                }
            }

            ObsidianDivider()

            HStack(alignment: .center, spacing: VAUSpacing.md) {
                StudentAvatarView(
                    imageData: avatarData,
                    fullName: profile.fullName,
                    size: 62
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.fullName)
                        .font(.system(.title3, design: .default, weight: .bold))
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(profile.trimmedStudentCode)
                        .vauTextStyle(.codeLarge)
                        .foregroundStyle(palette.accentBlue)
                        .lineLimit(1)
                }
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

                Image(systemName: "qrcode")
                    .font(VAUType.subheadline)
                    .foregroundStyle(palette.secondaryInk)
            }
        }
        .padding(VAUSpacing.lg)
        .frame(maxWidth: .infinity, minHeight: 356, alignment: .topLeading)
        .background(palette.surface, in: shape)
        .overlay {
            shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
        }
    }

    private func backFace(shape: RoundedRectangle) -> some View {
        VStack(spacing: VAUSpacing.md) {
            HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("home.student_card_qr", language: language))
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)

                    Text(profile.fullName)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(profile.trimmedStudentCode)
                    .vauTextStyle(.codeLarge)
                    .foregroundStyle(palette.accentBlue)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            ObsidianDivider()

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
                    .foregroundStyle(palette.secondaryInk)
                    .padding(.top, 2)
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
            shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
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
