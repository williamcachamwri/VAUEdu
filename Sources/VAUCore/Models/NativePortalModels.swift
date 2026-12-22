import Foundation

public enum NativePortalScope: String, Codable, Hashable, Sendable, CaseIterable {
    case trainingDays = "nrl"
    case support = "support"
    case voice = "voice"
    case studentServices = "dvsv"
}

// MARK: - 1. Ngày rèn luyện (nrl.vau.edu.vn)

public struct TrainingAcademicTerm: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let yearRange: String
    public let semester: String

    public init(id: String, yearRange: String, semester: String) {
        self.id = id
        self.yearRange = yearRange
        self.semester = semester
    }

    public var displayLabel: String {
        let semLabel: String = switch semester.uppercased() {
        case "SEMESTER_1", "HK1", "1": "HK1"
        case "SEMESTER_2", "HK2", "2": "HK2"
        case "SEMESTER_3", "HK3", "3": "HK3"
        default: semester
        }
        return "\(semLabel) (\(yearRange))"
    }
}

public struct TrainingDayRecord: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let days: Double
    public let termLabel: String?
    public let termID: String?
    public let category: String?
    public let location: String?
    public let dateText: String?
    public let status: String?

    public init(
        id: String,
        title: String,
        days: Double,
        termLabel: String? = nil,
        termID: String? = nil,
        category: String? = nil,
        location: String? = nil,
        dateText: String? = nil,
        status: String? = nil
    ) {
        self.id = id
        self.title = title
        self.days = days
        self.termLabel = termLabel
        self.termID = termID
        self.category = category
        self.location = location
        self.dateText = dateText
        self.status = status
    }
}

public struct TrainingEventItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let description: String?
    public let location: String?
    public let startAt: Date?
    public let endAt: Date?
    public let status: String
    public let trainingDays: Double?
    public let capacity: Int?
    public let registeredCount: Int?
    public let isRegistered: Bool

    public init(
        id: String,
        title: String,
        description: String? = nil,
        location: String? = nil,
        startAt: Date? = nil,
        endAt: Date? = nil,
        status: String = "OPEN",
        trainingDays: Double? = nil,
        capacity: Int? = nil,
        registeredCount: Int? = nil,
        isRegistered: Bool = false
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.location = location
        self.startAt = startAt
        self.endAt = endAt
        self.status = status
        self.trainingDays = trainingDays
        self.capacity = capacity
        self.registeredCount = registeredCount
        self.isRegistered = isRegistered
    }
}

public struct TrainingDaysOverview: Codable, Hashable, Sendable {
    public let totalDays: Double
    public let requiredDays: Double
    public let records: [TrainingDayRecord]
    public let registrations: [TrainingEventItem]
    public let events: [TrainingEventItem]
    public let terms: [TrainingAcademicTerm]
    public let isAuthenticated: Bool

    public init(
        totalDays: Double = 0,
        requiredDays: Double = 15,
        records: [TrainingDayRecord] = [],
        registrations: [TrainingEventItem] = [],
        events: [TrainingEventItem] = [],
        terms: [TrainingAcademicTerm] = [],
        isAuthenticated: Bool = false
    ) {
        self.totalDays = totalDays
        self.requiredDays = max(1, requiredDays)
        self.records = records
        self.registrations = registrations
        self.events = events
        self.terms = terms
        self.isAuthenticated = isAuthenticated
    }

    public var completionFraction: Double {
        min(max(totalDays / max(1, requiredDays), 0), 1)
    }
}

// MARK: - 2. Tra cứu văn bằng (vbcc.vau.edu.vn)

public struct DegreeLookupCaptchaSession: Sendable {
    public let cookieHeader: String
    public let imageData: Data

    public init(cookieHeader: String, imageData: Data) {
        self.cookieHeader = cookieHeader
        self.imageData = imageData
    }
}

