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

public struct TrainingEventSession: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let sessionSlot: Int
    public let date: Date?
    public let startTime: Date?
    public let endTime: Date?
    public let capacity: Int?
    public let registrationCount: Int

    public var isFull: Bool {
        guard let capacity, capacity > 0 else { return false }
        return registrationCount >= capacity
    }

    public init(
        id: String,
        sessionSlot: Int,
        date: Date? = nil,
        startTime: Date? = nil,
        endTime: Date? = nil,
        capacity: Int? = nil,
        registrationCount: Int = 0
    ) {
        self.id = id
        self.sessionSlot = sessionSlot
        self.date = date
        self.startTime = startTime
        self.endTime = endTime
        self.capacity = capacity
        self.registrationCount = registrationCount
    }
}

public struct TrainingSessionAttendance: Codable, Hashable, Sendable, Identifiable {
    public var id: String { sessionID }
    public let sessionID: String
    public let checkinAt: Date?
    public let checkoutAt: Date?

    public init(sessionID: String, checkinAt: Date? = nil, checkoutAt: Date? = nil) {
        self.sessionID = sessionID
        self.checkinAt = checkinAt
        self.checkoutAt = checkoutAt
    }
}

public struct TrainingEventRegistrationInfo: Codable, Hashable, Sendable {
    public let id: String?
    public let registeredSessionIDs: [String]
    public let attendances: [TrainingSessionAttendance]

    public var checkedInCount: Int {
        attendances.filter { $0.checkinAt != nil }.count
    }

    public var checkedOutCount: Int {
        attendances.filter { $0.checkoutAt != nil }.count
    }

    public init(
        id: String? = nil,
        registeredSessionIDs: [String] = [],
        attendances: [TrainingSessionAttendance] = []
    ) {
        self.id = id
        self.registeredSessionIDs = registeredSessionIDs
        self.attendances = attendances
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
    public let checkedInAt: Date?
    public let checkedOutAt: Date?

    public init(
        id: String,
        title: String,
        days: Double,
        termLabel: String? = nil,
        termID: String? = nil,
        category: String? = nil,
        location: String? = nil,
        dateText: String? = nil,
        status: String? = nil,
        checkedInAt: Date? = nil,
        checkedOutAt: Date? = nil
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
        self.checkedInAt = checkedInAt
        self.checkedOutAt = checkedOutAt
    }
}

public struct TrainingImportedSource: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let days: Double
    public let termLabel: String?
    public let note: String?

    public init(
        id: String,
        title: String,
        days: Double,
        termLabel: String? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.title = title
        self.days = days
        self.termLabel = termLabel
        self.note = note
    }
}

