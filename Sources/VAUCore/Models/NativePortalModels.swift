import Foundation

public enum NativePortalScope: String, Codable, Hashable, Sendable, CaseIterable {
    case trainingDays = "nrl"
    case support = "support"
    case voice = "voice"
    case studentServices = "dvsv"
    case examPortal = "exam"
    case portalWeb = "portal-web"
    case studentPortal = "sv"
    case lms = "lms"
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

// MARK: - 7. Cổng Thi VAU (thi.vau.edu.vn / thi-api.vau.edu.vn)

public struct ExamAcademicYearItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let yearStart: Int?
    public let yearEnd: Int?

    public init(id: String, name: String, yearStart: Int? = nil, yearEnd: Int? = nil) {
        self.id = id
        self.name = name
        self.yearStart = yearStart
        self.yearEnd = yearEnd
    }
}

public struct ExamSemesterItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let academicYearID: String?
    public let academicYearName: String?
    public let academicYearStart: Int?
    public let startDate: Date?
    public let endDate: Date?
    public let externalTermID: Int?

    public init(
        id: String,
        name: String,
        academicYearID: String? = nil,
        academicYearName: String? = nil,
        academicYearStart: Int? = nil,
        startDate: Date? = nil,
        endDate: Date? = nil,
        externalTermID: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.academicYearID = academicYearID
        self.academicYearName = academicYearName
        self.academicYearStart = academicYearStart
        self.startDate = startDate
        self.endDate = endDate
        self.externalTermID = externalTermID
    }
}

/// Approval lifecycle of a student's exam slot registration on `thi.vau.edu.vn`.
public enum ExamRegistrationApprovalStatus: String, Codable, Hashable, Sendable {
    case pending
    case approved
    case rejected
    case completed
    case cancelled

    public init?(rawStatus: String?) {
        guard let normalized = rawStatus?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
            !normalized.isEmpty
        else { return nil }
        self.init(rawValue: normalized)
    }

    /// True while the registration holds a seat or awaits staff approval (not rejected/cancelled).
    public var isActiveRegistration: Bool {
        switch self {
        case .pending, .approved, .completed: true
        case .rejected, .cancelled: false
        }
    }
}

/// Exam eligibility review state shown on `/registered-exams` (matches `thi.vau.edu.vn` `ef(e)`).
public enum ExamEligibilityState: Equatable, Hashable, Sendable {
    case notApplicable
    case pendingReview
    case approved
    case unpaidTuition(reason: String)
    case banned(reason: String)

    public var isBlocked: Bool {
        switch self {
        case .unpaidTuition, .banned: true
        case .notApplicable, .pendingReview, .approved: false
        }
    }

    public var statusToken: String? {
        switch self {
        case .notApplicable: nil
        case .pendingReview: "pending"
        case .approved: "approved"
        case .unpaidTuition: "unpaid"
        case .banned: "banned"
        }
    }
}

/// Response returned by `POST /students/me/exam-registrations`.
public struct ExamRegistrationReceipt: Codable, Hashable, Sendable {
    public let id: String?
    public let status: ExamRegistrationApprovalStatus?
    public let rawStatus: String?
    public let examDate: String?
    public let roomName: String?
    public let computerName: String?
    public let message: String?

    public init(
        id: String? = nil,
        status: ExamRegistrationApprovalStatus? = nil,
        rawStatus: String? = nil,
        examDate: String? = nil,
        roomName: String? = nil,
        computerName: String? = nil,
        message: String? = nil
    ) {
        self.id = id
        self.status = status ?? ExamRegistrationApprovalStatus(rawStatus: rawStatus)
        self.rawStatus = rawStatus
        self.examDate = examDate
        self.roomName = roomName
        self.computerName = computerName
        self.message = message
    }
}

