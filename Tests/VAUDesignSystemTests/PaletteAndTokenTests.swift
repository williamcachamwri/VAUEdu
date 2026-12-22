import SwiftUI
import Testing
import VAUCore
import VAUDesignSystem

@Suite("Obsidian Palette and Tokens")
struct PaletteAndTokenTests {
    @Test func obsidianDarkHexTokensMatchSpec() {
        let specs = VAUColorTokens.obsidian.specs

        #expect(VAUColorTokens.obsidian.isDark)
        #expect(specs.canvas.hexRGB == 0x08090A)
        #expect(specs.surface.hexRGB == 0x191A1C)
        #expect(specs.elevatedSurface.hexRGB == 0x27292C)
        #expect(specs.hairline.hexRGB == 0xFFFFFF)
        #expect(abs(specs.hairline.alpha - 0.08) < 0.001)
        #expect(specs.primaryInk.hexRGB == 0xFAFAFA)
        #expect(specs.secondaryInk.hexRGB == 0xB6B9BE)
        #expect(specs.tertiaryInk.hexRGB == 0x989DA4)
        #expect(specs.accentBlue.hexRGB == 0x71BCFF)
        #expect(specs.accentCopper.hexRGB == 0xFFAB74)
        #expect(specs.warmIvory.hexRGB == 0xFAF9F0)
        #expect(specs.success.hexRGB == 0x66D8AA)
        #expect(specs.warning.hexRGB == 0xFFC56D)
        #expect(specs.danger.hexRGB == 0xFF8387)
    }

    @Test func daylightLightHexTokensMatchSpec() {
        let specs = VAUColorTokens.daylight.specs

        #expect(!VAUColorTokens.daylight.isDark)
        #expect(specs.canvas.hexRGB == 0xF4F5F7)
        #expect(specs.surface.hexRGB == 0xFFFFFF)
        #expect(specs.warmIvory.hexRGB == 0xFAF9F0)
        #expect(specs.hairline.hexRGB == 0x16191D)
        #expect(abs(specs.hairline.alpha - 0.09) < 0.001)
        #expect(specs.primaryInk.hexRGB == 0x16191D)
        #expect(specs.secondaryInk.hexRGB == 0x545C65)
        #expect(specs.accentBlue.hexRGB == 0x005EBD)
        #expect(specs.accentCopper.hexRGB == 0xA3420A)
    }

    @Test func themeResolutionRespectsPreferenceAndSystemColorScheme() {
        #expect(VAUColorTokens.resolve(theme: .obsidian, colorScheme: .light) == .obsidian)
        #expect(VAUColorTokens.resolve(theme: .obsidian, colorScheme: .dark) == .obsidian)
        #expect(VAUColorTokens.resolve(theme: .daylight, colorScheme: .dark) == .daylight)
        #expect(VAUColorTokens.resolve(theme: .daylight, colorScheme: .light) == .daylight)
        #expect(VAUColorTokens.resolve(theme: .system, colorScheme: .dark) == .obsidian)
        #expect(VAUColorTokens.resolve(theme: .system, colorScheme: .light) == .daylight)

        #expect(AppThemePreference.obsidian.preferredColorScheme == .dark)
        #expect(AppThemePreference.daylight.preferredColorScheme == .light)
        #expect(AppThemePreference.system.preferredColorScheme == nil)
    }

    @Test(arguments: [VAUColorTokens.obsidian, VAUColorTokens.daylight])
    func inkAndSemanticAccentsMeetWCAGContrastOnSurfaces(palette: VAUColorTokens) {
        let specs = palette.specs

        #expect(specs.primaryInk.contrastRatio(against: specs.canvas) >= 10.0)
        #expect(specs.primaryInk.contrastRatio(against: specs.surface) >= 10.0)
        #expect(specs.primaryInk.contrastRatio(against: specs.elevatedSurface) >= 10.0)

        #expect(specs.secondaryInk.contrastRatio(against: specs.canvas) >= 4.5)
        #expect(specs.secondaryInk.contrastRatio(against: specs.surface) >= 4.5)

        #expect(specs.accentBlue.contrastRatio(against: specs.surface) >= 4.5)
        #expect(specs.accentCopper.contrastRatio(against: specs.surface) >= 4.5)
        #expect(specs.success.contrastRatio(against: specs.surface) >= 4.5)
        #expect(specs.warning.contrastRatio(against: specs.surface) >= 4.5)
        #expect(specs.danger.contrastRatio(against: specs.surface) >= 4.5)
    }