public struct TrainingEventItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let description: String?
    public let imageURL: URL?
    public let location: String?
    public let registrationOpenAt: Date?
    public let registrationCloseAt: Date?
    public let startAt: Date?
    public let endAt: Date?
    public let status: String
    public let displayStatus: String?
    public let trainingDays: Double?
    public let capacity: Int?
    public let registeredCount: Int?
    public let isFull: Bool
    public let canRegister: Bool
    public let requiresCheckout: Bool
    public let oneSessionPerStudent: Bool
    public let academicTermID: String?
    public let academicTermLabel: String?
    public let isRegistered: Bool
    public let sessions: [TrainingEventSession]
    public let myRegistration: TrainingEventRegistrationInfo?

    public var resolvedDisplayStatus: String {
        if let displayStatus, !displayStatus.isEmpty {
            return displayStatus
        }
        let now = Date()
        let upper = status.uppercased()
        if upper == "ARCHIVED" { return "archived" }
        if upper == "DRAFT" { return "draft" }
        if upper == "FINISHED" || (endAt.map { $0 < now } ?? false) { return "finished" }
        if startAt.map({ $0 <= now }) ?? false { return "ongoing" }
        if upper == "CLOSED" { return "registration_closed" }
        if let open = registrationOpenAt, let close = registrationCloseAt {
            if open <= now && now <= close { return "registration_open" }
            if now < open { return "registration_upcoming" }
            return "registration_closed"
        }
        return upper == "OPEN" ? "registration_open" : "registration_closed"
    }

    public init(
        id: String,
        title: String,
        description: String? = nil,
        imageURL: URL? = nil,
        location: String? = nil,
        registrationOpenAt: Date? = nil,
        registrationCloseAt: Date? = nil,
        startAt: Date? = nil,
        endAt: Date? = nil,
        status: String = "OPEN",
        displayStatus: String? = nil,
        trainingDays: Double? = nil,
        capacity: Int? = nil,
        registeredCount: Int? = nil,
        isFull: Bool = false,
        canRegister: Bool = false,
        requiresCheckout: Bool = false,
        oneSessionPerStudent: Bool = false,
        academicTermID: String? = nil,
        academicTermLabel: String? = nil,
        isRegistered: Bool = false,
        sessions: [TrainingEventSession] = [],
        myRegistration: TrainingEventRegistrationInfo? = nil
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.imageURL = imageURL
        self.location = location
        self.registrationOpenAt = registrationOpenAt
        self.registrationCloseAt = registrationCloseAt
        self.startAt = startAt
        self.endAt = endAt
        self.status = status
        self.displayStatus = displayStatus
        self.trainingDays = trainingDays
        self.capacity = capacity
        self.registeredCount = registeredCount
        self.isFull = isFull
        self.canRegister = canRegister
        self.requiresCheckout = requiresCheckout
        self.oneSessionPerStudent = oneSessionPerStudent
        self.academicTermID = academicTermID
        self.academicTermLabel = academicTermLabel
        self.isRegistered = isRegistered
        self.sessions = sessions
        self.myRegistration = myRegistration
    }
}

public struct TrainingDaysOverview: Codable, Hashable, Sendable {
    public let totalDays: Double
    public let pointsFromEvents: Double
    public let importedPoints: Double
    public let requiredDays: Double
    public let checkedInCount: Int
    public let notCheckedInCount: Int
    public let records: [TrainingDayRecord]
    public let importedSources: [TrainingImportedSource]
    public let registrations: [TrainingEventItem]
    public let events: [TrainingEventItem]
    public let terms: [TrainingAcademicTerm]
    public let isAuthenticated: Bool

    public init(
        totalDays: Double = 0,
        pointsFromEvents: Double = 0,
        importedPoints: Double = 0,
        requiredDays: Double = 15,
        checkedInCount: Int = 0,
        notCheckedInCount: Int = 0,
        records: [TrainingDayRecord] = [],
        importedSources: [TrainingImportedSource] = [],
        registrations: [TrainingEventItem] = [],
        events: [TrainingEventItem] = [],
        terms: [TrainingAcademicTerm] = [],
        isAuthenticated: Bool = false
    ) {
        self.totalDays = totalDays
        self.pointsFromEvents = pointsFromEvents
        self.importedPoints = importedPoints
        self.requiredDays = max(1, requiredDays)
        self.checkedInCount = checkedInCount
        self.notCheckedInCount = notCheckedInCount
        self.records = records
        self.importedSources = importedSources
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
    public let minValue: Int?
    public let maxValue: Int?

    public init(
        id: String,
        name: String,
        label: String,
        type: String = "text",
        required: Bool = false,
        placeholder: String? = nil,
        options: [String] = [],
        minValue: Int? = nil,
        maxValue: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.label = label
        self.type = type
        self.required = required
        self.placeholder = placeholder
        self.options = options
        self.minValue = minValue
        self.maxValue = maxValue
    }
}

public struct StudentServiceDeliveryOption: Codable, Hashable, Sendable, Identifiable {
    public var id: String { code }
    public let code: String
    public let label: String

