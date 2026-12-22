import Foundation
import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct VAUSchoolLogo: View {
    public enum Appearance: Equatable, Hashable, Sendable {
        case adaptive
        case color
        case white
    }

    @Environment(\.vauPalette) private var palette
    private let height: CGFloat
    private let appearance: Appearance

    public init(height: CGFloat = 28, appearance: Appearance = .adaptive) {
        self.height = height
        self.appearance = appearance
    }

    private var usesWhiteAsset: Bool {
        switch appearance {
        case .adaptive:
            palette.isDark
        case .color:
            false
        case .white:
            true
        }
    }

    public var body: some View {
        Group {
            if let image = Self.loadImage(isDark: usesWhiteAsset) {
                image
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .scaledToFit()
            } else {
                Text("VAU")
                    .vauTextStyle(.headline)
                    .foregroundStyle(usesWhiteAsset ? Color.white : palette.primaryInk)
            }
        }
        .frame(height: height)
        .accessibilityLabel("VAU - Vietnam Aerospace University")
    }

    nonisolated public static func resourceURL(isDark: Bool) -> URL? {
        let name = isDark ? "vau-logo-white" : "vau-logo-color"
        return Bundle.module.url(forResource: name, withExtension: "png")
    }

    private static func loadImage(isDark: Bool) -> Image? {
        guard let url = resourceURL(isDark: isDark) else { return nil }
        #if canImport(UIKit)
        guard let uiImage = UIImage(contentsOfFile: url.path) else { return nil }
        return Image(uiImage: uiImage)
        #elseif canImport(AppKit)
        guard let nsImage = NSImage(contentsOf: url) else { return nil }
        return Image(nsImage: nsImage)
        #else
        return nil
        #endif
    }
}

public struct VAUBrandLockup: View {
    public enum Presentation: Equatable, Hashable, Sendable {
        case compact
        case hero
    }

    @Environment(\.vauPalette) private var palette
    private let title: String
    private let subtitle: String?
    private let presentation: Presentation

    public init(
        title: String = "VAU",
        subtitle: String? = nil,
        presentation: Presentation = .compact,
        tint: Color? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.presentation = presentation
        _ = tint
    }

    public var body: some View {
        switch presentation {
        case .compact:
            HStack(spacing: VAUSpacing.sm) {
                VAUSchoolLogo(height: 24)

                if let subtitle, !subtitle.isEmpty {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .vauTextStyle(.footnoteMedium)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text(subtitle)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
            }
        case .hero:
            VStack(spacing: VAUSpacing.sm) {
                VAUSchoolLogo(height: 52)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.secondaryInk)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }
}