public struct ExamRegistrationItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let examPeriodID: String?
    public let examPeriodName: String
    public let courseSectionID: String?
    public let courseSectionCode: String
    public let courseSectionName: String
    public let academicYearID: String?
    public let academicYearName: String?
    public let semesterID: String?
    public let semesterName: String?
    public let examDate: String?
    public let examStartTime: String?
    public let examEndTime: String?
    public let examDurationMinutes: Int?
    public let examFormat: String?
    public let examFormatTitle: String?
    public let examSessionName: String?
    public let examSessionStatus: String?
    public let examSessionType: String?
    public let sittingNumber: Int?
    public let subjectCredit: Int?
    public let examRegistrationStatus: String?
    public let roomName: String?
    public let computerName: String?
    public let documentNote: String?
    public let note: String?
    public let canExam: Bool
    public let canExamReason: String?
    public let hasExamEligibilityReviewed: Bool?
    public let isNonOnlineMCQ: Bool

    public var isCompletedSession: Bool {
        let s = (examSessionStatus ?? "").lowercased()
        return s == "completed" || s == "finished" || s == "ended"
    }

    public var registrationApprovalStatus: ExamRegistrationApprovalStatus? {
        ExamRegistrationApprovalStatus(rawStatus: examRegistrationStatus)
    }

    /// Evaluates exam eligibility review state matching `thi.vau.edu.vn`'s `/registered-exams`.
    public var eligibilityState: ExamEligibilityState {
        let trimmedCourseID = (courseSectionID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let isExternalExam = trimmedCourseID.isEmpty || trimmedCourseID == "00000000-0000-0000-0000-000000000000"
        let isCourseMidterm = !isExternalExam && (examSessionType ?? "").uppercased() == "MIDTERM"
        let reason = (canExamReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        if isCourseMidterm {
            let defaultIneligible = !canExam && reason == "Bạn chưa đủ điều kiện dự thi"
            if !canExam && !defaultIneligible {
                return .banned(reason: reason.isEmpty ? "Bạn bị cấm thi" : reason)
            }
            return .notApplicable
        }

        if !canExam && (
            reason == "Lịch thi của bạn bị huỷ do chưa hoàn thành học phí"
                || reason.hasPrefix("Bạn chưa đóng học phí")
        ) {
            return .unpaidTuition(reason: reason)
        }

        if let reviewed = hasExamEligibilityReviewed {
            if reviewed {
                return canExam ? .approved : .banned(reason: reason.isEmpty ? "Bạn bị cấm thi" : reason)
            }
            return .pendingReview
        }

        if !canExam {
            return .banned(reason: reason.isEmpty ? "Bạn bị cấm thi" : reason)
        }
        return .notApplicable
    }

    /// Resolves `examDate` (`YYYY-MM-DD`) and `examStartTime` (`HH:mm[:ss]`) in Vietnam time (+07:00).
    public func resolvedStartDate() -> Date? {
        guard let rawDate = examDate, rawDate.count >= 10 else { return nil }
        let dateParts = rawDate.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard dateParts.count == 3 else { return nil }

        let timeParts = (examStartTime ?? "07:00").split(separator: ":").compactMap { Int($0) }
        let hour = timeParts.first ?? 7
        let minute = timeParts.count >= 2 ? timeParts[1] : 0

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt
        return calendar.date(from: DateComponents(
            year: dateParts[0],
            month: dateParts[1],
            day: dateParts[2],
            hour: hour,
            minute: minute
        ))
    }

    public init(
        id: String,
        examPeriodID: String? = nil,
        examPeriodName: String,
        courseSectionID: String? = nil,
        courseSectionCode: String,
        courseSectionName: String,
        academicYearID: String? = nil,
        academicYearName: String? = nil,
        semesterID: String? = nil,
        semesterName: String? = nil,
        examDate: String? = nil,
        examStartTime: String? = nil,
        examEndTime: String? = nil,
        examDurationMinutes: Int? = nil,
        examFormat: String? = nil,
        examFormatTitle: String? = nil,
        examSessionName: String? = nil,
        examSessionStatus: String? = nil,
        examSessionType: String? = nil,
        sittingNumber: Int? = nil,
        subjectCredit: Int? = nil,
        examRegistrationStatus: String? = nil,
        roomName: String? = nil,
        computerName: String? = nil,
        documentNote: String? = nil,
        note: String? = nil,
        canExam: Bool = true,
        canExamReason: String? = nil,
        hasExamEligibilityReviewed: Bool? = nil,
        isNonOnlineMCQ: Bool = false
    ) {
        self.id = id
        self.examPeriodID = examPeriodID
        self.examPeriodName = examPeriodName
        self.courseSectionID = courseSectionID
        self.courseSectionCode = courseSectionCode
        self.courseSectionName = courseSectionName
        self.academicYearID = academicYearID
        self.academicYearName = academicYearName
        self.semesterID = semesterID
        self.semesterName = semesterName
        self.examDate = examDate
        self.examStartTime = examStartTime
        self.examEndTime = examEndTime
        self.examDurationMinutes = examDurationMinutes
        self.examFormat = examFormat
        self.examFormatTitle = examFormatTitle
        self.examSessionName = examSessionName
        self.examSessionStatus = examSessionStatus
        self.examSessionType = examSessionType
        self.sittingNumber = sittingNumber
        self.subjectCredit = subjectCredit
        self.examRegistrationStatus = examRegistrationStatus
        self.roomName = roomName
        self.computerName = computerName
        self.documentNote = documentNote
        self.note = note
        self.canExam = canExam
        self.canExamReason = canExamReason
        self.hasExamEligibilityReviewed = hasExamEligibilityReviewed
        self.isNonOnlineMCQ = isNonOnlineMCQ
    }
}

public struct ExamCoursePeriodGroup: Codable, Hashable, Sendable, Identifiable {
    public var id: String { courseSectionID }
    public let courseSectionID: String
    public let courseSectionCode: String
    public let courseSectionName: String
    public let subjectName: String
    public let academicYearID: String?
    public let academicYearName: String?
    public let semesterID: String?
    public let semesterName: String?
    public let periodCount: Int
    public let hasOpenRegistration: Bool
    public let earliestExamStartDate: Date?

    public init(
        courseSectionID: String,
        courseSectionCode: String,
        courseSectionName: String,
        subjectName: String,
        academicYearID: String? = nil,
        academicYearName: String? = nil,
        semesterID: String? = nil,
        semesterName: String? = nil,
        periodCount: Int = 0,
        hasOpenRegistration: Bool = false,
        earliestExamStartDate: Date? = nil
    ) {
        self.courseSectionID = courseSectionID
        self.courseSectionCode = courseSectionCode
        self.courseSectionName = courseSectionName
        self.subjectName = subjectName
        self.academicYearID = academicYearID
        self.academicYearName = academicYearName
        self.semesterID = semesterID
        self.semesterName = semesterName
        self.periodCount = periodCount
        self.hasOpenRegistration = hasOpenRegistration
        self.earliestExamStartDate = earliestExamStartDate
    }
}

public struct ExamAvailablePeriodItem: Codable, Hashable, Sendable, Identifiable {
    public var id: String { "\(courseSectionID)-\(examPeriodID)-\(examSkillCode ?? "")" }
    public let courseSectionID: String
    public let courseSectionCode: String
    public let courseSectionName: String
    public let examPeriodID: String
    public let examPeriodName: String
    public let academicYearID: String?
    public let academicYearName: String?
    public let semesterID: String?
    public let semesterName: String?
    public let sessionType: String?
    public let sittingNumber: Int?
    public let examSkillCode: String?
    public let canExam: Bool
    public let canExamReason: String?
    public let isRegistered: Bool
    public let canRegister: Bool
    public let canRegisterReason: String?
    public let isLocked: Bool
    public let startDate: String?
    public let endDate: String?
    public let registrationStartDate: Date?
    public let registrationEndDate: Date?
    public let bookedRegistrationID: String?
    public let bookedRoomName: String?
    public let bookedComputerName: String?
    public let bookedDate: String?
    public let bookedStartTime: String?
    public let bookedEndTime: String?
    public let bookedStatus: String?
    public let bookedNote: String?

    public var approvalStatus: ExamRegistrationApprovalStatus? {
        ExamRegistrationApprovalStatus(rawStatus: bookedStatus)
    }

    /// True when the student currently holds a pending, approved, or completed registration.
    public var hasActiveRegistration: Bool {
        guard isRegistered else { return false }
        if let status = approvalStatus {
            return status.isActiveRegistration
        }
        return true
    }

    /// True when the student submitted a slot and is waiting for staff approval.
    public var isPendingApproval: Bool {
        hasActiveRegistration && approvalStatus == .pending
    }

    /// True when a previous registration was rejected or cancelled and the period still allows re-booking.
    public var canRebookAfterRejectionOrCancellation: Bool {
        guard let status = approvalStatus, status == .rejected || status == .cancelled else {
            return false
        }
        return canRegister && canExam && !isLocked
    }

    /// True when the student can currently book or re-book an exam time slot for this period.
    public var canBookSlotNow: Bool {
        !hasActiveRegistration && canRegister && canExam && !isLocked
    }

    public init(
        courseSectionID: String,
        courseSectionCode: String,
        courseSectionName: String,
        examPeriodID: String,
        examPeriodName: String,
        academicYearID: String? = nil,
        academicYearName: String? = nil,
        semesterID: String? = nil,
        semesterName: String? = nil,
        sessionType: String? = nil,
        sittingNumber: Int? = nil,
        examSkillCode: String? = nil,
        canExam: Bool = true,
        canExamReason: String? = nil,
        isRegistered: Bool = false,
        canRegister: Bool = false,
        canRegisterReason: String? = nil,
        isLocked: Bool = false,
        startDate: String? = nil,
        endDate: String? = nil,
        registrationStartDate: Date? = nil,
        registrationEndDate: Date? = nil,
        bookedRegistrationID: String? = nil,
        bookedRoomName: String? = nil,
        bookedComputerName: String? = nil,
        bookedDate: String? = nil,
        bookedStartTime: String? = nil,
        bookedEndTime: String? = nil,
        bookedStatus: String? = nil,
        bookedNote: String? = nil
    ) {
        self.courseSectionID = courseSectionID
        self.courseSectionCode = courseSectionCode
        self.courseSectionName = courseSectionName
        self.examPeriodID = examPeriodID
        self.examPeriodName = examPeriodName
        self.academicYearID = academicYearID
        self.academicYearName = academicYearName
        self.semesterID = semesterID
        self.semesterName = semesterName
        self.sessionType = sessionType
        self.sittingNumber = sittingNumber
        self.examSkillCode = examSkillCode
        self.canExam = canExam
        self.canExamReason = canExamReason
        self.isRegistered = isRegistered
        self.canRegister = canRegister
        self.canRegisterReason = canRegisterReason
        self.isLocked = isLocked
        self.startDate = startDate
        self.endDate = endDate
        self.registrationStartDate = registrationStartDate
        self.registrationEndDate = registrationEndDate
        self.bookedRegistrationID = bookedRegistrationID
        self.bookedRoomName = bookedRoomName
        self.bookedComputerName = bookedComputerName
        self.bookedDate = bookedDate
        self.bookedStartTime = bookedStartTime
        self.bookedEndTime = bookedEndTime
        self.bookedStatus = bookedStatus
        self.bookedNote = bookedNote
    }
}

public struct ExamAvailableDateSlot: Codable, Hashable, Sendable, Identifiable {
    public var id: String { examRegistrationSlotID }
    public let examRegistrationSlotID: String
    public let startTime: String
    public let endTime: String
    public let remainingCapacity: Int
    public let totalCapacity: Int?
    public let roomName: String?
    public let note: String?

    public init(
        examRegistrationSlotID: String,
        startTime: String,
        endTime: String,
        remainingCapacity: Int,
        totalCapacity: Int? = nil,
        roomName: String? = nil,
        note: String? = nil
    ) {
        self.examRegistrationSlotID = examRegistrationSlotID
        self.startTime = startTime
        self.endTime = endTime
        self.remainingCapacity = remainingCapacity
        self.totalCapacity = totalCapacity
        self.roomName = roomName
        self.note = note
    }
}

public struct ExamAvailableDateGroup: Codable, Hashable, Sendable, Identifiable {
    public var id: String { examDate }
    public let examDate: String
    public let timeSlots: [ExamAvailableDateSlot]

    public init(examDate: String, timeSlots: [ExamAvailableDateSlot]) {
        self.examDate = examDate
        self.timeSlots = timeSlots
    }
}

public struct ExamReviewableResultItem: Codable, Hashable, Sendable, Identifiable {
    public var id: String { examResultID }
    public let examResultID: String
    public let examRegistrationID: String?
    public let courseSectionCode: String
    public let courseSectionName: String
    public let examPeriodName: String
    public let academicYearID: String?
    public let academicYearName: String?
    public let semesterID: String?
    public let semesterName: String?
    public let sessionType: String?
    public let examDate: String?
    public let startTime: String?
    public let endTime: String?
    public let examSessionName: String?
    public let examFormat: String?
    public let originalScore: Double?
    public let finalScore: Double?
    public let letterGrade: String?
    public let correctAnswers: Int?
    public let totalQuestions: Int?
    public let status: String?
    public let alreadyRequested: Bool
    public let examReviewPeriodID: String?
    public let examReviewPeriodName: String?
    public let fee: Double?

    public var canSubmitReview: Bool {
        !alreadyRequested && (examReviewPeriodID?.isEmpty == false)
    }

    public init(
        examResultID: String,
        examRegistrationID: String? = nil,
        courseSectionCode: String,
        courseSectionName: String,
        examPeriodName: String,
        academicYearID: String? = nil,
        academicYearName: String? = nil,
        semesterID: String? = nil,
        semesterName: String? = nil,
        sessionType: String? = nil,
        examDate: String? = nil,
        startTime: String? = nil,
        endTime: String? = nil,
        examSessionName: String? = nil,
        examFormat: String? = nil,
        originalScore: Double? = nil,
        finalScore: Double? = nil,
        letterGrade: String? = nil,
        correctAnswers: Int? = nil,
        totalQuestions: Int? = nil,
        status: String? = nil,
        alreadyRequested: Bool = false,
        examReviewPeriodID: String? = nil,
        examReviewPeriodName: String? = nil,
        fee: Double? = nil
    ) {
        self.examResultID = examResultID
        self.examRegistrationID = examRegistrationID
        self.courseSectionCode = courseSectionCode
        self.courseSectionName = courseSectionName
        self.examPeriodName = examPeriodName
        self.academicYearID = academicYearID
        self.academicYearName = academicYearName
        self.semesterID = semesterID
        self.semesterName = semesterName
        self.sessionType = sessionType
        self.examDate = examDate
        self.startTime = startTime
        self.endTime = endTime
        self.examSessionName = examSessionName
        self.examFormat = examFormat
        self.originalScore = originalScore
        self.finalScore = finalScore
        self.letterGrade = letterGrade
        self.correctAnswers = correctAnswers
        self.totalQuestions = totalQuestions
        self.status = status
        self.alreadyRequested = alreadyRequested
        self.examReviewPeriodID = examReviewPeriodID
        self.examReviewPeriodName = examReviewPeriodName
        self.fee = fee
    }
}

public struct ExamReviewRequestItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let courseSectionCode: String
    public let courseSectionName: String
    public let examPeriodName: String?
    public let originalScore: Double?
    public let reviewedScore: Double?
    public let reason: String?
    public let status: String
    public let createdAt: Date?
    public let fee: Double?
    public let feePaid: Bool

    public var canCancel: Bool {
        let u = status.uppercased()
        return u.contains("PEND") || u.contains("WAIT") || u.contains("NEW") || u.contains("SUBMIT")
    }

    public init(
        id: String,
        courseSectionCode: String,
        courseSectionName: String,
        examPeriodName: String? = nil,
        originalScore: Double? = nil,
        reviewedScore: Double? = nil,
        reason: String? = nil,
        status: String = "PENDING",
        createdAt: Date? = nil,
        fee: Double? = nil,
        feePaid: Bool = false
    ) {
        self.id = id
        self.courseSectionCode = courseSectionCode
        self.courseSectionName = courseSectionName
        self.examPeriodName = examPeriodName
        self.originalScore = originalScore
        self.reviewedScore = reviewedScore
        self.reason = reason
        self.status = status
        self.createdAt = createdAt
        self.fee = fee
        self.feePaid = feePaid
    }
}

