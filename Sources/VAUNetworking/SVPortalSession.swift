import Foundation
import VAUCore

public enum SVPortalSession {
    /// Only an explicit verification failure can request another form submission.
    public static func completeLogin(
        _ response: HTTPResponse,
        baseURL: URL,
        storage: HTTPCookieStorage,
        loadDashboard: (URL) async throws -> HTTPResponse
    ) async throws -> String? {
        let finalResponse: HTTPResponse
        switch response.statusCode {
        case 302, 303:
            // Never forward the credentials or follow an arbitrary Location.
            let dashboard = baseURL.appending(path: "dashboard.html")
            guard let location = response.headerValue("Location"),
                  let target = URL(string: location, relativeTo: baseURL)?.absoluteURL,
                  target.scheme == dashboard.scheme, target.host == dashboard.host,
                  target.port == dashboard.port, target.user == nil, target.password == nil,
                  target.path == dashboard.path else {
                throw AuthError.networkError("Cổng sinh viên chuyển hướng ngoài dự kiến. Vui lòng thử lại.")
            }
            finalResponse = try await loadDashboard(dashboard)
            guard finalResponse.statusCode == 200 else {
                throw AuthError.networkError("Không mở được trang sinh viên sau khi đăng nhập (HTTP \(finalResponse.statusCode)).")
            }
        case 200:
            let text = String(decoding: response.body, as: UTF8.self).lowercased()
            if text.contains("invalid captcha") || text.contains("mã xác thực không")
                || text.contains("mã xác nhận không") {
                return nil
            }
            finalResponse = response
        case 401:
            throw AuthError.invalidCredentials
        default:
            throw AuthError.networkError("Cổng sinh viên không thể đăng nhập (HTTP \(response.statusCode)).")
        }

        guard !isLoginPage(finalResponse.body) else {
            throw AuthError.sessionExpired("Cổng sinh viên yêu cầu đăng nhập lại.")
        }
        let registrationURL = baseURL.appending(path: "dang-ky-hoc-phan.html")
        let cookies = (storage.cookies(for: registrationURL) ?? []).filter {
            !$0.value.isEmpty && $0.value.lowercased() != "deleted" && ($0.expiresDate ?? .distantFuture) > Date()
        }
        let header = HTTPCookie.requestHeaderFields(with: cookies)["Cookie"] ?? ""
        if isReusable(header) { return header }

        throw AuthError.networkError("Không tạo được phiên đăng nhập cổng sinh viên. Vui lòng thử lại.")
    }

    static func isLoginPage(_ body: Data) -> Bool {
        let text = String(decoding: body, as: UTF8.self)
        return text.contains("id=\"form-login\"") && text.contains("name=\"UserName\"")
    }

    public static func isReusable(_ header: String) -> Bool {
        let names = Set(header.split(separator: ";").compactMap { segment -> String? in
            let pair = segment.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { return nil }
            let value = pair[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value.lowercased() != "deleted" else { return nil }
            return pair[0].trimmingCharacters(in: .whitespacesAndNewlines)
        })
        return names.contains("ASC.AUTH") && names.contains("ASP.NET_SessionId")
    }
}
