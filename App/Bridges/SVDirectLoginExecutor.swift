import Foundation
import os
import VAUCore
import VAUCrypto
import VAUNetworking
import VAUStorage

/// Pure-HTTP direct login for `sv.vau.edu.vn` (đăng nhập + mã xác thực + khóa riêng).
/// Reuses the app's single stored password — the student never sees a second login prompt.
nonisolated enum SVDirectLoginExecutor {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "SVDirectLoginExecutor"
    )

    private static let userAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
    private static let maxCaptchaAttempts = 6

    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    static func signIn(
        credentials: ExternalWebCredentials,
        environment: AppEnvironment
    ) async throws -> String {
        let username = credentials.username.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = credentials.password
        guard !username.isEmpty, !password.isEmpty else {
            throw AuthError.sessionExpired("Vui lòng đăng nhập lại bằng mật khẩu để kết nối sv.vau.edu.vn.")
        }

        let base = environment.studentPortalBaseURL
        let loginURL = base.appending(path: "sinh-vien-dang-nhap.html")
        let captchaURL = base.appending(path: "WebCommon/GetCaptcha")
        let keyURL = base.appending(path: "Common/GetPrivateKey")

        var lastError = "Không thể đăng nhập vào cổng sinh viên sv.vau.edu.vn."

        for attempt in 0..<maxCaptchaAttempts {
            try Task.checkCancellation()
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.httpShouldSetCookies = true
            config.httpCookieAcceptPolicy = .always
            let session = URLSession(configuration: config, delegate: NoRedirectDelegate(), delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }

            guard let storage = session.configuration.httpCookieStorage else {
                throw AuthError.networkError("Không khởi tạo được kho cookie phiên.")
            }

            // 1. Login page → __RequestVerificationToken + anti-forgery cookies
            let page = try await send(
                session,
                request: makeRequest(url: loginURL, method: "GET")
            )
            guard let html = String(data: page.body, encoding: .utf8) ?? String(data: page.body, encoding: .isoLatin1),
                  let token = firstCapture(
                      in: html,
                      pattern: #"name="__RequestVerificationToken"[^>]*value="([^"]+)""#
                  ) ?? firstCapture(
                      in: html,
                      pattern: #"value="([^"]+)"[^>]*name="__RequestVerificationToken""#
                  )
            else {
                throw AuthError.sessionExpired("Không tải được trang đăng nhập sv.vau.edu.vn.")
            }

            // 2. Solve the CAPTCHA on-device
            var captchaText = ""
            if attempt > 0 {
                try? await Task.sleep(nanoseconds: UInt64(250_000_000) * UInt64(attempt))
            }
            var captchaComponents = URLComponents(url: captchaURL, resolvingAgainstBaseURL: false)!
            captchaComponents.queryItems = [URLQueryItem(name: "r", value: "\(Double.random(in: 0..<1))")]
            let captchaReq = makeRequest(
                url: captchaComponents.url!,
                method: "GET",
                extraHeaders: [
                    "Accept": "image/avif,image/webp,image/apng,image/*,*/*;q=0.8",
                    "Referer": loginURL.absoluteString,
                ]
            )
            let captchaResp = try await send(session, request: captchaReq)
            captchaText = SVCaptchaSolver.solve(imageData: captchaResp.body) ?? ""
            guard captchaText.count >= 4 else {
                lastError = "Không đọc được mã xác thực. Đang thử lại…"
                continue
            }

            // 3. Server-provided per-username private key
            var keyComponents = URLComponents(url: keyURL, resolvingAgainstBaseURL: false)!
            keyComponents.queryItems = [URLQueryItem(name: "salt", value: username)]
            let keyReq = makeRequest(
                url: keyComponents.url!,
                method: "GET",
                extraHeaders: [
                    "Accept": "*/*",
                    "X-Requested-With": "XMLHttpRequest",
                    "Referer": loginURL.absoluteString,
                ]
            )
            let keyResp = try await send(session, request: keyReq)
            let privateKeyHex = (String(data: keyResp.body, encoding: .utf8) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            guard !privateKeyHex.isEmpty else {
                lastError = "Không lấy được khóa đăng nhập sv.vau.edu.vn."
                continue
            }

            let encryptedPassword: String
            do {
                encryptedPassword = try SVPortalEncryptor.encryptPassword(
                    password,
                    privateKeyHex: privateKeyHex
                )
            } catch {
                throw AuthError.sessionExpired("Không thể mã hóa thông tin đăng nhập.")
            }

            // 4. Submit once and complete any dashboard redirect with a GET.
            let fields: [(String, String)] = [
                ("__RequestVerificationToken", token),
                ("SSOData", ""),
                ("UserName", username),
                ("Password", encryptedPassword),
                ("IsSinhVienDaTotNghiep", "false"),
                ("Captcha", captchaText),
            ]
            let body = formEncode(fields)
            let postReq = makeRequest(
                url: loginURL,
                method: "POST",
                extraHeaders: [
                    "Accept": "*/*",
                    "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
                    "X-Requested-With": "XMLHttpRequest",
                    "Origin": base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")),
                    "Referer": loginURL.absoluteString,
                ],
                body: body
            )
            let response = try await send(session, request: postReq)
            logger.debug("Student portal login HTTP \(response.statusCode, privacy: .public)")
            let header = try await SVPortalSession.completeLogin(response, baseURL: base, storage: storage) { url in
                let request = makeRequest(url: url, method: "GET", extraHeaders: ["Referer": loginURL.absoluteString])
                let page = try await send(session, request: request)
                logger.debug("Student dashboard HTTP \(page.statusCode, privacy: .public)")
                return page
            }
            if let header { return header }
            lastError = "Mã xác thực không khớp. Vui lòng thử lại."
        }

        throw AuthError.networkError(lastError)
    }

    private static func makeRequest(
        url: URL,
        method: String,
        extraHeaders: [String: String] = [:],
        body: Data? = nil
    ) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("vi-VN,vi;q=0.9,en-US;q=0.8,en;q=0.7", forHTTPHeaderField: "Accept-Language")
        for (key, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.httpBody = body
        return request
    }

    private static func send(_ session: URLSession, request: URLRequest) async throws -> HTTPResponse {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw HTTPError.nonHTTPResponse }
        let location = http.value(forHTTPHeaderField: "Location")
        return HTTPResponse(
            statusCode: http.statusCode,
            headers: location.map { ["Location": $0] } ?? [:],
            body: data,
            url: http.url
        )
    }

    private static func formEncode(_ fields: [(String, String)]) -> Data {
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "+&="))
        let encoded = fields.compactMap { key, value -> String? in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(encoded.utf8)
    }

    private static func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text)
        else { return nil }
        return String(text[range])
    }
}