public struct ExamPortalOverview: Codable, Hashable, Sendable {
    public let registrations: [ExamRegistrationItem]
    public let courseGroups: [ExamCoursePeriodGroup]
    public let availablePeriods: [ExamAvailablePeriodItem]
    public let reviewableResults: [ExamReviewableResultItem]
    public let reviewRequests: [ExamReviewRequestItem]
    public let academicYears: [ExamAcademicYearItem]
    public let semesters: [ExamSemesterItem]

    public init(
        registrations: [ExamRegistrationItem] = [],
        courseGroups: [ExamCoursePeriodGroup] = [],
        availablePeriods: [ExamAvailablePeriodItem] = [],
        reviewableResults: [ExamReviewableResultItem] = [],
        reviewRequests: [ExamReviewRequestItem] = [],
        academicYears: [ExamAcademicYearItem] = [],
        semesters: [ExamSemesterItem] = []
    ) {
        self.registrations = registrations
        self.courseGroups = courseGroups
        self.availablePeriods = availablePeriods
        self.reviewableResults = reviewableResults
        self.reviewRequests = reviewRequests
        self.academicYears = academicYears
        self.semesters = semesters
    }

    /// Builds local scheduled reminders for:
    /// 1) Upcoming registered exams (24 hours before + user's `leadMinutes` before exam start)
    /// 2) Future exam registration windows (`registrationStartDate > now`) that are about to open
    public func buildUpcomingExamAndRegistrationReminders(
        enabled: Bool,
        leadMinutes: Int = 60,
        now: Date = Date()
    ) -> [LocalExamPortalReminder] {
        guard enabled else { return [] }
        let clampedLead = max(15, min(leadMinutes, 180))
        var results: [LocalExamPortalReminder] = []
        var seenIDs = Set<String>()

        for reg in registrations where !reg.isCompletedSession {
            guard let startDate = reg.resolvedStartDate(), startDate > now else { continue }
            let leadSchedule: [(suffix: String, mins: Int)] = [
                ("24h", 1440),
                ("m\(clampedLead)", clampedLead),
            ]
            for entry in leadSchedule {
                let fireDate = startDate.addingTimeInterval(-TimeInterval(entry.mins * 60))
                guard fireDate > now else { continue }
                let rid = "exam-\(reg.id).\(entry.suffix)"
                guard seenIDs.insert(rid).inserted else { continue }
                results.append(
                    LocalExamPortalReminder(
                        id: rid,
                        kind: .upcomingExam,
                        courseSectionName: reg.courseSectionName,
                        examPeriodName: reg.examPeriodName,
                        roomName: reg.roomName,
                        computerName: reg.computerName,
                        eventDate: startDate,
                        triggerDate: fireDate,
                        leadMinutes: entry.mins
                    )
                )
            }
        }

        for period in availablePeriods {
            guard !period.isRegistered, period.canExam, !period.isLocked,
                  let regOpen = period.registrationStartDate,
                  regOpen > now
            else { continue }
            let rid = "reg-open-\(period.id)"
            guard seenIDs.insert(rid).inserted else { continue }
            results.append(
                LocalExamPortalReminder(
                    id: rid,
                    kind: .registrationOpened,
                    courseSectionName: period.courseSectionName,
                    examPeriodName: period.examPeriodName,
                    eventDate: period.registrationEndDate ?? regOpen,
                    triggerDate: regOpen,
                    leadMinutes: 0
                )
            )
        }

        return results.sorted { $0.triggerDate < $1.triggerDate }
    }

