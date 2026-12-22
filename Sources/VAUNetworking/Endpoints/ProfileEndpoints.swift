import Foundation
import VAUCore

public struct ProfileEndpoints: Sendable {
    public let environment: AppEnvironment
    public let client: AuthenticatedHTTPClient

    public init(
        environment: AppEnvironment = .production,
        client: AuthenticatedHTTPClient
    ) {
        self.environment = environment
        self.client = client
    }

    public func fetchSummaryProfile() async throws -> StudentSummaryProfile {
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/user/get-summary-profile",
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for summary profile")
        }
        return parseSummary(from: dict)
    }

    public func fetchFullProfile() async throws -> StudentFullProfile {
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/user/profile",
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for full profile")
        }
        return parseFullProfile(from: dict)
    }

    public func fetchAvatarData() async throws -> Data? {
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/user/image",
            headers: ["Accept": "application/json, image/*"]
        )
        let response = try await client.execute(request)
        guard !response.body.isEmpty else { return nil }

        let contentType = response.headerValue("Content-Type")?.lowercased() ?? ""
        if contentType.hasPrefix("image/") || Self.looksLikeBinaryImage(response.body) {
            return response.body
        }

        let isJSONPayload = contentType.contains("json")
            || (try? JSONSerialization.jsonObject(with: response.body, options: [.fragmentsAllowed])) != nil

        if isJSONPayload {
            let extractedText: String?
            if let (payload, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body) {
                extractedText = Self.extractAvatarText(from: payload)
            } else if let rawString = try? JSONSerialization.jsonObject(
                with: response.body,
                options: [.fragmentsAllowed]
            ) as? String {
                extractedText = rawString
            } else {
                extractedText = nil
            }
            guard let extractedText else { return nil }
            return try await resolveAvatarText(extractedText)
        }

        if let rawText = String(data: response.body, encoding: .utf8) {
            return try await resolveAvatarText(rawText)
        }
        return response.body
    }

    public func fetchProfileConfirmationStatus() async throws -> ProfileConfirmationStatus {
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/personal-profile/me",
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for profile confirmation status")
        }

        let confirmed = JSONExtract.bool(dict, keys: ["isConfirmed", "is_confirmed", "confirmed"]) ?? false
        let urlString = JSONExtract.string(dict, keys: ["confirmationUrl", "profileUrl", "url"])
        let url = urlString.flatMap(URL.init(string:)) ?? environment.personalProfileWebURL
        return ProfileConfirmationStatus(isConfirmed: confirmed, confirmationURL: url)
    }

    private func parseSummary(from dict: [String: Any]) -> StudentSummaryProfile {
        StudentSummaryProfile(
            studentCode: JSONExtract.string(dict, keys: ["studentCode", "studentId", "maSinhVien", "code"]) ?? "--",
            fullName: JSONExtract.string(dict, keys: ["studentName", "fullName", "hoTen", "name"]) ?? "",
            className: JSONExtract.string(dict, keys: ["className", "tenLop", "lop"]) ?? "",
            major: JSONExtract.string(dict, keys: ["major", "majorName", "tenNganh", "nganhHoc"]) ?? "",
            faculty: JSONExtract.string(dict, keys: ["faculty", "facultyName", "tenKhoa", "khoa"]) ?? "",
            dateOfBirth: JSONExtract.string(dict, keys: ["birthDate", "dateOfBirth", "ngaySinh"]),
            avatarBase64: JSONExtract.string(dict, keys: ["avatarBase64", "avatar", "image", "imageBase64", "avatarData"]),
            academicStatus: JSONExtract.string(dict, keys: ["academicStatus", "studentStatusName", "trangThaiHocTap", "status"])
        )
    }

    private func parseFullProfile(from dict: [String: Any]) -> StudentFullProfile {
        let summaryDict = JSONExtract.object(dict, keys: ["summary"]) ?? dict
        let basicDict = JSONExtract.object(dict, keys: ["basic", "basicInfo"]) ?? dict
        let idDict = JSONExtract.object(dict, keys: ["identityCard", "identityCardInfo"]) ?? dict
        let academicDict = JSONExtract.object(dict, keys: ["academic", "academicInfo"]) ?? dict
        let advisorDict = JSONExtract.object(dict, keys: ["advisor", "advisorInfo"]) ?? dict
        let contactDict = JSONExtract.object(dict, keys: ["contact", "contactInfo"]) ?? dict
        let bankDict = JSONExtract.object(dict, keys: ["bank", "bankInfo"]) ?? dict
        let insuranceDict = JSONExtract.object(dict, keys: ["insurance", "insuranceInfo"]) ?? dict
        let youthDict = JSONExtract.object(dict, keys: ["youthPolicy", "youthPolicyInfo"]) ?? dict
        let entranceDict = JSONExtract.object(dict, keys: ["entranceScore", "entranceScoreInfo"]) ?? dict

        let summary = parseSummary(from: summaryDict)

        let basic = BasicInfo(
            studentID: JSONExtract.string(basicDict, keys: ["studentID", "studentId", "studentCode", "maSinhVien"]) ?? summary.studentCode,
            status: JSONExtract.string(basicDict, keys: ["status", "studentStatusName", "academicStatus"]) ?? (summary.academicStatus ?? ""),
            gender: JSONExtract.string(basicDict, keys: ["gender", "sex", "gioiTinh"]) ?? "",
            dateOfBirth: JSONExtract.string(basicDict, keys: ["dateOfBirth", "birthDate", "ngaySinh"]) ?? (summary.dateOfBirth ?? ""),
            birthplace: JSONExtract.string(basicDict, keys: ["birthplace", "placeOfBirth", "noiSinh"]) ?? "",
            nativePlace: JSONExtract.string(basicDict, keys: ["nativePlace", "queQuan"]) ?? "",
            classRole: JSONExtract.string(basicDict, keys: ["classRole", "classOfficerRole", "chucVuLop"]),
            ethnicity: JSONExtract.string(basicDict, keys: ["ethnicity", "danToc"]),
            religion: JSONExtract.string(basicDict, keys: ["religion", "tonGiao"]),
            nationality: JSONExtract.string(basicDict, keys: ["nationality", "quocTich"])
        )

        let identityCard = IdentityCardInfo(
            identityNumber: JSONExtract.string(idDict, keys: ["identityNumber", "identityCardNumber", "cccd", "cmnd"]) ?? "",
            issuedDate: JSONExtract.string(idDict, keys: ["issuedDate", "identityCardIssueDate", "ngayCap"]),
            issuedPlace: JSONExtract.string(idDict, keys: ["issuedPlace", "identityCardIssuePlace", "noiCap"])
        )

        let academic = AcademicInfo(
            level: JSONExtract.string(academicDict, keys: ["level", "educationLevel", "bacDaoTao"]) ?? "",
            courseYear: JSONExtract.string(academicDict, keys: ["courseYear", "khoaHoc", "academicCourse"]) ?? "",
            major: JSONExtract.string(academicDict, keys: ["major", "majorName", "tenNganh"]) ?? summary.major,
            specialization: JSONExtract.string(academicDict, keys: ["specialization", "chuyenNganh"]),
            faculty: JSONExtract.string(academicDict, keys: ["faculty", "facultyName", "tenKhoa"]) ?? summary.faculty,
            secondMajor: JSONExtract.string(academicDict, keys: ["secondMajor", "secondMajorName", "nganh2"]),
            className: JSONExtract.string(academicDict, keys: ["className", "tenLop"]) ?? summary.className,
            campus: JSONExtract.string(academicDict, keys: ["campus", "campusName", "coSo"]) ?? "",
            trainingType: JSONExtract.string(academicDict, keys: ["trainingType", "trainingTypeName", "loaiHinhDaoTao"]) ?? ""
        )

        let advisor = AdvisorInfo(
            homeroomTeacherName: JSONExtract.string(advisorDict, keys: ["homeroomTeacherName", "gvcnName"]),
            homeroomTeacherPhone: JSONExtract.string(advisorDict, keys: ["homeroomTeacherPhone", "gvcnPhone"]),
            academicAdvisorName: JSONExtract.string(advisorDict, keys: ["academicAdvisorName", "cvhtName"]),
            academicAdvisorPhone: JSONExtract.string(advisorDict, keys: ["academicAdvisorPhone", "cvhtPhone"])
        )

        let contact = ContactInfo(
            phone: JSONExtract.string(contactDict, keys: ["phone", "phoneNumber", "soDienThoai"]),
            email: JSONExtract.string(contactDict, keys: ["email", "schoolEmail"]),
            secondaryEmail: JSONExtract.string(contactDict, keys: ["secondaryEmail", "personalEmail"]),
            contactAddress: JSONExtract.string(contactDict, keys: ["contactAddress", "currentAddress", "diaChiLienHe"]),
            permanentAddress: JSONExtract.string(contactDict, keys: ["permanentAddress", "hoKhauThuongTru"])
        )

        let bank = BankInfo(
            accountNumber: JSONExtract.string(bankDict, keys: ["accountNumber", "bankAccountNumber", "soTaiKhoan"]),
            accountHolderName: JSONExtract.string(bankDict, keys: ["accountHolderName", "bankAccountHolder", "chuTaiKhoan"]),
            bankName: JSONExtract.string(bankDict, keys: ["bankName", "tenNganHang"]),
            branchName: JSONExtract.string(bankDict, keys: ["branchName", "bankBranch", "chiNhanh"])
        )

        let insurance = InsuranceInfo(
            socialInsuranceCode: JSONExtract.string(insuranceDict, keys: ["socialInsuranceCode", "maBHXH"]),
            healthInsuranceCode: JSONExtract.string(insuranceDict, keys: ["healthInsuranceCode", "maBHYT"]),
            healthInsuranceValidFrom: JSONExtract.string(insuranceDict, keys: ["healthInsuranceValidFrom", "bhytTuNgay"]),
            healthInsuranceValidTo: JSONExtract.string(insuranceDict, keys: ["healthInsuranceValidTo", "bhytDenNgay"]),
            registeredHospital: JSONExtract.string(insuranceDict, keys: ["registeredHospital", "noiKhamChuaBenh"])
        )

        let youthPolicy = YouthPolicyInfo(
            youthUnionJoinDate: JSONExtract.string(youthDict, keys: ["youthUnionJoinDate", "ngayVaoDoan"]),
            priorityCategory: JSONExtract.string(youthDict, keys: ["priorityCategory", "doiTuongUuTien"]),
            region: JSONExtract.string(youthDict, keys: ["region", "khuVuc"]),
            policyCategory: JSONExtract.string(youthDict, keys: ["policyCategory", "doiTuongChinhSach"])
        )

        let entranceScore = EntranceScoreInfo(
            totalScore: JSONExtract.string(entranceDict, keys: ["totalScore", "entranceTotalScore", "tongDiemTrungTuyen"]),
            academicRanking: JSONExtract.string(entranceDict, keys: ["academicRanking", "xepLoaiHocLuc"]),
            highSchoolName: JSONExtract.string(entranceDict, keys: ["highSchoolName", "truongTHPT"]),
            graduationYear: JSONExtract.string(entranceDict, keys: ["graduationYear", "namTotNghiep"])
        )

        let relationObjects = JSONExtract.objectArray(dict, keys: ["familyRelations", "family", "quanHeGiaDinh"]) ?? []
        let familyRelations = relationObjects.enumerated().map { index, item in
            FamilyRelation(
                id: JSONExtract.string(item, keys: ["id"]) ?? "fam-\(index + 1)",
                relationType: JSONExtract.string(item, keys: ["relationTypeName", "relationType", "quanHe"]) ?? "",
                fullName: JSONExtract.string(item, keys: ["fullName", "hoTen", "name"]) ?? "",
                yearOfBirth: JSONExtract.string(item, keys: ["yearOfBirth", "birthYear", "namSinh"]),
                occupation: JSONExtract.string(item, keys: ["occupation", "job", "ngheNghiep"]),
                phone: JSONExtract.string(item, keys: ["phone", "phoneNumber", "soDienThoai"])
            )
        }

        return StudentFullProfile(
            summary: summary,
            basic: basic,
            identityCard: identityCard,
            academic: academic,
            advisor: advisor,
            contact: contact,
            bank: bank,
            insurance: insurance,
            youthPolicy: youthPolicy,
            entranceScore: entranceScore,
            familyRelations: familyRelations
        )
    }

    private static let avatarStringKeys = [
        "image", "avatar", "avatarBase64", "imageBase64", "base64", "base64Image",
        "fileBase64", "imageData", "fileData", "content", "data",
        "avatarUrl", "imageUrl", "url",
    ]

    private static func extractAvatarText(from payload: Any) -> String? {
        if let direct = payload as? String {
            let trimmed = direct.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let dict = payload as? [String: Any] {
            if let value = JSONExtract.string(dict, keys: avatarStringKeys) {
                return value
            }
            for nestedKey in ["data", "file", "avatar", "image"] {
                if let nested = dict[nestedKey] as? [String: Any],
                   let value = JSONExtract.string(nested, keys: avatarStringKeys)
                {
                    return value
                }
            }
        }
        return nil
    }

    private func resolveAvatarText(_ raw: String) async throws -> Data? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("\""), trimmed.hasSuffix("\""), trimmed.count >= 2 {
            trimmed = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !trimmed.isEmpty else { return nil }

        if let remoteURL = resolveAvatarURL(from: trimmed) {
            let imageRequest = HTTPRequest(
                url: remoteURL,
                method: .get,
                headers: ["Accept": "image/*"]
            )
            let imageResponse: HTTPResponse
            if remoteURL.host?.lowercased() == environment.portalBaseURL.host?.lowercased() {
                imageResponse = try await client.execute(imageRequest)
            } else {
                imageResponse = try await client.client.execute(imageRequest)
            }
            guard !imageResponse.body.isEmpty else { return nil }
            return imageResponse.body
        }

        return decodeBase64Image(trimmed)
    }

    private func resolveAvatarURL(from raw: String) -> URL? {
        let lower = raw.lowercased()
        guard !lower.hasPrefix("data:") else { return nil }
        if lower.hasPrefix("https://") || lower.hasPrefix("http://") {
            return URL(string: raw)
        }
        if raw.hasPrefix("/") || lower.hasPrefix("media/") || lower.hasPrefix("uploads/") {
            let path = raw.hasPrefix("/") ? String(raw.dropFirst()) : raw
            if path.lowercased().hasPrefix("media/") {
                return environment.mediaBaseURL.appending(path: path)
            }
            return environment.portalBaseURL.appending(path: path)
        }
        return nil
    }

    private func decodeBase64Image(_ raw: String) -> Data? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let payload: String
        if let commaIndex = trimmed.firstIndex(of: ","), trimmed.lowercased().hasPrefix("data:") {
            payload = String(trimmed[trimmed.index(after: commaIndex)...])
        } else {
            payload = trimmed
        }
        var normalized = payload
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
            .filter { !$0.isWhitespace }
        let remainder = normalized.count % 4
        if remainder != 0 {
            normalized.append(String(repeating: "=", count: 4 - remainder))
        }
        guard let decoded = Data(base64Encoded: normalized, options: .ignoreUnknownCharacters),
              !decoded.isEmpty
        else {
            return nil
        }
        return decoded
    }

    private static func looksLikeBinaryImage(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(12))
        guard bytes.count >= 4 else { return false }
        // JPEG (FF D8 FF), PNG (89 50 4E 47), GIF (47 49 46 38), WebP (RIFF....WEBP)
        if bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF { return true }
        if bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 { return true }
        if bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38 { return true }
        if bytes.count >= 12,
           bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
           bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50
        {
            return true
        }
        return false
    }
}
