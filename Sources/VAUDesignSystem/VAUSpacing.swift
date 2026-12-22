import CoreFoundation

nonisolated public enum VAUSpacing {
    public static let xxs: CGFloat = 4
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 20
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32

    public static let scale: [CGFloat] = [xxs, xs, sm, md, lg, xl, xxl]

    public static let tightGap: CGFloat = xs
    public static let itemGap: CGFloat = sm
    public static let cardPadding: CGFloat = md
    public static let screenHorizontal: CGFloat = md
    public static let sectionGap: CGFloat = xl
}

nonisolated public enum VAURadius {
    public static let compact: CGFloat = 8
    public static let control: CGFloat = 12
    public static let card: CGFloat = 16
    public static let pill: CGFloat = 999
    public static let hairline: CGFloat = 0.5
}
