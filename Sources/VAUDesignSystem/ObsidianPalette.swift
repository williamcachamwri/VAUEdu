import SwiftUI
import VAUCore

nonisolated public struct VAUSRGB: Equatable, Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = min(max(red, 0.0), 1.0)
        self.green = min(max(green, 0.0), 1.0)
        self.blue = min(max(blue, 0.0), 1.0)
        self.alpha = min(max(alpha, 0.0), 1.0)
    }

    public init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }

    public var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    public var hexRGB: UInt32 {
        let r = UInt32((red * 255.0).rounded())
        let g = UInt32((green * 255.0).rounded())
        let b = UInt32((blue * 255.0).rounded())
        return (r << 16) | (g << 8) | b
    }

    public var relativeLuminance: Double {
        let r = Self.linearize(red)
        let g = Self.linearize(green)
        let b = Self.linearize(blue)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    public func composited(over background: VAUSRGB) -> VAUSRGB {
        let inv = 1.0 - alpha
        return VAUSRGB(
            red: red * alpha + background.red * inv,
            green: green * alpha + background.green * inv,
            blue: blue * alpha + background.blue * inv,
            alpha: 1.0
        )
    }

    public func contrastRatio(against background: VAUSRGB) -> Double {
        let fg = alpha < 1.0 ? composited(over: background) : self
        let l1 = max(fg.relativeLuminance, background.relativeLuminance)
        let l2 = min(fg.relativeLuminance, background.relativeLuminance)
        return (l1 + 0.05) / (l2 + 0.05)
    }

    private static func linearize(_ channel: Double) -> Double {
        if channel <= 0.04045 {
            return channel / 12.92
        }
        return pow((channel + 0.055) / 1.055, 2.4)
    }
}

nonisolated public struct VAUColorSpecs: Equatable, Hashable, Sendable {
    public let canvas: VAUSRGB
    public let surface: VAUSRGB
    public let elevatedSurface: VAUSRGB
    public let hairline: VAUSRGB
    public let primaryInk: VAUSRGB
    public let secondaryInk: VAUSRGB
    public let tertiaryInk: VAUSRGB
    public let accentBlue: VAUSRGB
    public let accentCopper: VAUSRGB
    public let warmIvory: VAUSRGB
    public let success: VAUSRGB
    public let warning: VAUSRGB
    public let danger: VAUSRGB
    public let subtleBlueFill: VAUSRGB
    public let subtleCopperFill: VAUSRGB
    public let subtleSuccessFill: VAUSRGB
    public let subtleWarningFill: VAUSRGB
    public let subtleDangerFill: VAUSRGB

    public init(
        canvas: VAUSRGB,
        surface: VAUSRGB,
        elevatedSurface: VAUSRGB,
        hairline: VAUSRGB,
        primaryInk: VAUSRGB,
        secondaryInk: VAUSRGB,
        tertiaryInk: VAUSRGB,
        accentBlue: VAUSRGB,
        accentCopper: VAUSRGB,
        warmIvory: VAUSRGB,
        success: VAUSRGB,
        warning: VAUSRGB,
        danger: VAUSRGB,
        subtleBlueFill: VAUSRGB,
        subtleCopperFill: VAUSRGB,
        subtleSuccessFill: VAUSRGB,
        subtleWarningFill: VAUSRGB,
        subtleDangerFill: VAUSRGB
    ) {
        self.canvas = canvas
        self.surface = surface
        self.elevatedSurface = elevatedSurface
        self.hairline = hairline
        self.primaryInk = primaryInk
        self.secondaryInk = secondaryInk
        self.tertiaryInk = tertiaryInk
        self.accentBlue = accentBlue
        self.accentCopper = accentCopper
        self.warmIvory = warmIvory
        self.success = success
        self.warning = warning
        self.danger = danger
        self.subtleBlueFill = subtleBlueFill
        self.subtleCopperFill = subtleCopperFill
        self.subtleSuccessFill = subtleSuccessFill
        self.subtleWarningFill = subtleWarningFill
        self.subtleDangerFill = subtleDangerFill
    }

    public static let obsidian = VAUColorSpecs(
        canvas: VAUSRGB(hex: 0x0B0D10),
        surface: VAUSRGB(hex: 0x13161B),
        elevatedSurface: VAUSRGB(hex: 0x1B1F27),
        hairline: VAUSRGB(hex: 0xFFFFFF, alpha: 0.08),
        primaryInk: VAUSRGB(hex: 0xF3F5F8),
        secondaryInk: VAUSRGB(hex: 0x8F98A6),
        tertiaryInk: VAUSRGB(hex: 0x5D6573),
        accentBlue: VAUSRGB(hex: 0x4C8DFF),
        accentCopper: VAUSRGB(hex: 0xC88246),
        warmIvory: VAUSRGB(hex: 0xFAF9F0),
        success: VAUSRGB(hex: 0x34C77B),
        warning: VAUSRGB(hex: 0xE5A93B),
        danger: VAUSRGB(hex: 0xF05A5A),
        subtleBlueFill: VAUSRGB(hex: 0x4C8DFF, alpha: 0.14),
        subtleCopperFill: VAUSRGB(hex: 0xC88246, alpha: 0.16),
        subtleSuccessFill: VAUSRGB(hex: 0x34C77B, alpha: 0.14),
        subtleWarningFill: VAUSRGB(hex: 0xE5A93B, alpha: 0.15),
        subtleDangerFill: VAUSRGB(hex: 0xF05A5A, alpha: 0.15)
    )

    // Daylight semantic accents are darkened from the Obsidian hexes so small
    // status badges and inline labels keep >= 4.5:1 contrast on white surfaces.
    public static let daylight = VAUColorSpecs(
        canvas: VAUSRGB(hex: 0xF6F7F9),
        surface: VAUSRGB(hex: 0xFFFFFF),
        elevatedSurface: VAUSRGB(hex: 0xEEF1F6),
        hairline: VAUSRGB(hex: 0x102544, alpha: 0.09),
        primaryInk: VAUSRGB(hex: 0x102544),
        secondaryInk: VAUSRGB(hex: 0x5B677A),
        tertiaryInk: VAUSRGB(hex: 0x7A8699),
        accentBlue: VAUSRGB(hex: 0x1D5CD6),
        accentCopper: VAUSRGB(hex: 0xA25625),
        warmIvory: VAUSRGB(hex: 0xFAF9F0),
        success: VAUSRGB(hex: 0x167E47),
        warning: VAUSRGB(hex: 0x9E650B),
        danger: VAUSRGB(hex: 0xC93232),
        subtleBlueFill: VAUSRGB(hex: 0x1D5CD6, alpha: 0.10),
        subtleCopperFill: VAUSRGB(hex: 0xA25625, alpha: 0.11),
        subtleSuccessFill: VAUSRGB(hex: 0x167E47, alpha: 0.11),
        subtleWarningFill: VAUSRGB(hex: 0x9E650B, alpha: 0.12),
        subtleDangerFill: VAUSRGB(hex: 0xC93232, alpha: 0.11)
    )
}

