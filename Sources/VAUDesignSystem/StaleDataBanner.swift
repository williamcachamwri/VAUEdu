import Foundation
import SwiftUI

public struct StaleDataBanner: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.locale) private var locale
    private let cachedAt: Date
    private let message: String
    private let refreshTitle: String?
    private let isRefreshing: Bool
    private let onRefresh: (() -> Void)?

    public init(
        cachedAt: Date,
        message: String = "Đang hiển thị dữ liệu đã lưu",
        refreshTitle: String? = nil,
        isRefreshing: Bool = false,
        onRefresh: (() -> Void)? = nil
    ) {
        self.cachedAt = cachedAt
        self.message = message
        self.refreshTitle = refreshTitle
        self.isRefreshing = isRefreshing
        self.onRefresh = onRefresh
    }

    nonisolated public static func relativeTimestamp(
        for date: Date,
        relativeTo referenceDate: Date = Date(),
        locale: Locale = .current
    ) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: referenceDate)
    }

    public var body: some View {
        let borderTint = palette.warning.opacity(palette.isDark ? 0.28 : 0.24)
        ObsidianCard(
            padding: VAUSpacing.sm,
            cornerRadius: VAURadius.control,
            elevated: true,
            borderColor: borderTint
        ) {
            HStack(spacing: VAUSpacing.sm) {
                Image(systemName: "icloud.slash")
                    .font(VAUType.subheadline)
                    .foregroundStyle(palette.warning)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(message)
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(Self.relativeTimestamp(for: cachedAt, locale: locale))
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: VAUSpacing.xs)

                if let onRefresh {
                    Button(action: onRefresh) {
                        HStack(spacing: VAUSpacing.xxs) {
                            if isRefreshing {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(VAUType.footnoteMedium)
                            }
                            if let refreshTitle, !refreshTitle.isEmpty {
                                Text(refreshTitle)
                                    .vauTextStyle(.footnoteMedium)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                    .allowsTightening(true)
                            }
                        }
                        .foregroundStyle(palette.accentBlue)
                        .padding(.horizontal, VAUSpacing.xs)
                        .padding(.vertical, VAUSpacing.xxs)
                        .background(palette.subtleBlueFill, in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(isRefreshing)
                }
            }
        }
    }
}
