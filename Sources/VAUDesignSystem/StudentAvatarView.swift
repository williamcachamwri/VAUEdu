import Foundation
import SwiftUI
import VAUCore

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public struct StudentAvatarView: View {
    @Environment(\.vauPalette) private var palette

    private let imageData: Data?
    private let fullName: String
    private let size: CGFloat

    public init(
        imageData: Data?,
        fullName: String,
        size: CGFloat = 48
    ) {
        self.imageData = imageData
        self.fullName = fullName
        self.size = size
    }

    public var body: some View {
        Group {
            if let image = Self.decodeImage(from: imageData) {
                image
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                ZStack {
                    palette.elevatedSurface
                    Text(Self.initials(from: fullName))
                        .font(.system(size: max(11, size * 0.36), weight: .semibold, design: .default))
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            Circle()
                .strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
        }
        .accessibilityHidden(true)
    }

    nonisolated public static func initials(from fullName: String) -> String {
        let parts = fullName.split(whereSeparator: \.isWhitespace)
        let first = parts.first?.first.map(String.init) ?? "V"
        let last = parts.count > 1 ? parts.last?.first.map(String.init) ?? "" : ""
        return (first + last).uppercased()
    }

    nonisolated public static func decodeBase64(_ raw: String?) -> Data? {
        guard let raw else { return nil }
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        if cleaned.hasPrefix("\""), cleaned.hasSuffix("\""), cleaned.count >= 2 {
            cleaned = String(cleaned.dropFirst().dropLast())
        }
        if let commaIndex = cleaned.firstIndex(of: ","), cleaned.lowercased().hasPrefix("data:") {
            cleaned = String(cleaned[cleaned.index(after: commaIndex)...])
        }
        var normalized = cleaned
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
            .filter { !$0.isWhitespace }
        let remainder = normalized.count % 4
        if remainder != 0 {
            normalized.append(String(repeating: "=", count: 4 - remainder))
        }
        guard let data = Data(base64Encoded: normalized, options: .ignoreUnknownCharacters),
              !data.isEmpty
        else {
            return nil
        }
        return data
    }

    private static func decodeImage(from data: Data?) -> Image? {
        guard let data, !data.isEmpty else { return nil }
        #if canImport(UIKit)
        guard let uiImage = UIImage(data: data) else { return nil }
        return Image(uiImage: uiImage)
        #elseif canImport(AppKit)
        guard let nsImage = NSImage(data: data) else { return nil }
        return Image(nsImage: nsImage)
        #else
        return nil
        #endif
    }
}