    public init(code: String, label: String) {
        self.code = code
        self.label = label
    }
}

public struct StudentServiceFormSchema: Codable, Hashable, Sendable {
    public let guideText: String?
    public let fields: [StudentServiceFormField]
    public let deliveryDefault: String?
    public let deliveryField: String
    public let deliveryOptions: [StudentServiceDeliveryOption]
    public let lockerSelection: Bool
    public let requestFilesEnabled: Bool
    public let requestFilesRequired: Bool
    public let requestFilesMaxCount: Int
    public let identityProofEnabled: Bool
    public let identityProofRequired: Bool
    public let identityProofMaxCount: Int
    public let canSubmit: Bool
    public let submitBlockReason: String?
    public let previewTemplateURL: URL?

    public init(
        guideText: String? = nil,
        fields: [StudentServiceFormField] = [],
        deliveryDefault: String? = nil,
        deliveryField: String = "deliveryMethod",
        deliveryOptions: [StudentServiceDeliveryOption] = [],
        lockerSelection: Bool = false,
        requestFilesEnabled: Bool = false,
        requestFilesRequired: Bool = false,
        requestFilesMaxCount: Int = 5,
        identityProofEnabled: Bool = false,
        identityProofRequired: Bool = false,
        identityProofMaxCount: Int = 5,
        canSubmit: Bool = true,
        submitBlockReason: String? = nil,
        previewTemplateURL: URL? = nil
    ) {
        self.guideText = guideText
        self.fields = fields
        self.deliveryDefault = deliveryDefault
        self.deliveryField = deliveryField
        self.deliveryOptions = deliveryOptions
        self.lockerSelection = lockerSelection
        self.requestFilesEnabled = requestFilesEnabled
        self.requestFilesRequired = requestFilesRequired
        self.requestFilesMaxCount = requestFilesMaxCount
        self.identityProofEnabled = identityProofEnabled
        self.identityProofRequired = identityProofRequired
        self.identityProofMaxCount = identityProofMaxCount
        self.canSubmit = canSubmit
        self.submitBlockReason = submitBlockReason
        self.previewTemplateURL = previewTemplateURL
    }
}

public struct StudentServiceProfilePrefill: Codable, Hashable, Sendable {
    public let fullName: String
    public let studentCode: String
    public let nationalID: String?
    public let dateOfBirth: String?
    public let email: String
    public let phoneNumber: String?
    public let className: String?
    public let majorID: String?
    public let facultyName: String?

    public init(
        fullName: String = "",
        studentCode: String = "",
        nationalID: String? = nil,
        dateOfBirth: String? = nil,
        email: String = "",
        phoneNumber: String? = nil,
        className: String? = nil,
        majorID: String? = nil,
        facultyName: String? = nil
    ) {
        self.fullName = fullName
        self.studentCode = studentCode
        self.nationalID = nationalID
        self.dateOfBirth = dateOfBirth
        self.email = email
        self.phoneNumber = phoneNumber
        self.className = className
        self.majorID = majorID
        self.facultyName = facultyName
    }
}

public struct StudentDocumentLocker: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let code: String
    public let name: String
    public let pickupSchedule: String?
    public let facultyNames: [String]
    public let note: String?

    public init(
        id: String,
        code: String,
        name: String,
        pickupSchedule: String? = nil,
        facultyNames: [String] = [],
        note: String? = nil
    ) {
        self.id = id
        self.code = code
        self.name = name
        self.pickupSchedule = pickupSchedule
        self.facultyNames = facultyNames
        self.note = note
    }
}

public struct StudentServiceApplicationMessage: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let senderName: String
    public let content: String
    public let createdAt: Date?
    public let isStaff: Bool

    public init(
        id: String,
        senderName: String,
        content: String,
        createdAt: Date? = nil,
        isStaff: Bool = false
    ) {
        self.id = id
        self.senderName = senderName
        self.content = content
        self.createdAt = createdAt
        self.isStaff = isStaff
    }
}

