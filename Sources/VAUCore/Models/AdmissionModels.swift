import Foundation

public enum AdmissionProgramGroup: String, Codable, Hashable, Sendable, CaseIterable {
    case undergraduate
    case postgraduate
    case other
    case pilot
}

public struct AdmissionProgram: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let group: AdmissionProgramGroup
    public let code: String
    public let titleKey: String
    public let subtitleKey: String
    public let fallbackTitle: String
    public let fallbackSubtitle: String
    public let degreeLevel: String
    public let detailURL: URL
    public let isFeatured: Bool

    public init(
        id: String,
        group: AdmissionProgramGroup,
        code: String,
        titleKey: String,
        subtitleKey: String,
        fallbackTitle: String,
        fallbackSubtitle: String,
        degreeLevel: String,
        detailURL: URL,
        isFeatured: Bool = false
    ) {
        self.id = id
        self.group = group
        self.code = code
        self.titleKey = titleKey
        self.subtitleKey = subtitleKey
        self.fallbackTitle = fallbackTitle
        self.fallbackSubtitle = fallbackSubtitle
        self.degreeLevel = degreeLevel
        self.detailURL = detailURL
        self.isFeatured = isFeatured
    }
}

public struct AdmissionMethod: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let order: Int
    public let titleKey: String
    public let fallbackDescription: String

    public init(
        id: String,
        order: Int,
        titleKey: String,
        fallbackDescription: String
    ) {
        self.id = id
        self.order = order
        self.titleKey = titleKey
        self.fallbackDescription = fallbackDescription
    }
}

public struct AdmissionCoreValue: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let titleKey: String
    public let subtitleKey: String
    public let fallbackTitle: String
    public let fallbackSubtitle: String
    public let symbolName: String

    public init(
        id: String,
        titleKey: String,
        subtitleKey: String,
        fallbackTitle: String,
        fallbackSubtitle: String,
        symbolName: String
    ) {
        self.id = id
        self.titleKey = titleKey
        self.subtitleKey = subtitleKey
        self.fallbackTitle = fallbackTitle
        self.fallbackSubtitle = fallbackSubtitle
        self.symbolName = symbolName
    }
}

public struct AdmissionContactInfo: Codable, Hashable, Sendable {
    public let schoolName: String
    public let schoolCode: String
    public let hotlineDisplay: String
    public let hotlineDialNumber: String
    public let email: String
    public let address: String

    public init(
        schoolName: String,
        schoolCode: String,
        hotlineDisplay: String,
        hotlineDialNumber: String,
        email: String,
        address: String
    ) {
        self.schoolName = schoolName
        self.schoolCode = schoolCode
        self.hotlineDisplay = hotlineDisplay
        self.hotlineDialNumber = hotlineDialNumber
        self.email = email
        self.address = address
    }

    public var telURL: URL? {
        URL(string: "tel://\(hotlineDialNumber)")
    }
}

public enum AdmissionCatalog: Sendable {
    public static let contact = AdmissionContactInfo(
        schoolName: "Học viện Hàng không Việt Nam - VAU",
        schoolCode: "HHK",
        hotlineDisplay: "028 3844 2239",
        hotlineDialNumber: "02838442239",
        email: "tuyensinh@vau.edu.vn",
        address: "104 Nguyễn Văn Trỗi, Phường Phú Nhuận, TP. Hồ Chí Minh"
    )

    public static let coreValues: [AdmissionCoreValue] = [
        AdmissionCoreValue(
            id: "quality",
            titleKey: "admission.quality",
            subtitleKey: "admission.quality_sub",
            fallbackTitle: "Chất lượng đào tạo chuẩn hàng không",
            fallbackSubtitle: "Chương trình gắn liền thực hành mô phỏng và tiêu chuẩn ICAO.",
            symbolName: "checkmark.seal"
        ),
        AdmissionCoreValue(
            id: "innovation",
            titleKey: "admission.innovation",
            subtitleKey: "admission.innovation_sub",
            fallbackTitle: "Đổi mới sáng tạo và công nghệ",
            fallbackSubtitle: "Ứng dụng hệ thống điều hành bay, AI và kỹ thuật không lưu hiện đại.",
            symbolName: "cpu"
        ),
        AdmissionCoreValue(
            id: "integration",
            titleKey: "admission.integration",
            subtitleKey: "admission.integration_sub",
            fallbackTitle: "Hội nhập quốc tế sâu rộng",
            fallbackSubtitle: "Kết nối mạng lưới hãng hàng không, cảng hàng không và trường đối tác.",
            symbolName: "globe.asia.australia"
        ),
    ]

