import SwiftUI
import VAUCore
import VAUDesignSystem

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct StudentIDCardPreview: View {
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
            CompactBoardingPass(profile: profile, avatarData: avatarData, language: language)
                .contentShape(Rectangle())
                .accessibilityHint(L10n.string("home.view_student_card", language: language))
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
    @State private var qrUnavailable = false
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
            ScrollView {
                VStack(spacing: 20) {
                    passCardContainer
                    Text(L10n.string("home.flip_card", language: language))
                        .font(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                    floatingControls
                }
                .padding(.horizontal, VAUSpacing.screenHorizontal)
                .padding(.vertical, 24)
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(palette.canvas.ignoresSafeArea())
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
            qrImageData = nil
            qrUnavailable = false
            guard profile.hasValidQRCode else { return }
            let data = await platformBridge.generateQRCodePNGData(
                payload: profile.trimmedStudentCode, pixelSize: 768
            )
            guard !Task.isCancelled else { return }
            qrUnavailable = Self.decodeQRImage(from: data) == nil
            if !qrUnavailable { qrImageData = data }
        }
        .task(id: isFlipped && qrImageData != nil) {
            await platformBridge.setScreenBrightnessBoost(enabled: isFlipped && qrImageData != nil)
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
            frontFace
                .modifier(PassFace(progress: isFlipped ? 1 : 0, reverse: false, reduceMotion: reduceMotion))
                .accessibilityHidden(isFlipped)

            backFace(shape: shape)
                .modifier(PassFace(progress: isFlipped ? 1 : 0, reverse: true, reduceMotion: reduceMotion))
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
            .onTapGesture { toggleFlip() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(L10n.string("home.flip_card", language: language))
            .accessibilityAction { toggleFlip() }
    }

    var frontFace: some View {
        VStack(spacing: 0) {
            PassMasthead(language: language)
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    StudentAvatarView(imageData: avatarData, fullName: profile.fullName, size: 62)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.fullName)
                            .font(.title2.bold())
                            .fixedSize(horizontal: false, vertical: true)
                        if let status = profile.academicStatus, !status.isEmpty {
                            Text(status).font(.footnote.weight(.medium)).foregroundStyle(PassPrint.blue)
                        }
                    }
                }
                Divider().overlay(PassPrint.muted.opacity(0.3))
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        studentNumber.fixedSize()
                        Spacer(minLength: 10)
                        classBlock.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        studentNumber
                        classBlock
                    }
                }
                passField(label: L10n.string("home.student_card_major", language: language), value: profile.major)
                HStack(alignment: .top, spacing: 12) {
                    passField(label: L10n.string("home.student_card_faculty", language: language), value: profile.faculty)
                    if let dob = profile.dateOfBirth, !dob.isEmpty {
                        passField(label: L10n.string("home.student_card_dob", language: language), value: dob)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .foregroundStyle(PassPrint.navy)
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 274, alignment: .leading)
            StudentBarcode(code: profile.trimmedStudentCode)
                .overlay(alignment: .top) {
                    Perforation(vertical: false).frame(height: 1)
                }
                .overlay(alignment: .top) {
                    Image(systemName: "airplane").font(.headline).foregroundStyle(PassPrint.blue)
                        .padding(.horizontal, 7).background(PassPrint.paper)
                        .frame(height: 1)
                }
        }
        .background(PassPrint.paper)
        .clipShape(TicketOutline(stub: 96, vertical: false), style: FillStyle(eoFill: true))
        .clipped()
        .shadow(color: .black.opacity(0.12), radius: 14, y: 8)
    }

    private var studentNumber: some View {
        passField(label: L10n.string("auth.login.username_label", language: language),
                  value: profile.trimmedStudentCode, monospaced: true)
    }

    private var classBlock: some View {
        passField(label: L10n.string("home.student_card_class", language: language),
                  value: profile.className, monospaced: true)
    }

    private func backFace(shape: RoundedRectangle) -> some View {
        VStack(spacing: 0) {
            PassMasthead(language: language)
            VStack(spacing: 12) {
                Text(profile.fullName).font(.title3.bold())
                if let qrImage = Self.decodeQRImage(from: qrImageData) {
                    qrImage.resizable().interpolation(.none).scaledToFit()
                        .padding(20).frame(maxWidth: 236, maxHeight: 236)
                        .background(.white)
                        .accessibilityLabel(L10n.string("home.student_card_qr", language: language))
                } else if profile.hasValidQRCode && !qrUnavailable {
                    ProgressView().tint(PassPrint.blue).frame(height: 210)
                } else {
                    Text(L10n.string("home.qr_unavailable", language: language))
                        .font(.body).frame(minHeight: 150)
                }
                Text(profile.trimmedStudentCode)
                    .font(.system(.title3, design: .monospaced, weight: .bold))
                    .tracking(2)
            }
            .padding(16)
            .foregroundStyle(PassPrint.navy)
            Text(L10n.string("home.student_card_privacy_note", language: language))
                .font(.footnote).foregroundStyle(PassPrint.muted)
                .padding(.horizontal, 22)
                .frame(maxWidth: .infinity, minHeight: 84)
                .overlay(alignment: .top) { Perforation(vertical: false) }
        }
        .multilineTextAlignment(.center)
        .background(PassPrint.paper, in: shape)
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
                .frame(minHeight: 44)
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
                .frame(minHeight: 44)
                .vauFloatingGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.obsidianPressable)
        }
    }

    private func passField(label: String, value: String, monospaced: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.caption2.weight(.bold))
                .tracking(0.8)
                .foregroundStyle(PassPrint.muted)
            Text(value)
                .font(monospaced ? .system(.headline, design: .monospaced, weight: .bold) : .subheadline.weight(.medium))
                .foregroundStyle(monospaced ? PassPrint.blue : PassPrint.navy)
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

/// Switch faces only when the card is edge-on so the QR never ghosts through the name.
struct PassFace: ViewModifier, Animatable {
    var progress: Double
    let reverse: Bool
    let reduceMotion: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var opacity: Double {
        if reduceMotion { return reverse ? progress : 1 - progress }
        return (progress >= 0.5) == reverse ? 1 : 0
    }

    func body(content: Content) -> some View {
        content.opacity(opacity)
    }
}