public struct StudentServicePaymentQR: Codable, Hashable, Sendable {
    public let qrImageURL: URL?
    public let qrContent: String?
    public let bankName: String?
    public let accountNumber: String?
    public let accountName: String?
    public let amount: Double?
    public let transferContent: String?

    public init(
        qrImageURL: URL? = nil,
        qrContent: String? = nil,
        bankName: String? = nil,
        accountNumber: String? = nil,
        accountName: String? = nil,
        amount: Double? = nil,
        transferContent: String? = nil
    ) {
        self.qrImageURL = qrImageURL
        self.qrContent = qrContent
        self.bankName = bankName
        self.accountNumber = accountNumber
        self.accountName = accountName
        self.amount = amount
        self.transferContent = transferContent
    }
}

public struct StudentServiceApplication: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let code: String
    public let serviceCode: String?
    public let serviceName: String
    public let status: String
    public let deliveryMethod: String?
    public let feeAmount: Double
    public let paymentRequired: Bool
    public let paymentStatus: String?
    public let createdAt: Date?
    public let updatedAt: Date?
    public let note: String?
    public let messages: [StudentServiceApplicationMessage]

    public var canCancel: Bool {
        let u = status.uppercased()
        return u.contains("SUBMIT") || u.contains("PEND") || u.contains("NEW") || u.contains("DRAFT") || u.contains("WAIT")
    }

    public init(
        id: String,
        code: String,
        serviceCode: String? = nil,
        serviceName: String,
        status: String,
        deliveryMethod: String? = nil,
        feeAmount: Double = 0,
        paymentRequired: Bool = false,
        paymentStatus: String? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil,
        note: String? = nil,
        messages: [StudentServiceApplicationMessage] = []
    ) {
        self.id = id
        self.code = code
        self.serviceCode = serviceCode
        self.serviceName = serviceName
        self.status = status
        self.deliveryMethod = deliveryMethod
        self.feeAmount = feeAmount
        self.paymentRequired = paymentRequired
        self.paymentStatus = paymentStatus
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.note = note
        self.messages = messages
    }
}

// MARK: - 5. Tiếng nói của bạn (voice.vau.edu.vn)

public enum VoiceReactionType: String, CaseIterable, Codable, Hashable, Sendable {
    case like = "LIKE"
    case love = "LOVE"
    case care = "CARE"
    case haha = "HAHA"
    case wow = "WOW"
    case sad = "SAD"
    case angry = "ANGRY"

    public var emoji: String {
        switch self {
        case .like: "👍"
        case .love: "❤️"
        case .care: "🤗"
        case .haha: "😂"
        case .wow: "😮"
        case .sad: "😢"
        case .angry: "😡"
        }
    }

    public func label(language: AppLanguage) -> String {
        switch self {
        case .like: language == .en ? "Like" : "Thích"
        case .love: language == .en ? "Love" : "Yêu thích"
        case .care: language == .en ? "Care" : "Thương"
        case .haha: "Haha"
        case .wow: "Wow"
        case .sad: language == .en ? "Sad" : "Buồn"
        case .angry: language == .en ? "Angry" : "Phẫn nộ"
        }
    }
}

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
    public let imageURLs: [URL]
    public let createdAt: Date?
    public let isOfficialDepartment: Bool

    public init(
        id: String,
        authorLabel: String,
        content: String,
        imageURLs: [URL] = [],
        createdAt: Date? = nil,
        isOfficialDepartment: Bool = false
    ) {
        self.id = id
        self.authorLabel = authorLabel
        self.content = content
        self.imageURLs = imageURLs
        self.createdAt = createdAt
        self.isOfficialDepartment = isOfficialDepartment
    }
}