    public static let methods: [AdmissionMethod] = [
        AdmissionMethod(
            id: "method-1",
            order: 1,
            titleKey: "admission.undergraduate_method_1",
            fallbackDescription: "Xét kết quả kỳ thi tốt nghiệp THPT năm 2026."
        ),
        AdmissionMethod(
            id: "method-2",
            order: 2,
            titleKey: "admission.undergraduate_method_2",
            fallbackDescription: "Xét kết quả học bạ THPT theo tổ hợp môn xét tuyển 2026."
        ),
        AdmissionMethod(
            id: "method-3",
            order: 3,
            titleKey: "admission.undergraduate_method_3",
            fallbackDescription: "Xét kết quả kỳ thi Đánh giá năng lực ĐHQG TP.HCM và ĐHQG Hà Nội."
        ),
        AdmissionMethod(
            id: "method-4",
            order: 4,
            titleKey: "admission.undergraduate_method_4",
            fallbackDescription: "Xét chứng chỉ quốc tế SAT, ACT, IB hoặc A-Level kết hợp tiếng Anh."
        ),
        AdmissionMethod(
            id: "method-5",
            order: 5,
            titleKey: "admission.undergraduate_method_5",
            fallbackDescription: "Xét tuyển thẳng và ưu tiên xét tuyển theo quy chế Bộ GD&ĐT và VAU."
        ),
    ]

    public static let programs: [AdmissionProgram] = [
        AdmissionProgram(
            id: "faculty_it",
            group: .undergraduate,
            code: "7480201",
            titleKey: "admission.faculty_it",
            subtitleKey: "admission.faculty_it_sub",
            fallbackTitle: "Công nghệ thông tin",
            fallbackSubtitle: "Kỹ thuật phần mềm, trí tuệ nhân tạo và hệ thống thông tin hàng không.",
            degreeLevel: "Đại học chính quy",
            detailURL: AppEnvironment.production.admission2026URL,
            isFeatured: true
        ),
        AdmissionProgram(
            id: "faculty_electronics",
            group: .undergraduate,
            code: "7520207",
            titleKey: "admission.faculty_electronics",
            subtitleKey: "admission.faculty_electronics_sub",
            fallbackTitle: "Kỹ thuật Điện tử - Viễn thông",
            fallbackSubtitle: "Thông tin dẫn đường, radar giám sát và hệ thống điện tử tàu bay.",
            degreeLevel: "Đại học chính quy",
            detailURL: AppEnvironment.production.admission2026URL
        ),
        AdmissionProgram(
            id: "faculty_aviation",
            group: .undergraduate,
            code: "7520120",
            titleKey: "admission.faculty_aviation",
            subtitleKey: "admission.faculty_aviation_sub",
            fallbackTitle: "Kỹ thuật & Quản lý hoạt động bay",
            fallbackSubtitle: "Kỹ thuật hàng không, kiểm soát không lưu và khai thác cảng hàng không.",
            degreeLevel: "Đại học chính quy",
            detailURL: AppEnvironment.production.admission2026URL,
            isFeatured: true
        ),
        AdmissionProgram(
            id: "faculty_business",
            group: .undergraduate,
            code: "7340101",
            titleKey: "admission.faculty_business",
            subtitleKey: "admission.faculty_business_sub",
            fallbackTitle: "Quản trị Kinh doanh & Kinh tế Hàng không",
            fallbackSubtitle: "Quản trị vận tải hàng không, logistics và dịch vụ thương mại sân bay.",
            degreeLevel: "Đại học chính quy",
            detailURL: AppEnvironment.production.admission2026URL
        ),
        AdmissionProgram(
            id: "masters_mba",
            group: .postgraduate,
            code: "8340101",
            titleKey: "admission.masters_mba",
            subtitleKey: "admission.masters_mba_sub",
            fallbackTitle: "Thạc sĩ Quản trị Kinh doanh & Kỹ thuật Hàng không",
            fallbackSubtitle: "Chương trình sau đại học định hướng quản trị điều hành và nghiên cứu ứng dụng.",
            degreeLevel: "Sau đại học",
            detailURL: AppEnvironment.production.admissionMasterURL
        ),
        AdmissionProgram(
            id: "parttime",
            group: .other,
            code: "VLVH",
            titleKey: "admission.parttime",
            subtitleKey: "admission.parttime_sub",
            fallbackTitle: "Vừa làm vừa học & Văn bằng 2",
            fallbackSubtitle: "Lịch học linh hoạt buổi tối và cuối tuần cho nhân sự ngành hàng không.",
            degreeLevel: "Hệ linh hoạt",
            detailURL: AppEnvironment.production.admission2026URL
        ),
        AdmissionProgram(
            id: "short_cert",
            group: .other,
            code: "CERT",
            titleKey: "admission.short_cert",
            subtitleKey: "admission.short_cert_sub",
            fallbackTitle: "Chứng chỉ nghiệp vụ hàng không",
            fallbackSubtitle: "An ninh hàng không, tiếp viên, khai thác mặt đất và tiếng Anh ICAO.",
            degreeLevel: "Ngắn hạn",
            detailURL: AppEnvironment.production.admission2026URL
        ),
        AdmissionProgram(
            id: "pilot",
            group: .pilot,
            code: "PILOT",
            titleKey: "admission.pilot",
            subtitleKey: "admission.pilot_sub",
            fallbackTitle: "Đào tạo Phi công thương mại",
            fallbackSubtitle: "Liên kết huấn luyện lý thuyết ATPL và giờ bay thực hành đạt chuẩn quốc tế.",
            degreeLevel: "Chương trình đặc thù",
            detailURL: AppEnvironment.production.admission2026URL,
            isFeatured: true
        ),
    ]

    public static func programs(in group: AdmissionProgramGroup?) -> [AdmissionProgram] {
        guard let group else { return programs }
        return programs.filter { $0.group == group }
    }
}