    @Test(arguments: [VAUColorTokens.obsidian, VAUColorTokens.daylight])
    func statusPillTonesMaintainReadableForegroundContrast(palette: VAUColorTokens) {
        let specs = palette.specs
        for tone in StatusPillTone.allCases {
            let effectiveBackground = tone.backgroundSpec(in: specs).composited(over: specs.surface)
            let foreground = tone.foregroundSpec(in: specs)
            #expect(foreground.contrastRatio(against: effectiveBackground) >= 4.0)
        }
    }

    @MainActor
    @Test func environmentKeysDefaultToObsidianAndUpdateCleanly() {
        var env = EnvironmentValues()
        #expect(env.vauTheme == .obsidian)
        #expect(env.vauPalette == .obsidian)

        env.vauTheme = .daylight
        env.vauPalette = .daylight
        #expect(env.vauTheme == .daylight)
        #expect(env.vauPalette == .daylight)
    }

    @Test func typographyEnforcesLegibilityFloorAndOpticalTracking() {
        for style in VAUType.Style.allCases {
            #expect(style.nominalPointSize >= VAUType.minimumReadableSize)
        }
        #expect(VAUType.minimumReadableSize == 13)
        #expect(VAUType.Style.displayLarge.tracking == -0.5)
        #expect(VAUType.Style.display.tracking == -0.5)
        #expect(VAUType.Style.body.tracking == 0.0)

        let numericStyles: [VAUType.Style] = [
            .metricHero, .metricLarge, .metric, .metricCompact, .code, .codeLarge, .timestamp,
        ]
        for style in numericStyles {
            #expect(style.isMonospacedNumeric)
        }
    }

    @Test func spacingAndRadiusTokensMatchFourPointGrid() {
        #expect(VAUSpacing.scale == [4, 8, 12, 16, 20, 24, 32])
        #expect(VAURadius.card == 16)
        #expect(VAURadius.control == 12)
        #expect(VAURadius.pill == 999)
        #expect(VAURadius.hairline == 0.5)
    }

    @MainActor
    @Test func antiWrapPrimitivesConstructCleanlyForLongVietnameseLabels() {
        let pill = StatusPill("Chưa điểm danh", tone: .warning, systemImage: "clock", compact: true)
        let header = SectionHeader("Tiện ích sinh viên", subtitle: "Học kỳ 1 · 2026-2027", actionTitle: "Xem tất cả") {}
        let metrics = MetricStrip(
            items: [
                MetricTileItem(label: "Điểm TB tích lũy", value: "3.64", detail: "Xuất sắc", tone: .success),
                MetricTileItem(label: "Điểm rèn luyện", value: "92", detail: "Xuất sắc", tone: .copper),
                MetricTileItem(label: "Chưa điểm danh", value: "2", detail: "Tuần này", tone: .warning),
            ],
            style: .dividedCard
        )
        let tileStrip = MetricStrip(
            items: [
                MetricTileItem(label: "Đã đóng", value: "4/6", tone: .blue),
                MetricTileItem(label: "Đang gia hạn", value: "2", tone: .copper),
            ],
            style: .tiles
        )
        let banner = StaleDataBanner(
            cachedAt: Date(timeIntervalSince1970: 1_766_380_000),
            message: "Đang hiển thị dữ liệu đã lưu",
            refreshTitle: "Làm mới"
        ) {}

        _ = (pill.body, header.body, metrics.body, tileStrip.body, banner.body)
    }
}