    /// Detects newly opened exam registration periods (`canBookSlotNow == true`) compared against
    /// previously seen open period IDs. Seeds silently on first-ever check (`previousKnownIDs == nil`)
    /// so initial sign-in never spams; on any subsequent sync, newly open periods trigger immediate alerts.
    public func detectNewOpenExamRegistrationAlerts(
        previousKnownIDs: Set<String>?,
        enabled: Bool,
        now: Date = Date(),
        maxAlerts: Int = 6
    ) -> (alerts: [LocalExamPortalReminder], updatedKnownIDs: Set<String>) {
        let openPeriods = availablePeriods.filter(\.canBookSlotNow)
        let currentOpenIDs = Set(openPeriods.map(\.id))

        guard let previousKnownIDs else {
            return ([], currentOpenIDs)
        }
        let updatedKnown = previousKnownIDs.union(currentOpenIDs)
        guard enabled else {
            return ([], updatedKnown)
        }

        let newlyOpened = openPeriods.filter { !previousKnownIDs.contains($0.id) }
        guard !newlyOpened.isEmpty else {
            return ([], updatedKnown)
        }

        let alerts = newlyOpened.prefix(maxAlerts).map { period in
            LocalExamPortalReminder(
                id: "exam-open-now-\(period.id)",
                kind: .newRegistrationOpen,
                courseSectionName: period.courseSectionName,
                examPeriodName: period.examPeriodName,
                eventDate: period.registrationEndDate ?? now,
                triggerDate: now,
                leadMinutes: 0
            )
        }
        return (alerts, updatedKnown)
    }

