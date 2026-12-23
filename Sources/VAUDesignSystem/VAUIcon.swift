import SwiftUI

/// The academic shortcuts and list rows define the icon hierarchy across VAU.
/// Inline symbols keep their surrounding text size and semantic foreground color.
public struct VAUIcon: View {
    private let name: String
    private let role: Role

    public enum Role: Sendable {
        case inline
        case shortcut
        case row
        case destructiveRow
        case disclosure
    }

    nonisolated public init(_ name: String, role: Role = .inline) {
        self.name = name
        self.role = role
    }

    public static var disclosure: Self { Self("chevron.right", role: .disclosure) }

    public var body: some View {
        Image(systemName: name)
            .symbolRenderingMode(.monochrome)
            .modifier(IconStyle(role: role))
    }
}

private struct IconStyle: ViewModifier {
    @Environment(\.vauPalette) private var palette
    let role: VAUIcon.Role

    func body(content: Content) -> some View {
        switch role {
        case .inline:
            content.fontWeight(.medium)
        case .shortcut:
            content
                .symbolVariant(.fill)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(palette.accentBlue)
                .frame(height: 25)
                .accessibilityHidden(true)
        case .row, .destructiveRow:
            content
                .symbolVariant(.none)
                .font(.body.weight(.medium))
                .foregroundStyle(role == .destructiveRow ? palette.danger : palette.secondaryInk)
                .frame(width: 24)
                .accessibilityHidden(true)
        case .disclosure:
            content
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.tertiaryInk)
                .accessibilityHidden(true)
        }
    }
}