public struct DegreeLookupRecord: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let fields: [DegreeField]

    public struct DegreeField: Codable, Hashable, Sendable, Identifiable {
        public var id: String { "\(label)-\(value)" }
        public let label: String
        public let value: String

        public init(label: String, value: String) {
            self.label = label
            self.value = value
        }
    }

    public init(id: String, fields: [DegreeField]) {
        self.id = id
        self.fields = fields
    }

    public var primaryTitle: String {
        fields.first(where: { $0.label.lowercased().contains("họ") || $0.label.lowercased().contains("tên") })?.value
            ?? fields.first?.value
            ?? "Văn bằng"
    }

    public var certificateCode: String? {
        fields.first(where: {
            let l = $0.label.lowercased()
            return l.contains("số hiệu") || l.contains("số vào sổ") || l.contains("mã")
        })?.value
    }
}

public struct DegreeLookupResult: Equatable, Sendable {
    public let records: [DegreeLookupRecord]
    public let serverMessage: String?

    public init(records: [DegreeLookupRecord], serverMessage: String? = nil) {
        self.records = records
        self.serverMessage = serverMessage
    }
}

// MARK: - 3. Dịch vụ sinh viên (dichvusinhvien.vau.edu.vn)

public struct StudentServiceGroup: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let slug: String
    public let name: String
    public let description: String?
    public let services: [StudentServiceItem]

    public init(id: String, slug: String, name: String, description: String? = nil, services: [StudentServiceItem]) {
        self.id = id
        self.slug = slug
        self.name = name
        self.description = description
        self.services = services
    }
}

public struct StudentServiceItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let code: String
    public let slug: String
    public let name: String
    public let description: String?
    public let iconName: String?
    public let feeAmount: Double
    public let feeCurrency: String
    public let paymentRequired: Bool
    public let canSubmit: Bool
    public let isOpen: Bool
    public let isComingSoon: Bool
    public let requiresRequestFiles: Bool
    public let requiredFields: [String]
    public let maxSubmissions: Int?

    public init(
        id: String,
        code: String,
        slug: String,
        name: String,
        description: String? = nil,
        iconName: String? = nil,
        feeAmount: Double = 0,
        feeCurrency: String = "VND",
        paymentRequired: Bool = false,
        canSubmit: Bool = true,
        isOpen: Bool = true,
        isComingSoon: Bool = false,
        requiresRequestFiles: Bool = false,
        requiredFields: [String] = [],
        maxSubmissions: Int? = nil
    ) {
        self.id = id
        self.code = code
        self.slug = slug
        self.name = name
        self.description = description
        self.iconName = iconName
        self.feeAmount = feeAmount
        self.feeCurrency = feeCurrency
        self.paymentRequired = paymentRequired
        self.canSubmit = canSubmit
        self.isOpen = isOpen
        self.isComingSoon = isComingSoon
        self.requiresRequestFiles = requiresRequestFiles
        self.requiredFields = requiredFields
        self.maxSubmissions = maxSubmissions
    }
}

public struct StudentServiceFormField: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let label: String
    public let type: String
    public let required: Bool
    public let placeholder: String?
    public let options: [String]

    public init(
        id: String,
        name: String,
        label: String,
        type: String = "text",
        required: Bool = false,
        placeholder: String? = nil,
        options: [String] = []
    ) {
        self.id = id
        self.name = name
        self.label = label
        self.type = type
        self.required = required
        self.placeholder = placeholder
        self.options = options
    }
}

public struct StudentServiceApplication: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let code: String
    public let serviceName: String
    public let status: String
    public let createdAt: Date?
    public let updatedAt: Date?
    public let note: String?

    public init(
        id: String,
        code: String,
        serviceName: String,
        status: String,
        createdAt: Date? = nil,
        updatedAt: Date? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.code = code
        self.serviceName = serviceName
        self.status = status
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.note = note
    }
}

// MARK: - 5. Tiếng nói của bạn (voice.vau.edu.vn)

public struct PortalDepartment: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let description: String?
    public let showOnFeedback: Bool

    public init(id: String, name: String, description: String? = nil, showOnFeedback: Bool = true) {
        self.id = id
        self.name = name
        self.description = description
        self.showOnFeedback = showOnFeedback
    }
}

public struct VoiceFeedbackTopic: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let description: String?

    public init(id: String, name: String, description: String? = nil) {
        self.id = id
        self.name = name
        self.description = description
    }
}

