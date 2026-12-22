import Foundation
import Testing
import VAUCore

@Suite("AppEnvironment")
struct AppEnvironmentTests {
    @Test func productionEndpointsMatchVerifiedHosts() {
        let env = AppEnvironment.production

        #expect(env.ssoIssuer.absoluteString == "https://sso.vau.edu.vn/realms/vaa-platform")
        #expect(env.ssoClientID == "vaa-portal-app")
        #expect(env.ssoRedirectURI == "vn.vaa.edu.portal://oauth/callback")
        #expect(env.ssoRedirectScheme == "vn.vaa.edu.portal")
        #expect(env.bffBaseURL.absoluteString == "https://bff.vau.edu.vn")
        #expect(env.portalBaseURL.absoluteString == "https://portal.vau.edu.vn")
        #expect(env.mediaBaseURL.absoluteString == "https://media.vaa.edu.vn")
        #expect(env.libraryBaseURL.absoluteString == "https://dev-library.vau.edu.vn")
        #expect(env.lmsBaseURL.absoluteString == "https://lms.vau.edu.vn")
        #expect(env.supportBaseURL.absoluteString == "https://support.vau.edu.vn")
        #expect(env.trainingDaysBaseURL.absoluteString == "https://nrl.vau.edu.vn")
        #expect(env.voiceBaseURL.absoluteString == "https://voice.vau.edu.vn")
        #expect(env.personalProfileWebURL.absoluteString == "https://portal.vau.edu.vn/personal-profile")
        #expect(env.admissionOnboardingBaseURL.absoluteString == "https://portal.vau.edu.vn/admission/onboarding")
        #expect(
            env.keycloakResetPasswordURL.absoluteString
                == "https://sso.vau.edu.vn/realms/vaa-platform/login-actions/reset-credentials"
        )
        #expect(env.vrTourURL.absoluteString == "https://vrtour.vaa.edu.vn/")
        #expect(env.degreeLookupURL.absoluteString == "https://vbcc.vau.edu.vn/tracuu/index/")
        #expect(env.studentServicesURL.absoluteString == "https://dichvusinhvien.vau.edu.vn/vi")
        #expect(env.handbookURL.absoluteString == "https://heyzine.com/flip-book/fa9fad344f.html")
        #expect(env.admission2026URL.absoluteString == "https://tuyensinhhvhk.vau.edu.vn/")
        #expect(
            env.admissionMasterURL.absoluteString
                == "https://tuyensinh.vau.edu.vn/dang-ky-xet-tuyen-thac-sy.html"
        )
    }

    @Test func derivesKeycloakOIDCEndpointsFromIssuer() {
        let env = AppEnvironment.production

        #expect(
            env.oidcAuthorizationURL.absoluteString
                == "https://sso.vau.edu.vn/realms/vaa-platform/protocol/openid-connect/auth"
        )
        #expect(
            env.oidcTokenURL.absoluteString
                == "https://sso.vau.edu.vn/realms/vaa-platform/protocol/openid-connect/token"
        )
        #expect(
            env.oidcRevokeURL.absoluteString
                == "https://sso.vau.edu.vn/realms/vaa-platform/protocol/openid-connect/revoke"
        )
        #expect(
            env.oidcLogoutURL.absoluteString
                == "https://sso.vau.edu.vn/realms/vaa-platform/protocol/openid-connect/logout"
        )
    }

    @Test func constructsAndValidatesLMSCourseURLs() throws {
        let env = AppEnvironment.production

        #expect(env.lmsCourseURL(courseSectionID: "   ") == nil)

        let url = try #require(env.lmsCourseURL(courseSectionID: " 010100123401 "))
        #expect(url.absoluteString == "https://lms.vau.edu.vn/course/view.php?idnumber=010100123401")
        #expect(env.isAllowedLMSURL(url))
        #expect(env.isAllowedLMSURL(env.lmsLoginURL))

        let badHost = try #require(URL(string: "https://evil.example.com/course/view.php?idnumber=1"))
        let badPath = try #require(URL(string: "https://lms.vau.edu.vn/admin/index.php"))
        let badScheme = try #require(URL(string: "http://lms.vau.edu.vn/login/index.php"))
        #expect(!env.isAllowedLMSURL(badHost))
        #expect(!env.isAllowedLMSURL(badPath))
        #expect(!env.isAllowedLMSURL(badScheme))
    }

    @Test func constructsAdmissionOnboardingURLWithEncryptedCode() throws {
        let env = AppEnvironment.production

        #expect(env.admissionOnboardingURL(encryptedCode: " \n ") == nil)

        let url = try #require(env.admissionOnboardingURL(encryptedCode: "abc123_DEF-9"))
        #expect(
            url.absoluteString
                == "https://portal.vau.edu.vn/admission/onboarding?code=abc123_DEF-9"
        )
    }
}