    /// Detects approval & eligibility status transitions compared to the last observed snapshot.
    /// Seeds silently on first sync (`previousStatuses == nil`) so initial login never spams.
    public func detectExamStatusChangeAlerts(
        previousStatuses: [String: String]?,
        enabled: Bool,
        now: Date = Date(),
        maxAlerts: Int = 6
    ) -> (alerts: [LocalExamPortalReminder], updatedStatuses: [String: String]) {
        var current: [String: String] = [:]

        for period in availablePeriods {
            if let status = period.approvalStatus {
                current["reg:\(period.id)"] = status.rawValue
            }
        }
        for reg in registrations where !reg.isCompletedSession {
            if let token = reg.eligibilityState.statusToken {
                current["elig:\(reg.id)"] = token
            }
        }

        guard let previousStatuses else {
            return ([], current)
        }

        var merged = previousStatuses
        for (k, v) in current {
            merged[k] = v
        }
        guard enabled else {
            return ([], merged)
        }

        var alerts: [LocalExamPortalReminder] = []

        for period in availablePeriods where alerts.count < maxAlerts {
            guard let status = period.approvalStatus else { continue }
            let key = "reg:\(period.id)"
            let prev = previousStatuses[key]
            guard prev != status.rawValue else { continue }

            if prev == ExamRegistrationApprovalStatus.pending.rawValue, status == .approved {
                alerts.append(
                    LocalExamPortalReminder(
                        id: "exam-reg-approved-\(period.id)",
                        kind: .registrationApproved,
                        courseSectionName: period.courseSectionName,
                        examPeriodName: period.examPeriodName,
                        roomName: period.bookedRoomName,
                        computerName: period.bookedComputerName,
                        detail: period.bookedDate,
                        eventDate: now,
                        triggerDate: now
                    )
                )
            } else if prev == ExamRegistrationApprovalStatus.pending.rawValue,
                      status == .rejected || status == .cancelled {
                alerts.append(
                    LocalExamPortalReminder(
                        id: "exam-reg-rejected-\(period.id)-\(status.rawValue)",
                        kind: .registrationRejected,
                        courseSectionName: period.courseSectionName,
                        examPeriodName: period.examPeriodName,
                        detail: period.bookedNote ?? period.canRegisterReason,
                        eventDate: period.registrationEndDate ?? now,
                        triggerDate: now
                    )
                )
            }
        }

        for reg in registrations where !reg.isCompletedSession && alerts.count < maxAlerts {
            let state = reg.eligibilityState
            guard let token = state.statusToken else { continue }
            let key = "elig:\(reg.id)"
            let prev = previousStatuses[key]
            guard prev != token else { continue }

            if prev == "pending", state == .approved {
                alerts.append(
                    LocalExamPortalReminder(
                        id: "exam-elig-approved-\(reg.id)",
                        kind: .eligibilityApproved,
                        courseSectionName: reg.courseSectionName,
                        examPeriodName: reg.examPeriodName,
                        roomName: reg.roomName,
                        computerName: reg.computerName,
                        eventDate: reg.resolvedStartDate() ?? now,
                        triggerDate: now
                    )
                )
            } else if prev == "pending" || prev == "approved" {
                switch state {
                case let .unpaidTuition(reason), let .banned(reason):
                    alerts.append(
                        LocalExamPortalReminder(
                            id: "exam-elig-blocked-\(reg.id)-\(token)",
                            kind: .eligibilityBlocked,
                            courseSectionName: reg.courseSectionName,
                            examPeriodName: reg.examPeriodName,
                            roomName: reg.roomName,
                            computerName: reg.computerName,
                            detail: reason,
                            eventDate: reg.resolvedStartDate() ?? now,
                            triggerDate: now
                        )
                    )
                case .notApplicable, .pendingReview, .approved:
                    break
                }
            }
        }

        return (alerts, merged)
    }
}