nonisolated public struct VAUColorTokens: Equatable, Hashable, Sendable {
    public let isDark: Bool
    public let specs: VAUColorSpecs

    public init(isDark: Bool, specs: VAUColorSpecs) {
        self.isDark = isDark
        self.specs = specs
    }

    public var canvas: Color { specs.canvas.color }
    public var surface: Color { specs.surface.color }
    public var elevatedSurface: Color { specs.elevatedSurface.color }
    public var hairline: Color { specs.hairline.color }
    public var primaryInk: Color { specs.primaryInk.color }
    public var secondaryInk: Color { specs.secondaryInk.color }
    public var tertiaryInk: Color { specs.tertiaryInk.color }
    public var accentBlue: Color { specs.accentBlue.color }
    public var accentCopper: Color { specs.accentCopper.color }
    public var warmIvory: Color { specs.warmIvory.color }
    public var success: Color { specs.success.color }
    public var warning: Color { specs.warning.color }
    public var danger: Color { specs.danger.color }
    public var subtleBlueFill: Color { specs.subtleBlueFill.color }
    public var subtleCopperFill: Color { specs.subtleCopperFill.color }
    public var subtleSuccessFill: Color { specs.subtleSuccessFill.color }
    public var subtleWarningFill: Color { specs.subtleWarningFill.color }
    public var subtleDangerFill: Color { specs.subtleDangerFill.color }

    public var colorScheme: ColorScheme {
        isDark ? .dark : .light
    }

    public static let obsidian = VAUColorTokens(isDark: true, specs: .obsidian)
    public static let daylight = VAUColorTokens(isDark: false, specs: .daylight)

    public static func forColorScheme(_ colorScheme: ColorScheme) -> VAUColorTokens {
        colorScheme == .dark ? .obsidian : .daylight
    }

    public static func resolve(
        theme: AppThemePreference,
        colorScheme: ColorScheme
    ) -> VAUColorTokens {
        switch theme {
        case .obsidian:
            .obsidian
        case .daylight:
            .daylight
        case .system:
            forColorScheme(colorScheme)
        }
    }
}

extension AppThemePreference {
    nonisolated public var preferredColorScheme: ColorScheme? {
        switch self {
        case .obsidian:
            .dark
        case .daylight:
            .light
        case .system:
            nil
        }
    }
}

private struct VAUThemeEnvironmentKey: EnvironmentKey {
    nonisolated static let defaultValue: AppThemePreference = .obsidian
}

private struct VAUPaletteEnvironmentKey: EnvironmentKey {
    nonisolated static let defaultValue: VAUColorTokens = .obsidian
}

extension EnvironmentValues {
    public var vauTheme: AppThemePreference {
        get { self[VAUThemeEnvironmentKey.self] }
        set { self[VAUThemeEnvironmentKey.self] = newValue }
    }

    public var vauPalette: VAUColorTokens {
        get { self[VAUPaletteEnvironmentKey.self] }
        set { self[VAUPaletteEnvironmentKey.self] = newValue }
    }
}

public struct VAUThemeModifier: ViewModifier {
    @Environment(\.colorScheme) private var systemColorScheme
    private let preference: AppThemePreference

    public init(preference: AppThemePreference) {
        self.preference = preference
    }

    public func body(content: Content) -> some View {
        let palette = VAUColorTokens.resolve(
            theme: preference,
            colorScheme: systemColorScheme
        )
        content
            .environment(\.vauTheme, preference)
            .environment(\.vauPalette, palette)
            .preferredColorScheme(preference.preferredColorScheme)
    }
}

extension View {
    public func vauTheme(_ preference: AppThemePreference) -> some View {
        modifier(VAUThemeModifier(preference: preference))
    }
}