public struct VoiceFeedbackPost: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let authorLabel: String
    public let content: String
    public let imageURLs: [URL]
    public let createdAt: Date?
    public let departmentNames: [String]
    public let topicNames: [String]
    public let replyCount: Int
    public var reactionCounts: [String: Int]
    public var totalReactions: Int
    public var myReaction: String?
    public let slaTone: String?
    public let slaLabel: String?
    public let replies: [VoiceFeedbackReply]

    public init(
        id: String,
        authorLabel: String,
        content: String,
        imageURLs: [URL] = [],
        createdAt: Date? = nil,
        departmentNames: [String] = [],
        topicNames: [String] = [],
        replyCount: Int = 0,
        reactionCounts: [String: Int] = [:],
        totalReactions: Int = 0,
        myReaction: String? = nil,
        slaTone: String? = nil,
        slaLabel: String? = nil,
        replies: [VoiceFeedbackReply] = []
    ) {
        self.id = id
        self.authorLabel = authorLabel
        self.content = content
        self.imageURLs = imageURLs
        self.createdAt = createdAt
        self.departmentNames = departmentNames
        self.topicNames = topicNames
        self.replyCount = replyCount
        self.reactionCounts = reactionCounts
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

public enum SupportTicketPriority: String, CaseIterable, Codable, Hashable, Sendable {
    case low = "LOW"
    case normal = "NORMAL"
    case high = "HIGH"
    case urgent = "URGENT"

    public func label(language: AppLanguage) -> String {
        switch self {
        case .low: language == .en ? "Low" : "Thấp"
        case .normal: language == .en ? "Normal" : "Bình thường"
        case .high: language == .en ? "High" : "Cao"
        case .urgent: language == .en ? "Urgent" : "Khẩn cấp"
        }
    }
}

public struct SupportTag: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let colorHex: String?
    public let departmentID: String?
    public let departmentName: String?
    public let isActive: Bool

    public init(
        id: String,
        name: String,
        colorHex: String? = nil,
        departmentID: String? = nil,
        departmentName: String? = nil,
        isActive: Bool = true
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.departmentID = departmentID
        self.departmentName = departmentName
        self.isActive = isActive
    }
}

public struct SupportTicketMessage: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let authorName: String
    public let authorRole: String?
    public let departmentName: String?
    public let content: String
    public let imageURLs: [URL]
    public let createdAt: Date?
    public let isStaff: Bool
    public let isInternal: Bool

    public init(
        id: String,
        authorName: String,
        authorRole: String? = nil,
        departmentName: String? = nil,
        content: String,
        imageURLs: [URL] = [],
        createdAt: Date? = nil,
        isStaff: Bool = false,
        isInternal: Bool = false
    ) {
        self.id = id
        self.authorName = authorName
        self.authorRole = authorRole
        self.departmentName = departmentName
        self.content = content
        self.imageURLs = imageURLs
        self.createdAt = createdAt
        self.isStaff = isStaff
        self.isInternal = isInternal
    }
}

public struct SupportTicketHistoryEntry: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let actorName: String
    public let oldStatus: String?
    public let newStatus: String?
    public let notes: String?
    public let createdAt: Date?

    public init(
        id: String,
        actorName: String,
        oldStatus: String? = nil,
        newStatus: String? = nil,
        notes: String? = nil,
        createdAt: Date? = nil
    ) {
        self.id = id
        self.actorName = actorName
        self.oldStatus = oldStatus
        self.newStatus = newStatus
        self.notes = notes
        self.createdAt = createdAt
    }
}

