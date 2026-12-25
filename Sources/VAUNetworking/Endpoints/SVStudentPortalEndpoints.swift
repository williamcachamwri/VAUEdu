import Foundation
import os
import VAUCore

/// Direct client for `sv.vau.edu.vn` (đăng ký học phần + chương trình khung).
/// Uses the single app session established by `PlatformBridge.acquirePortalCookieHeader(for: .studentPortal, ...)`.
public struct SVStudentPortalEndpoints: Sendable {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "SVStudentPortalEndpoints"
    )

    public typealias CookieProvider = @Sendable (_ forceRefresh: Bool) async throws -> String?

    public enum SVError: Error, LocalizedError, Equatable, Sendable {
        case unauthorized(String)
        case rejected(String)
        case unavailable(String)

        public var errorDescription: String? {
            switch self {
            case let .unauthorized(msg), let .rejected(msg), let .unavailable(msg): msg
            }
        }
    }

    public let environment: AppEnvironment
    public let client: HTTPClient
    public let cookieProvider: CookieProvider

    public init(
        environment: AppEnvironment = .production,
        client: HTTPClient = HTTPClient(),
        platformBridge: any PlatformBridge
    ) {
        self.init(environment: environment, client: client) { force in
            try await platformBridge.acquirePortalCookieHeader(for: .studentPortal, forceRefresh: force)
        }
    }

    public init(
        environment: AppEnvironment = .production,
        client: HTTPClient = HTTPClient(),
        cookieProvider: @escaping CookieProvider
    ) {
        self.environment = environment
        self.client = client
        self.cookieProvider = cookieProvider
    }

    // MARK: - Page data

    /// Reads `/dang-ky-hoc-phan.html` for available registration terms.
    public func fetchRegistrationPage() async throws -> [SVSemesterOption] {
        let data = try await send(method: .get, path: "/dang-ky-hoc-phan.html", refererPath: "/dashboard.html")
        let html = decodeHTML(data)
        let options = SVStudentPortalParser.parseSemesterOptions(html)
        guard !options.isEmpty else {
            throw SVError.unavailable("Không tải được danh sách đợt đăng ký học phần từ sv.vau.edu.vn.")
        }
        return options
    }

    public func checkRegistrationWindow(semesterID: String) async throws -> SVWindowCheck {
        let data = try await sendForm(
            "/SinhVienDangKy/CheckDotChoPhepDangKy",
            params: [
                "param[IDDotDangKy]": semesterID,
                "param[IsCheckThoiGianDangKyOnline]": "False",
            ]
        )
        guard let check = SVStudentPortalParser.parseWindowCheck(data) else {
            throw SVError.unavailable("Không kiểm tra được trạng thái đợt đăng ký.")
        }
        return check
    }

    public func fetchRegistrableCourses(
        semesterID: String,
        registrationType: SVRegistrationType
    ) async throws -> [SVCourseOption] {
        let data = try await sendForm(
            "/SinhVienDangKy/MonHocPhanChoDangKy",
            params: [
                "param[IDDotDangKy]": semesterID,
                "param[IDLoaiDangKy]": "\(registrationType.rawValue)",
            ]
        )
        return SVStudentPortalParser.parseCourseOptions(decodeHTML(data))
    }

    public func fetchClassSections(
        semesterID: String,
        course: SVCourseOption,
        onlyConflictFree: Bool = false,
        registrationType: SVRegistrationType
    ) async throws -> [SVClassSection] {
        let data = try await sendForm(
            "/SinhVienDangKy/LopHocPhanChoDangKy",
            params: [
                "param[IDDotDangKy]": semesterID,
                "param[MaMonHoc]": course.subjectCode,
                "param[DSHocPhanDuocHoc]": course.courseCodes.joined(separator: ","),
                "param[IsLHPKhongTrungLich]": onlyConflictFree ? "true" : "false",
                "param[LoaiDKHP]": "\(registrationType.rawValue)",
                "param[MaMonCha]": course.masterCourseCode ?? "",
            ]
        )
        return SVStudentPortalParser.parseClassSections(decodeHTML(data))
    }

    public func fetchClassSectionDetail(
        guid: String,
        masterCourseCode: String? = nil
    ) async throws -> SVClassSectionDetail {
        let data = try await sendForm(
            "/SinhVienDangKy/ChiTietLopHocPhanChoDangKy",
            params: [
                "param[GuidIDLopHocPhan]": guid,
                "param[MaMonCha]": masterCourseCode ?? "",
            ]
        )
        return SVStudentPortalParser.parseClassSectionDetail(
            decodeHTML(data),
            guid: guid,
            masterCourseCode: masterCourseCode
        )
    }

    public func fetchEnrolledCourses(
        semesterID: String,
        registrationType: SVRegistrationType
    ) async throws -> SVEnrollmentSummary {
        let data = try await sendForm(
            "/SinhVienDangKy/HocPhanDaDangKy",
            params: [
                "param[IDDotDangKy]": semesterID,
                "param[IDLoaiDangKy]": "\(registrationType.rawValue)",
            ]
        )
        return SVStudentPortalParser.parseEnrollmentSummary(decodeHTML(data))
    }

    public func fetchEnrollmentSchedule(guid: String) async throws -> [SVScheduleSlot] {
        let data = try await sendForm(
            "/SinhVienDangKy/GetChiTietLichHoc",
            params: ["param[GuidIDLopHocPhan]": guid]
        )
        return SVStudentPortalParser.parseScheduleSlots(decodeHTML(data))
    }

    // MARK: - Mutations

    @discardableResult
    public func enroll(
        semesterID: String,
        registrationType: SVRegistrationType,
        classGUID: String,
        practiceGroup: Int? = nil,
        masterCourseCode: String? = nil
    ) async throws -> String? {
        var params: [String: String] = [
            "param[IDDotDangKy]": semesterID,
            "param[IDLoaiDangKy]": "\(registrationType.rawValue)",
            "param[GuidIDLopHocPhan]": classGUID,
            "param[MaMonCha]": masterCourseCode ?? "",
        ]
        if let practiceGroup {
            params["param[IDNhomThucHanh]"] = "\(practiceGroup)"
        }
        let data = try await send(
            method: .post,
            path: "/dang-ky-hoc-phan.html",
            refererPath: "/dang-ky-hoc-phan.html",
            formParams: params
        )
        return try parseMutationResult(data, fallback: "Đăng ký học phần thành công.")
    }

    @discardableResult
    public func cancel(
        enrollmentID: String,
        enrollmentGUID: String
    ) async throws -> String? {
        let data = try await sendForm(
            "/SinhVienDangKy/HuyDangKyHocPhan",
            params: [
                "param[IDDangKyHocPhan]": enrollmentID,
                "param[GuidIDDangKyLopHocPhan]": enrollmentGUID,
            ]
        )
        return try parseMutationResult(data, fallback: "Đã hủy đăng ký học phần.")
    }

    // MARK: - Framework Program

    public func fetchFrameworkProgram(
        classID: String = "EeXkhJQ-lwA-ICXIpTnSVA"
    ) async throws -> SVFrameworkProgram {
        let data = try await sendForm(
            "/SinhVien/ChuongTrinhKhung_TheoLop",
            params: ["pIDLopHoc": classID],
            refererPath: "/chuong-trinh-khung.html"
        )
        let program = SVStudentPortalParser.parseFrameworkProgram(decodeHTML(data))
        guard !program.semesters.isEmpty else {
            throw SVError.unavailable("Không tải được chương trình khung đào tạo.")
        }
        return program
    }

    // MARK: - Transport

    private func sendForm(
        _ path: String,
        params: [String: String],
        refererPath: String = "/dang-ky-hoc-phan.html"
    ) async throws -> Data {
        try await send(
            method: .post,
            path: path,
            refererPath: refererPath,
            formParams: params
        )
    }

    private func send(
        method: HTTPMethod,
        path: String,
        refererPath: String,
        formParams: [String: String]? = nil
    ) async throws -> Data {
        let origin = environment.studentPortalBaseURL
            .absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let body = formParams.map { formEncode($0) }
        var base = try HTTPRequest.make(
            baseURL: environment.studentPortalBaseURL,
            path: path,
            method: method,
            headers: [
                "Accept": "*/*",
                "X-Requested-With": "XMLHttpRequest",
                "Origin": origin,
                "Referer": origin + refererPath,
            ],
            body: body,
            timeoutInterval: 25,
            followRedirects: false
        )
        if body != nil {
            base.headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
        }
        base.handleCookies = false

        for attempt in 0..<2 {
            try Task.checkCancellation()
            guard let cookie = try await cookieProvider(attempt > 0), !cookie.isEmpty else {
                throw SVError.unauthorized("Phiên đăng nhập sv.vau.edu.vn đã hết hạn. Vui lòng đăng nhập lại.")
            }
            let request = base.withHeader("Cookie", value: cookie)
            do {
                let response = try await client.executeRaw(request)
                if response.statusCode == 401 || isLoginRedirect(response) {
                    if attempt == 0 { continue }
                    throw SVError.unauthorized("Phiên đăng nhập sv.vau.edu.vn đã hết hạn. Vui lòng đăng nhập lại.")
                }
                guard (200..<300).contains(response.statusCode) else {
                    throw SVError.unavailable("Cổng sv.vau.edu.vn tạm thời không phản hồi (HTTP \(response.statusCode)).")
                }
                if SVPortalSession.isLoginPage(response.body) {
                    if attempt == 0 { continue }
                    throw SVError.unauthorized("Phiên đăng nhập sv.vau.edu.vn đã hết hạn. Vui lòng đăng nhập lại.")
                }
                return response.body
            } catch HTTPError.redirectBlocked(_, let location) where attempt == 0 {
                if location?.contains("sinh-vien-dang-nhap") == true {
                    continue
                }
                throw SVError.unavailable("Cổng sv.vau.edu.vn chuyển hướng bất thường. Vui lòng thử lại.")
            }
        }
        throw SVError.unauthorized("Phiên đăng nhập sv.vau.edu.vn đã hết hạn. Vui lòng đăng nhập lại.")
    }

    private func isLoginRedirect(_ response: HTTPResponse) -> Bool {
        guard (300..<400).contains(response.statusCode) else { return false }
        return response.headerValue("Location")?.contains("sinh-vien-dang-nhap") == true
    }

    private func decodeHTML(_ data: Data) -> String {
        String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? String(decoding: data, as: UTF8.self)
    }

    private func formEncode(_ params: [String: String]) -> Data {
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "+&="))
        let encoded = params.sorted { $0.key < $1.key }.compactMap { key, value -> String? in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(encoded.utf8)
    }

    private func parseMutationResult(_ data: Data, fallback: String) throws -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return fallback
        }
        let code = (object["Code"] as? String) ?? ""
        let message = object["Message"] as? String
        let exception = object["ExceptionMessage"] as? String
        if code == "00" {
            return message?.isEmpty == true ? fallback : (message ?? fallback)
        }
        let detail = exception?.isEmpty == false ? exception : (message?.isEmpty == false ? message : nil)
        throw SVError.rejected(detail ?? "Thao tác không thành công. Vui lòng thử lại.")
    }
}
