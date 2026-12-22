import Foundation
import Observation
import VAUCore

@Observable
public final class AppRouter {
    public var selectedTab: AppTab
    public var homePath: [AppRoute] = []
    public var schedulePath: [AppRoute] = []
    public var personalPath: [AppRoute] = []
    public var presentedSheet: AppRoute?

    public init(selectedTab: AppTab = .home) {
        self.selectedTab = selectedTab
    }

    public func path(for tab: AppTab) -> [AppRoute] {
        switch tab {
        case .home:
            homePath
        case .schedule:
            schedulePath
        case .personal:
            personalPath
        }
    }

    public func setPath(_ path: [AppRoute], for tab: AppTab) {
        switch tab {
        case .home:
            homePath = path
        case .schedule:
            schedulePath = path
        case .personal:
            personalPath = path
        }
    }

    public func openRoute(_ route: AppRoute, in tab: AppTab? = nil) {
        let targetTab = tab ?? selectedTab
        selectedTab = targetTab

        var stack = path(for: targetTab)
        if stack.last != route {
            stack.append(route)
            setPath(stack, for: targetTab)
        }
    }

    public func presentSheet(_ route: AppRoute) {
        presentedSheet = route
    }

    public func dismissSheet() {
        presentedSheet = nil
    }

    public func openCampusRoom(_ rawCode: String) {
        let trimmed = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let focusCode: String?
        if trimmed.isEmpty {
            focusCode = nil
        } else if let normalized = RoomCodeNormalizer.normalize(trimmed) {
            focusCode = normalized.canonicalCode
        } else {
            focusCode = trimmed
        }
        openRoute(.campusMap(focusRoom: focusCode))
    }

    public func openPortal(_ destination: WebPortalDestination) {
        openRoute(.webPortal(destination))
    }

    public func popToRoot(tab: AppTab? = nil) {
        let targetTab = tab ?? selectedTab
        setPath([], for: targetTab)
        presentedSheet = nil
    }

    public func resetAll() {
        homePath = []
        schedulePath = []
        personalPath = []
        presentedSheet = nil
        selectedTab = .home
    }
}
