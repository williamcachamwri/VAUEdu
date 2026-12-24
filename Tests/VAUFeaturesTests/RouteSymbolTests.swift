import Testing
import VAUCore
@testable import VAUFeatures
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@MainActor
struct RouteSymbolTests {
    @Test func shortcutsMatchAcademicSymbols() {
        #expect(AppRoute.grades.navigationSymbol == "chart.bar")
        #expect(AppRoute.attendance.navigationSymbol == "checkmark.circle")
        #expect(AppRoute.disciplineResults.navigationSymbol == "medal")
        let items = UtilitiesGridView.defaultItems
        #expect(items.count == 10)
        #expect(Set(items.map(\.systemImage)).count == items.count)
        for item in items {
            #expect(item.systemImage == item.route.navigationSymbol)
            #expect(!item.systemImage.hasSuffix(".fill"))
        }
    }

    @Test func navigationSymbolsExistOnThePlatform() {
        let routes: [AppRoute] = [
            .grades, .attendance, .disciplineResults, .surveys, .tuition,
            .courseRegistration, .semesterProgressSchedule, .library, .news,
            .notificationInbox, .campusMap(focusRoom: nil), .admissionsDirectory, .fullProfile,
            .gpaWhatIf, .libraryReader(bookID: ""), .libraryBookDetail(bookID: ""),
            .settingsDetail(.reminders), .settingsDetail(.bellSchedule), .settingsDetail(.about),
            .settingsDetail(.faq), .settingsDetail(.guide), .webPortal(.trainingDays),
            .webPortal(.examPortal), .webPortal(.support), .webPortal(.voice),
            .webPortal(.degreeLookup), .webPortal(.studentServices), .webPortal(.handbook),
            .webPortal(.lms(courseID: nil)), .webPortal(.profileConfirmation),
            .webPortal(.admissionOnboarding(encryptedCode: "")), .webPortal(.vrTour),
            .webPortal(.keycloakPasswordReset)
        ]
        for route in routes {
            let name = route.navigationSymbol
            #if canImport(UIKit)
            #expect(UIImage(systemName: name) != nil, "Missing SF Symbol: \(name)")
            #elseif canImport(AppKit)
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil,
                    "Missing SF Symbol: \(name)")
            #endif
        }
    }
}
