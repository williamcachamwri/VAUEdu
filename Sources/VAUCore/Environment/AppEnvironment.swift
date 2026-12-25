import Foundation

public struct AppEnvironment: Codable, Hashable, Sendable {
    public let ssoIssuer: URL
    public let ssoClientID: String
    public let ssoRedirectURI: String
    public let bffBaseURL: URL
    public let portalBaseURL: URL
    public let studentPortalBaseURL: URL
    public let mediaBaseURL: URL
    public let libraryBaseURL: URL
    public let libraryWebBaseURL: URL
    public let lmsBaseURL: URL
    public let supportBaseURL: URL
    public let trainingDaysBaseURL: URL
    public let voiceBaseURL: URL
    public let personalProfileWebURL: URL
    public let admissionOnboardingBaseURL: URL
    public let keycloakResetPasswordURL: URL
    public let vrTourURL: URL
    public let degreeLookupURL: URL
    public let studentServicesURL: URL
    public let handbookURL: URL
    public let admission2026URL: URL
    public let admissionMasterURL: URL
    public let examPortalBaseURL: URL
    public let examPortalAPIBaseURL: URL

    public init(
        ssoIssuer: URL,
        ssoClientID: String,
        ssoRedirectURI: String,
        bffBaseURL: URL,
        portalBaseURL: URL,
        studentPortalBaseURL: URL = URL(string: "https://sv.vau.edu.vn")!,
        mediaBaseURL: URL = URL(string: "https://media.vaa.edu.vn")!,
        libraryBaseURL: URL,
        libraryWebBaseURL: URL = URL(string: "https://library.vau.edu.vn")!,
        lmsBaseURL: URL,
        supportBaseURL: URL,
        trainingDaysBaseURL: URL,
        voiceBaseURL: URL,
        personalProfileWebURL: URL,
        admissionOnboardingBaseURL: URL,
        keycloakResetPasswordURL: URL,
        vrTourURL: URL,
        degreeLookupURL: URL,
        studentServicesURL: URL,
        handbookURL: URL,
        admission2026URL: URL,
        admissionMasterURL: URL,
        examPortalBaseURL: URL = URL(string: "https://thi.vau.edu.vn")!,
        examPortalAPIBaseURL: URL = URL(string: "https://thi-api.vau.edu.vn/api/v1")!
    ) {
        self.ssoIssuer = ssoIssuer
        self.ssoClientID = ssoClientID
        self.ssoRedirectURI = ssoRedirectURI
        self.bffBaseURL = bffBaseURL
        self.portalBaseURL = portalBaseURL
        self.studentPortalBaseURL = studentPortalBaseURL
        self.mediaBaseURL = mediaBaseURL
        self.libraryBaseURL = libraryBaseURL
        self.libraryWebBaseURL = libraryWebBaseURL
        self.lmsBaseURL = lmsBaseURL
        self.supportBaseURL = supportBaseURL
        self.trainingDaysBaseURL = trainingDaysBaseURL
        self.voiceBaseURL = voiceBaseURL
        self.personalProfileWebURL = personalProfileWebURL
        self.admissionOnboardingBaseURL = admissionOnboardingBaseURL
        self.keycloakResetPasswordURL = keycloakResetPasswordURL
        self.vrTourURL = vrTourURL
        self.degreeLookupURL = degreeLookupURL
        self.studentServicesURL = studentServicesURL
        self.handbookURL = handbookURL
        self.admission2026URL = admission2026URL
        self.admissionMasterURL = admissionMasterURL
        self.examPortalBaseURL = examPortalBaseURL
        self.examPortalAPIBaseURL = examPortalAPIBaseURL
    }

    public static let production = AppEnvironment(
        ssoIssuer: URL(string: "https://sso.vau.edu.vn/realms/vaa-platform")!,
        ssoClientID: "vaa-portal-app",
        ssoRedirectURI: "vn.vaa.edu.portal://oauth/callback",
        bffBaseURL: URL(string: "https://bff.vau.edu.vn")!,
        portalBaseURL: URL(string: "https://portal.vau.edu.vn")!,
        studentPortalBaseURL: URL(string: "https://sv.vau.edu.vn")!,
        mediaBaseURL: URL(string: "https://media.vaa.edu.vn")!,
        libraryBaseURL: URL(string: "https://dev-library.vau.edu.vn")!,
        libraryWebBaseURL: URL(string: "https://library.vau.edu.vn")!,
        lmsBaseURL: URL(string: "https://lms.vau.edu.vn")!,
        supportBaseURL: URL(string: "https://support.vau.edu.vn")!,
        trainingDaysBaseURL: URL(string: "https://nrl.vau.edu.vn")!,
        voiceBaseURL: URL(string: "https://voice.vau.edu.vn")!,
        personalProfileWebURL: URL(string: "https://portal.vau.edu.vn/personal-profile")!,
        admissionOnboardingBaseURL: URL(string: "https://portal.vau.edu.vn/admission/onboarding")!,
        keycloakResetPasswordURL: URL(string: "https://sso.vau.edu.vn/realms/vaa-platform/login-actions/reset-credentials")!,
        vrTourURL: URL(string: "https://vrtour.vaa.edu.vn/")!,
        degreeLookupURL: URL(string: "https://vbcc.vau.edu.vn/tracuu/index/")!,
        studentServicesURL: URL(string: "https://dichvusinhvien.vau.edu.vn/vi")!,
        handbookURL: URL(string: "https://heyzine.com/flip-book/fa9fad344f.html")!,
        admission2026URL: URL(string: "https://tuyensinhhvhk.vau.edu.vn/")!,
        admissionMasterURL: URL(string: "https://tuyensinh.vau.edu.vn/dang-ky-xet-tuyen-thac-sy.html")!
    )

    public var oidcAuthorizationURL: URL {
        ssoIssuer.appending(path: "protocol/openid-connect/auth")
    }

    public var oidcTokenURL: URL {
        ssoIssuer.appending(path: "protocol/openid-connect/token")
    }

    public var oidcRevokeURL: URL {
        ssoIssuer.appending(path: "protocol/openid-connect/revoke")
    }

    public var oidcLogoutURL: URL {
        ssoIssuer.appending(path: "protocol/openid-connect/logout")
    }

    public var ssoRedirectScheme: String {
        URL(string: ssoRedirectURI)?.scheme ?? "vn.vaa.edu.portal"
    }

    public var lmsLoginURL: URL {
        lmsBaseURL.appending(path: "login/index.php")
    }

    public var trainingDaysPortalURL: URL {
        trainingDaysBaseURL.appending(path: "my/training-days")
    }

    public var voiceFeedbackURL: URL {
        voiceBaseURL.appending(path: "feedback")
    }

    public func lmsCourseURL(courseSectionID: String) -> URL? {
        let trimmed = courseSectionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var components = URLComponents(
            url: lmsBaseURL.appending(path: "course/view.php"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "idnumber", value: trimmed)]
        return components?.url
    }

    public func isAllowedLMSURL(_ url: URL) -> Bool {
        guard url.scheme == "https", url.host == lmsBaseURL.host else {
            return false
        }
        return url.path == "/login/index.php" || url.path == "/course/view.php"
    }

    public func admissionOnboardingURL(encryptedCode: String) -> URL? {
        let trimmed = encryptedCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var components = URLComponents(
            url: admissionOnboardingBaseURL,
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "code", value: trimmed)]
        return components?.url
    }
}