public struct SupportTicketItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let ticketNumber: Int?
    public let code: String
    public let title: String
    public let description: String?
    public let status: String
    public let priority: String?
    public let tagID: String?
    public let tagName: String?
    public let tagColorHex: String?
    public let departmentID: String?
    public let departmentName: String?
    public let assignedUserName: String?
    public let creatorName: String?
    public let imageURLs: [URL]
    public let createdAt: Date?
    public let updatedAt: Date?
    public let messages: [SupportTicketMessage]
    public let history: [SupportTicketHistoryEntry]

    public var canEditOrDelete: Bool {
        status.uppercased() == "PENDING"
    }

    public var canReply: Bool {
        status.uppercased() != "REJECTED"
    }

    public init(
        id: String,
        ticketNumber: Int? = nil,
        code: String,
        title: String,
        description: String? = nil,
        status: String,
        priority: String? = nil,
        tagID: String? = nil,
        tagName: String? = nil,
        tagColorHex: String? = nil,
        departmentID: String? = nil,
        departmentName: String? = nil,
        assignedUserName: String? = nil,
        creatorName: String? = nil,
        imageURLs: [URL] = [],
        createdAt: Date? = nil,
        updatedAt: Date? = nil,
        messages: [SupportTicketMessage] = [],
        history: [SupportTicketHistoryEntry] = []
    ) {
        self.id = id
        self.ticketNumber = ticketNumber
        self.code = code
        self.title = title
        self.description = description
        self.status = status
        self.priority = priority
        self.tagID = tagID
        self.tagName = tagName
        self.tagColorHex = tagColorHex
        self.departmentID = departmentID
        self.departmentName = departmentName
        self.assignedUserName = assignedUserName
        self.creatorName = creatorName
        self.imageURLs = imageURLs
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
        self.history = history
    }
}

public struct SupportAnnouncement: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let content: String
    public let type: String

    public init(id: String, title: String, content: String, type: String = "INFO") {
        self.id = id
        self.title = title
        self.content = content
        self.type = type
    }
}

public struct SupportNotificationItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let sourceType: String
    public let sourceID: String
    public let title: String
    public let message: String
    public let href: String?
    public let createdAt: Date?

    public init(
        id: String,
        sourceType: String,
        sourceID: String,
        title: String,
        message: String,
        href: String? = nil,
        createdAt: Date? = nil
    ) {
        self.id = id
        self.sourceType = sourceType
        self.sourceID = sourceID
        self.title = title
        self.message = message
        self.href = href
        self.createdAt = createdAt
    }
}

public struct SupportHelpArticleSummary: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let slug: String
    public let categorySlug: String
    public let categoryName: String
    public let locked: Bool

    public init(
        id: String,
        title: String,
        slug: String,
        categorySlug: String,
        categoryName: String,
        locked: Bool = false
    ) {
        self.id = id
        self.title = title
        self.slug = slug
        self.categorySlug = categorySlug
        self.categoryName = categoryName
        self.locked = locked
    }
}

public struct SupportHelpUpcomingFeature: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let expectedDate: Date?

    public init(id: String, name: String, expectedDate: Date? = nil) {
        self.id = id
        self.name = name
        self.expectedDate = expectedDate
    }
}

public struct SupportHelpCategory: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let slug: String
    public let articleCount: Int
    public let articles: [SupportHelpArticleSummary]
    public let upcomingFeatures: [SupportHelpUpcomingFeature]

    public init(
        id: String,
        name: String,
        slug: String,
        articleCount: Int,
        articles: [SupportHelpArticleSummary],
        upcomingFeatures: [SupportHelpUpcomingFeature] = []
    ) {
        self.id = id
        self.name = name
        self.slug = slug
        self.articleCount = articleCount
        self.articles = articles
        self.upcomingFeatures = upcomingFeatures
    }
}

public struct SupportHelpArticleDetail: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let slug: String
    public let categoryName: String
    public let categorySlug: String
    public let content: String
    public let fileURLs: [URL]
    public let updatedAt: Date?

    public init(
        id: String,
        title: String,
        slug: String,
        categoryName: String,
        categorySlug: String,
        content: String,
        fileURLs: [URL] = [],
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.slug = slug
        self.categoryName = categoryName
        self.categorySlug = categorySlug
        self.content = content
        self.fileURLs = fileURLs
        self.updatedAt = updatedAt
    }
}