public struct VoiceTrendingEntry: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let count: Int
    public let kind: String

    public init(id: String, name: String, count: Int, kind: String) {
        self.id = id
        self.name = name
        self.count = count
        self.kind = kind
    }
}

public struct VoiceSidebarSummary: Codable, Hashable, Sendable {
    public let weekNewCount: Int
    public let weekRespondedCount: Int
    public let weekResponseRate: Double
    public let trending: [VoiceTrendingEntry]

    public init(
        weekNewCount: Int = 0,
        weekRespondedCount: Int = 0,
        weekResponseRate: Double = 0,
        trending: [VoiceTrendingEntry] = []
    ) {
        self.weekNewCount = weekNewCount
        self.weekRespondedCount = weekRespondedCount
        self.weekResponseRate = weekResponseRate
        self.trending = trending
    }
}

public struct VoiceFeedbackReply: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let authorLabel: String
    public let content: String
    public let createdAt: Date?
    public let isOfficialDepartment: Bool

    public init(
        id: String,
        authorLabel: String,
        content: String,
        createdAt: Date? = nil,
        isOfficialDepartment: Bool = false
    ) {
        self.id = id
        self.authorLabel = authorLabel
        self.content = content
        self.createdAt = createdAt
        self.isOfficialDepartment = isOfficialDepartment
    }
}

public struct VoiceFeedbackPost: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let authorLabel: String
    public let content: String
    public let createdAt: Date?
    public let departmentNames: [String]
    public let topicNames: [String]
    public let replyCount: Int
    public var totalReactions: Int
    public var myReaction: String?
    public let slaTone: String?
    public let slaLabel: String?
    public let replies: [VoiceFeedbackReply]

    public init(
        id: String,
        authorLabel: String,
        content: String,
        createdAt: Date? = nil,
        departmentNames: [String] = [],
        topicNames: [String] = [],
        replyCount: Int = 0,
        totalReactions: Int = 0,
        myReaction: String? = nil,
        slaTone: String? = nil,
        slaLabel: String? = nil,
        replies: [VoiceFeedbackReply] = []
    ) {
        self.id = id
        self.authorLabel = authorLabel
        self.content = content
        self.createdAt = createdAt
        self.departmentNames = departmentNames
        self.topicNames = topicNames
        self.replyCount = replyCount
        self.totalReactions = totalReactions
        self.myReaction = myReaction
        self.slaTone = slaTone
        self.slaLabel = slaLabel
        self.replies = replies
    }
}

public struct VoiceFeedbackPage: Codable, Hashable, Sendable {
    public let items: [VoiceFeedbackPost]
    public let page: Int
    public let totalPages: Int
    public let total: Int

    public init(items: [VoiceFeedbackPost], page: Int, totalPages: Int, total: Int) {
        self.items = items
        self.page = max(1, page)
        self.totalPages = max(1, totalPages)
        self.total = max(0, total)
    }

    public var hasNextPage: Bool { page < totalPages }
}

// MARK: - 6. Trung tâm hỗ trợ (support.vau.edu.vn)

public struct SupportTag: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let colorHex: String?
    public let departmentID: String?

    public init(id: String, name: String, colorHex: String? = nil, departmentID: String? = nil) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.departmentID = departmentID
    }
}

public struct SupportTicketMessage: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let authorName: String
    public let content: String
    public let createdAt: Date?
    public let isStaff: Bool

    public init(id: String, authorName: String, content: String, createdAt: Date? = nil, isStaff: Bool = false) {
        self.id = id
        self.authorName = authorName
        self.content = content
        self.createdAt = createdAt
        self.isStaff = isStaff
    }
}

public struct SupportTicketItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let code: String
    public let title: String
    public let description: String?
    public let status: String
    public let priority: String?
    public let departmentName: String?
    public let createdAt: Date?
    public let updatedAt: Date?
    public let messages: [SupportTicketMessage]

    public init(
        id: String,
        code: String,
        title: String,
        description: String? = nil,
        status: String,
        priority: String? = nil,
        departmentName: String? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil,
        messages: [SupportTicketMessage] = []
    ) {
        self.id = id
        self.code = code
        self.title = title
        self.description = description
        self.status = status
        self.priority = priority
        self.departmentName = departmentName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
    }
}
