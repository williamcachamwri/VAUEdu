import VAUCore
import VAUDesignSystem

extension AppRoute {
    /// Use the base SF Symbol everywhere. The presentation role chooses its variant.
    nonisolated var navigationSymbol: String {
        switch self {
        case .grades, .semesterGrades: "chart.bar"
        case .gpaWhatIf: "slider.horizontal.3"
        case .attendance: "checkmark.circle"
        case .disciplineResults: "medal"
        case .surveys: "checklist"
        case .tuition: "creditcard"
        case .courseRegistration: "checklist.unchecked"
        case .semesterProgressSchedule: "calendar.badge.clock"
        case .news, .newsDetail: "newspaper"
        case .notificationInbox: "bell"
        case .library: "books.vertical"
        case .libraryBookDetail: "book.closed"
        case .libraryReader: "book.pages"
        case .campusMap: "map"
        case .fullProfile: "person.text.rectangle"
        case .admissionsDirectory: "airplane.departure"
        case .settingsDetail(let destination):
            switch destination {
            case .reminders: "bell.badge"
            case .bellSchedule: "clock"
            case .about: "building.columns"
            case .faq: "questionmark.circle"
            case .guide: "book.pages"
            }
        case .webPortal(let destination):
            switch destination {
            case .lms: "graduationcap"
            case .trainingDays: "flag"
            case .examPortal: "checklist.checked"
            case .support: "lifepreserver"
            case .voice: "bubble.left.and.text.bubble.right"
            case .profileConfirmation: "person.badge.shield.checkmark"
            case .admissionOnboarding: "airplane.departure"
            case .degreeLookup: "doc.text.magnifyingglass"
            case .studentServices: "building.columns"
            case .handbook: "book.closed"
            case .vrTour: "view.3d"
            case .keycloakPasswordReset: "lock"
            case .external: "safari"
            }
        }
    }
}

extension FlightHeading {
    init(_ title: String, route: AppRoute) {
        self.init(title, symbol: route.navigationSymbol)
    }
}
