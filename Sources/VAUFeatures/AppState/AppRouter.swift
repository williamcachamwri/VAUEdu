import Foundation
import Observation
import VAUCore

@Observable
public final class AppRouter {
    public var selectedTab: AppTab
    private(set) var homeScoreSource: AppRoute?
    public var homePath: [AppRoute] = []
    public var schedulePath: [AppRoute] = []
    public var personalPath: [AppRoute] = []
    public var presentedSheet: AppRoute?
    public var pendingNotificationTarget: NotificationNavigationTarget?
    public var requestedExamPortalTab: ExamPortalInitialTab?
    public var requestedScheduleDate: Date?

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
            if path.isEmpty { homeScoreSource = nil }
        case .schedule:
            schedulePath = path
        case .personal:
            personalPath = path
        }
    }

    func openHomeScore(_ score: HomeScore) {
        homeScoreSource = score.route
        openRoute(score.route, in: .home)
    }

    func openHomeLMS(courseID: String? = nil) {
        let route: AppRoute = .webPortal(.lms(courseID: courseID))
        if courseID == nil {
            homeScoreSource = route
        }
        openRoute(route, in: .home)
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

    public func enqueueNotificationTarget(_ target: NotificationNavigationTarget) {
        pendingNotificationTarget = target
    }

    public func consumePendingNotification(lmsFeed: LMSFeed? = nil) {
        guard let target = pendingNotificationTarget else { return }
        pendingNotificationTarget = nil
        presentedSheet = nil

        switch target {
        case let .schedule(date):
            requestedScheduleDate = date
            setPath([], for: .schedule)
            selectedTab = .schedule

        case let .lms(courseIdentifier, preferTasksTab):
            if courseIdentifier == nil {
                lmsFeed?.requestedHubTab = preferTasksTab ? .tasks : nil
                lmsFeed?.requestedTaskFilterRaw = preferTasksTab ? "pending" : nil
            } else {
                lmsFeed?.requestedHubTab = nil
                lmsFeed?.requestedTaskFilterRaw = nil
            }
            selectedTab = .home
            setPath([.webPortal(.lms(courseID: courseIdentifier))], for: .home)

        case let .examPortal(tab):
            requestedExamPortalTab = tab
            selectedTab = .personal
            setPath([.webPortal(.examPortal)], for: .personal)

        case let .news(articleID):
            selectedTab = .home
            if let articleID, !articleID.isEmpty {
                setPath([.newsDetail(articleID: articleID)], for: .home)
            } else {
                setPath([.news], for: .home)
            }

        case .tuition:
            selectedTab = .home
            setPath([.tuition], for: .home)
        }
    }

    public func resetAll() {
        homePath = []
        homeScoreSource = nil
        schedulePath = []
        personalPath = []
        presentedSheet = nil
        pendingNotificationTarget = nil
        requestedExamPortalTab = nil
        requestedScheduleDate = nil
        selectedTab = .home
    }
}
