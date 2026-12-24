import Foundation
import Testing
import VAUCore

@Suite("PlatformContracts")
struct PlatformContractsTests {
    @Test func webPortalDestinationsResolveExpectedURLsAndSSOFlags() throws {
        let env = AppEnvironment.production

        let courseURL = try #require(WebPortalDestination.lms(courseID: "CS204").resolvedURL(using: env))
        #expect(courseURL.absoluteString == "https://lms.vau.edu.vn/course/view.php?idnumber=CS204")
        #expect(WebPortalDestination.lms(courseID: "CS204").requiresKeycloakAutoLogin)

        let lmsRoot = try #require(WebPortalDestination.lms(courseID: nil).resolvedURL(using: env))
        #expect(lmsRoot.absoluteString == "https://lms.vau.edu.vn/login/index.php")

        let admission = WebPortalDestination.admissionOnboarding(encryptedCode: "encToken_1")
        #expect(
            admission.resolvedURL(using: env)?.absoluteString
                == "https://portal.vau.edu.vn/admission/onboarding?code=encToken_1"
        )
        #expect(admission.requiresKeycloakAutoLogin)

        #expect(!WebPortalDestination.vrTour.requiresKeycloakAutoLogin)
        #expect(!WebPortalDestination.keycloakPasswordReset.requiresKeycloakAutoLogin)
        #expect(
            WebPortalDestination.keycloakPasswordReset.resolvedURL(using: env)?.absoluteString
                == "https://sso.vau.edu.vn/realms/vaa-platform/login-actions/reset-credentials"
        )
    }

    @Test func cacheEnvelopeAndSecurityReportPreserveFreshnessAndBlockingRules() throws {
        let now = Date(timeIntervalSince1970: 1_766_400_000)
        let fresh = CacheEnvelope.fresh("payload", at: now)
        let stale = CacheEnvelope.cached("payload", cachedAt: now, note: "offline")

        #expect(!fresh.isStale)
        #expect(stale.isStale)
        #expect(stale.sourceNote == "offline")

        let encoded = try JSONEncoder().encode(stale)
        let decoded = try JSONDecoder().decode(CacheEnvelope<String>.self, from: encoded)
        #expect(decoded == stale)

        let advisoryFinding = SecurityFinding(
            id: "f1",
            kind: .jailbreakPath,
            severity: .advisory,
            detail: "dev"
        )
        let blockingFinding = SecurityFinding(
            id: "f2",
            kind: .sandboxWriteViolation,
            severity: .blocking,
            detail: "write"
        )

        #expect(!DeviceSecurityReport(findings: [blockingFinding], isStrictBlockingEnabled: false).shouldBlock)
        #expect(!DeviceSecurityReport(findings: [advisoryFinding], isStrictBlockingEnabled: true).shouldBlock)
        #expect(DeviceSecurityReport(findings: [blockingFinding], isStrictBlockingEnabled: true).shouldBlock)
    }

    @Test func notificationNavigationTargetRoundTripsAllRoutesAndLegacyPayloads() {
        let targetDate = Date(timeIntervalSince1970: 1_800_000_000)
        let cases: [NotificationNavigationTarget] = [
            .schedule(date: targetDate),
            .schedule(date: nil),
            .lms(courseIdentifier: "010151100307", preferTasksTab: false),
            .lms(courseIdentifier: nil, preferTasksTab: true),
            .examPortal(tab: .schedule),
            .examPortal(tab: .register),
            .news(articleID: "news-42"),
            .tuition,
        ]
        for expected in cases {
            let encoded = expected.userInfoDictionary()
            let decoded = NotificationNavigationTarget(userInfo: encoded)
            #expect(decoded == expected)
        }

        // Legacy fallback payloads without `vau_nav_kind`
        let legacySchedule = NotificationNavigationTarget(userInfo: ["class_start_timestamp": targetDate.timeIntervalSince1970])
        #expect(legacySchedule == .schedule(date: targetDate))

        let legacyLMS = NotificationNavigationTarget(userInfo: ["lms_deadline_id": "assign-10"])
        #expect(legacyLMS == .lms(courseIdentifier: nil, preferTasksTab: true))
    }
}
