import Foundation

public struct DisciplineAppealPeriod: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let code: String
    public let name: String
    public let allowedAppealTypes: String
    public let studentOpenAtUtc: String?
    public let studentCloseAtUtc: String?
    public let maxRoundsPerStudent: Int
    public let usedRounds: Int
    public let canSubmitComplaint: Bool
    public let canSubmitSupplement: Bool
    public let requireThreeTierApproval: Bool

    public init(
        id: String,
        code: String,
        name: String,
        allowedAppealTypes: String = "Both",
        studentOpenAtUtc: String? = nil,
        studentCloseAtUtc: String? = nil,
        maxRoundsPerStudent: Int = 1,
        usedRounds: Int = 0,
        canSubmitComplaint: Bool = false,
        canSubmitSupplement: Bool = false,
        requireThreeTierApproval: Bool = true
    ) {
        self.id = id
        self.code = code
        self.name = name
        self.allowedAppealTypes = allowedAppealTypes
        self.studentOpenAtUtc = studentOpenAtUtc
        self.studentCloseAtUtc = studentCloseAtUtc
        self.maxRoundsPerStudent = maxRoundsPerStudent
        self.usedRounds = usedRounds
        self.canSubmitComplaint = canSubmitComplaint
        self.canSubmitSupplement = canSubmitSupplement
        self.requireThreeTierApproval = requireThreeTierApproval
    }

    public var canSubmitAny: Bool {
        canSubmitComplaint || canSubmitSupplement
    }

    public var formattedCloseDate: String? {
        DisciplineDateFormat.shortVN(studentCloseAtUtc)
    }
}

public enum DisciplineAppealType: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case complaint = "Complaint"
    case supplement = "Supplement"

    public var id: String { rawValue }

    public func label(language: AppLanguage) -> String {
        switch self {
        case .complaint: language == .en ? "Score Appeal" : "Phúc khảo / Khiếu nại điểm"
        case .supplement: language == .en ? "Evidence Supplement" : "Bổ sung minh chứng"
        }
    }
}

public struct DisciplineAppealSummary: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let code: String
    public let submissionID: String?
    public let semesterName: String?
    public let appealType: String
    public let status: String
    public let rejectedAtStage: String?
    public let roundNumber: Int
    public let reason: String?
    public let createdAtUtc: String?

    public init(
        id: String,
        code: String,
        submissionID: String? = nil,
        semesterName: String? = nil,
        appealType: String = "Complaint",
        status: String = "PendingAdvisor",
        rejectedAtStage: String? = nil,
        roundNumber: Int = 1,
        reason: String? = nil,
        createdAtUtc: String? = nil
    ) {
        self.id = id
        self.code = code
        self.submissionID = submissionID
        self.semesterName = semesterName
        self.appealType = appealType
        self.status = status
        self.rejectedAtStage = rejectedAtStage
        self.roundNumber = roundNumber
        self.reason = reason
        self.createdAtUtc = createdAtUtc
    }

    public var formattedCreatedDate: String? {
        DisciplineDateFormat.shortVN(createdAtUtc)
    }
}

public struct DisciplineResultItem: Identifiable, Codable, Hashable, Sendable {
    public let submissionID: String?
    public let campaignID: String?
    public let creditClassID: String?
    public let studentCode: String?
    public let semesterID: String?
    public let semesterName: String
    public let academicYearName: String?
    public let campaignName: String?
    public let conductScore: Double
    public let academicScore: Double
    public let totalScore: Double
    public let rankCode: String?
    public let rankName: String?
    public let resultOrigin: String
    public let canViewSubmission: Bool
    public let appealWindowOpen: Bool
    public let appealOpenAtUtc: String?
    public let appealCloseAtUtc: String?
    public let canSubmitAppeal: Bool
    public let appeals: [DisciplineAppealSummary]
    public let openAppealPeriods: [DisciplineAppealPeriod]

    public var id: String {
        submissionID ?? "\(semesterID ?? semesterName)-\(campaignID ?? "pmt")"
    }

    public var isHistoricalOnly: Bool {
        resultOrigin.caseInsensitiveCompare("PmtHistory") == .orderedSame || submissionID == nil
    }

    public var hasActionableAppealWindow: Bool {
        if !openAppealPeriods.isEmpty {
            return openAppealPeriods.contains(where: \.canSubmitAny)
        }
        return canSubmitAppeal && appealWindowOpen
    }

    public init(
        submissionID: String? = nil,
        campaignID: String? = nil,
        creditClassID: String? = nil,
        studentCode: String? = nil,
        semesterID: String? = nil,
        semesterName: String,
        academicYearName: String? = nil,
        campaignName: String? = nil,
        conductScore: Double,
        academicScore: Double = 0,
        totalScore: Double,
        rankCode: String? = nil,
        rankName: String? = nil,
        resultOrigin: String = "Native",
        canViewSubmission: Bool = true,
        appealWindowOpen: Bool = false,
        appealOpenAtUtc: String? = nil,
        appealCloseAtUtc: String? = nil,
        canSubmitAppeal: Bool = false,
        appeals: [DisciplineAppealSummary] = [],
        openAppealPeriods: [DisciplineAppealPeriod] = []
    ) {
        self.submissionID = submissionID
        self.campaignID = campaignID
        self.creditClassID = creditClassID
        self.studentCode = studentCode
        self.semesterID = semesterID
        self.semesterName = semesterName
        self.academicYearName = academicYearName
        self.campaignName = campaignName
        self.conductScore = conductScore
        self.academicScore = academicScore
        self.totalScore = totalScore
        self.rankCode = rankCode
        self.rankName = rankName
        self.resultOrigin = resultOrigin
        self.canViewSubmission = canViewSubmission
        self.appealWindowOpen = appealWindowOpen
        self.appealOpenAtUtc = appealOpenAtUtc
        self.appealCloseAtUtc = appealCloseAtUtc
        self.canSubmitAppeal = canSubmitAppeal
        self.appeals = appeals
        self.openAppealPeriods = openAppealPeriods
    }
}

public struct DisciplineStepTotal: Identifiable, Codable, Hashable, Sendable {
    public let step: Int
    public let totalScore: Double
    public let rankCode: String?
    public let rankName: String?
    public let totalSource: String?

    public var id: Int { step }

    public init(
        step: Int,
        totalScore: Double,
        rankCode: String? = nil,
        rankName: String? = nil,
        totalSource: String? = nil
    ) {
        self.step = step
        self.totalScore = totalScore
        self.rankCode = rankCode
        self.rankName = rankName
        self.totalSource = totalSource
    }

    public func label(language: AppLanguage) -> String {
        switch step {
        case 1: language == .en ? "Self" : "SV tự chấm"
        case 2: language == .en ? "Class" : "Ban cán sự"
        case 3: language == .en ? "Advisor" : "Cố vấn HT"
        case 4: language == .en ? "Faculty" : "Khoa"
        case 5: language == .en ? "Board" : "Hội đồng"
        default: "Bước \(step)"
        }
    }
}

public struct DisciplineStepSubmission: Identifiable, Codable, Hashable, Sendable {
    public let step: Int
    public let submittedAtUtc: String?

    public var id: Int { step }

    public init(step: Int, submittedAtUtc: String? = nil) {
        self.step = step
        self.submittedAtUtc = submittedAtUtc
    }
}

public struct DisciplineCriterion: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let parentID: String?
    public let code: String
    public let content: String
    public let sortOrder: Int
    public let minScore: Double
    public let maxScore: Double
    public let step: Double
    public let isGroup: Bool
    public let lockSelfScore: Bool
    public let evidenceRequired: Bool
    public let scoreDescription: String?
    public let isAcademicScore: Bool
    public let isLockedForAppeal: Bool
    public let appealLockReason: String?

    public init(
        id: String,
        parentID: String? = nil,
        code: String,
        content: String,
        sortOrder: Int = 0,
        minScore: Double = 0,
        maxScore: Double = 0,
        step: Double = 1,
        isGroup: Bool = false,
        lockSelfScore: Bool = false,
        evidenceRequired: Bool = false,
        scoreDescription: String? = nil,
        isAcademicScore: Bool = false,
        isLockedForAppeal: Bool = false,
        appealLockReason: String? = nil
    ) {
        self.id = id
        self.parentID = parentID
        self.code = code
        self.content = content
        self.sortOrder = sortOrder
        self.minScore = minScore
        self.maxScore = maxScore
        self.step = step
        self.isGroup = isGroup
        self.lockSelfScore = lockSelfScore
        self.evidenceRequired = evidenceRequired
        self.scoreDescription = scoreDescription
        self.isAcademicScore = isAcademicScore
        self.isLockedForAppeal = isLockedForAppeal
        self.appealLockReason = appealLockReason
    }
}

public struct DisciplineScoreLine: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let criterionID: String
    public let step: Int
    public let score: Double
    public let note: String?

    public init(id: String, criterionID: String, step: Int, score: Double, note: String? = nil) {
        self.id = id
        self.criterionID = criterionID
        self.step = step
        self.score = score
        self.note = note
    }
}

public struct DisciplineFileAsset: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let fileName: String
    public let contentType: String?
    public let sizeBytes: Int?

    public init(id: String, fileName: String, contentType: String? = nil, sizeBytes: Int? = nil) {
        self.id = id
        self.fileName = fileName
        self.contentType = contentType
        self.sizeBytes = sizeBytes
    }
}

public struct DisciplineEvidence: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let criterionID: String
    public let fileAssetID: String?
    public let fileName: String
    public let contentType: String?

    public init(
        id: String,
        criterionID: String,
        fileAssetID: String? = nil,
        fileName: String,
        contentType: String? = nil
    ) {
        self.id = id
        self.criterionID = criterionID
        self.fileAssetID = fileAssetID
        self.fileName = fileName
        self.contentType = contentType
    }
}

public struct DisciplineSubmissionDetail: Codable, Hashable, Sendable {
    public let id: String
    public let campaignID: String?
    public let campaignName: String?
    public let semesterName: String?
    public let studentCode: String?
    public let studentName: String?
    public let className: String?
    public let currentStep: Int
    public let status: String
    public let totalScore: Double
    public let finalTotalScore: Double
    public let academicBonusScore: Double?
    public let academicGpaScale4: Double?
    public let rankCode: String?
    public let rankName: String?
    public let isOfficial: Bool
    public let isPublished: Bool
    public let editableStep: Int?
    public let canActOnCurrentStep: Bool
    public let stepTotals: [DisciplineStepTotal]
    public let stepSubmissions: [DisciplineStepSubmission]
    public let criteria: [DisciplineCriterion]
    public let scoreLines: [DisciplineScoreLine]
    public let effectiveScores: [String: Double]
    public let evidences: [DisciplineEvidence]
    public let openAppealPeriods: [DisciplineAppealPeriod]
    public let canSubmitAppeal: Bool
    public let appealMaxRounds: Int
    public let appealUsedRounds: Int

    public init(
        id: String,
        campaignID: String? = nil,
        campaignName: String? = nil,
        semesterName: String? = nil,
        studentCode: String? = nil,
        studentName: String? = nil,
        className: String? = nil,
        currentStep: Int = 1,
        status: String = "draft",
        totalScore: Double = 0,
        finalTotalScore: Double = 0,
        academicBonusScore: Double? = nil,
        academicGpaScale4: Double? = nil,
        rankCode: String? = nil,
        rankName: String? = nil,
        isOfficial: Bool = false,
        isPublished: Bool = false,
        editableStep: Int? = nil,
        canActOnCurrentStep: Bool = false,
        stepTotals: [DisciplineStepTotal] = [],
        stepSubmissions: [DisciplineStepSubmission] = [],
        criteria: [DisciplineCriterion] = [],
        scoreLines: [DisciplineScoreLine] = [],
        effectiveScores: [String: Double] = [:],
        evidences: [DisciplineEvidence] = [],
        openAppealPeriods: [DisciplineAppealPeriod] = [],
        canSubmitAppeal: Bool = false,
        appealMaxRounds: Int = 1,
        appealUsedRounds: Int = 0
    ) {
        self.id = id
        self.campaignID = campaignID
        self.campaignName = campaignName
        self.semesterName = semesterName
        self.studentCode = studentCode
        self.studentName = studentName
        self.className = className
        self.currentStep = currentStep
        self.status = status
        self.totalScore = totalScore
        self.finalTotalScore = finalTotalScore
        self.academicBonusScore = academicBonusScore
        self.academicGpaScale4 = academicGpaScale4
        self.rankCode = rankCode
        self.rankName = rankName
        self.isOfficial = isOfficial
        self.isPublished = isPublished
        self.editableStep = editableStep
        self.canActOnCurrentStep = canActOnCurrentStep
        self.stepTotals = stepTotals
        self.stepSubmissions = stepSubmissions
        self.criteria = criteria
        self.scoreLines = scoreLines
        self.effectiveScores = effectiveScores
        self.evidences = evidences
        self.openAppealPeriods = openAppealPeriods
        self.canSubmitAppeal = canSubmitAppeal
        self.appealMaxRounds = appealMaxRounds
        self.appealUsedRounds = appealUsedRounds
    }

    public var topLevelGroups: [DisciplineCriterion] {
        criteria.filter { $0.parentID == nil }.sorted { $0.sortOrder < $1.sortOrder }
    }

    public var leafCriteria: [DisciplineCriterion] {
        criteria.filter { !$0.isGroup }.sorted { $0.sortOrder < $1.sortOrder }
    }

    public var appealableCriteria: [DisciplineCriterion] {
        leafCriteria.filter { !$0.isLockedForAppeal }
    }

    public func score(forCriterionID criterionID: String, step: Int) -> Double? {
        scoreLines.first(where: { $0.criterionID == criterionID && $0.step == step })?.score
    }

    public func note(forCriterionID criterionID: String, step: Int) -> String? {
        scoreLines.first(where: { $0.criterionID == criterionID && $0.step == step })?.note
    }

    public func effectiveScore(forCriterionID criterionID: String) -> Double {
        effectiveScores[criterionID]
            ?? scoreLines.filter({ $0.criterionID == criterionID }).max(by: { $0.step < $1.step })?.score
            ?? 0
    }
}

public struct DisciplineAppealItemDetail: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let criterionID: String?
    public let criterionCode: String?
    public let criterionContent: String?
    public let currentScore: Double?
    public let requestedScore: Double?
    public let approvedScore: Double?
    public let isAcademicScore: Bool
    public let studentNote: String?
    public let reviewerNote: String?

    public init(
        id: String,
        criterionID: String? = nil,
        criterionCode: String? = nil,
        criterionContent: String? = nil,
        currentScore: Double? = nil,
        requestedScore: Double? = nil,
        approvedScore: Double? = nil,
        isAcademicScore: Bool = false,
        studentNote: String? = nil,
        reviewerNote: String? = nil
    ) {
        self.id = id
        self.criterionID = criterionID
        self.criterionCode = criterionCode
        self.criterionContent = criterionContent
        self.currentScore = currentScore
        self.requestedScore = requestedScore
        self.approvedScore = approvedScore
        self.isAcademicScore = isAcademicScore
        self.studentNote = studentNote
        self.reviewerNote = reviewerNote
    }
}

public struct DisciplineAppealDetail: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let code: String
    public let submissionID: String?
    public let appealType: String
    public let status: String
    public let rejectedAtStage: String?
    public let reason: String?
    public let createdAtUtc: String?
    public let updatedAtUtc: String?
    public let canWithdraw: Bool
    public let canResubmitSupplement: Bool
    public let supplementCount: Int
    public let supplementRequestedAtStage: String?
    public let supplementRequestedByName: String?
    public let supplementRequestNote: String?
    public let supplementResponseNote: String?
    public let advisorDecision: String?
    public let advisorDecisionNote: String?
    public let facultyDecision: String?
    public let facultyDecisionNote: String?
    public let studentAffairsDecision: String?
    public let studentAffairsNote: String?
    public let items: [DisciplineAppealItemDetail]
    public let files: [DisciplineFileAsset]

    public init(
        id: String,
        code: String,
        submissionID: String? = nil,
        appealType: String = "Complaint",
        status: String = "PendingAdvisor",
        rejectedAtStage: String? = nil,
        reason: String? = nil,
        createdAtUtc: String? = nil,
        updatedAtUtc: String? = nil,
        canWithdraw: Bool = false,
        canResubmitSupplement: Bool = false,
        supplementCount: Int = 0,
        supplementRequestedAtStage: String? = nil,
        supplementRequestedByName: String? = nil,
        supplementRequestNote: String? = nil,
        supplementResponseNote: String? = nil,
        advisorDecision: String? = nil,
        advisorDecisionNote: String? = nil,
        facultyDecision: String? = nil,
        facultyDecisionNote: String? = nil,
        studentAffairsDecision: String? = nil,
        studentAffairsNote: String? = nil,
        items: [DisciplineAppealItemDetail] = [],
        files: [DisciplineFileAsset] = []
    ) {
        self.id = id
        self.code = code
        self.submissionID = submissionID
        self.appealType = appealType
        self.status = status
        self.rejectedAtStage = rejectedAtStage
        self.reason = reason
        self.createdAtUtc = createdAtUtc
        self.updatedAtUtc = updatedAtUtc
        self.canWithdraw = canWithdraw
        self.canResubmitSupplement = canResubmitSupplement
        self.supplementCount = supplementCount
        self.supplementRequestedAtStage = supplementRequestedAtStage
        self.supplementRequestedByName = supplementRequestedByName
        self.supplementRequestNote = supplementRequestNote
        self.supplementResponseNote = supplementResponseNote
        self.advisorDecision = advisorDecision
        self.advisorDecisionNote = advisorDecisionNote
        self.facultyDecision = facultyDecision
        self.facultyDecisionNote = facultyDecisionNote
        self.studentAffairsDecision = studentAffairsDecision
        self.studentAffairsNote = studentAffairsNote
        self.items = items
        self.files = files
    }
}

public struct DisciplineTaskItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let campaignID: String
    public let campaignName: String
    public let semesterName: String?
    public let creditClassID: String?
    public let creditClassName: String?
    public let submissionID: String?
    public let step: Int
    public let status: String
    public let endDate: String?

    public init(
        id: String,
        campaignID: String,
        campaignName: String,
        semesterName: String? = nil,
        creditClassID: String? = nil,
        creditClassName: String? = nil,
        submissionID: String? = nil,
        step: Int = 1,
        status: String = "open",
        endDate: String? = nil
    ) {
        self.id = id
        self.campaignID = campaignID
        self.campaignName = campaignName
        self.semesterName = semesterName
        self.creditClassID = creditClassID
        self.creditClassName = creditClassName
        self.submissionID = submissionID
        self.step = step
        self.status = status
        self.endDate = endDate
    }
}

public struct DisciplineTasksOverview: Codable, Hashable, Sendable {
    public let requiresAction: Bool
    public let blocksOtherFeatures: Bool
    public let blockingReason: String?
    public let tasks: [DisciplineTaskItem]
    public let guideURL: URL?

    public init(
        requiresAction: Bool = false,
        blocksOtherFeatures: Bool = false,
        blockingReason: String? = nil,
        tasks: [DisciplineTaskItem] = [],
        guideURL: URL? = nil
    ) {
        self.requiresAction = requiresAction
        self.blocksOtherFeatures = blocksOtherFeatures
        self.blockingReason = blockingReason
        self.tasks = tasks
        self.guideURL = guideURL
    }
}

public struct DisciplineAppealItemInput: Encodable, Hashable, Sendable {
    public let criterionId: String?
    public let requestedScore: Double?
    public let studentNote: String?
    public let fileAssetIds: [String]?

    public init(
        criterionId: String?,
        requestedScore: Double?,
        studentNote: String?,
        fileAssetIds: [String]? = nil
    ) {
        self.criterionId = criterionId
        self.requestedScore = requestedScore
        self.studentNote = studentNote
        self.fileAssetIds = fileAssetIds
    }
}

public struct DisciplineAppealCreatePayload: Encodable, Sendable {
    public let appealType: String
    public let appealPeriodId: String?
    public let reason: String
    public let items: [DisciplineAppealItemInput]
    public let fileAssetIds: [String]

    public init(
        appealType: DisciplineAppealType,
        appealPeriodId: String?,
        reason: String,
        items: [DisciplineAppealItemInput],
        fileAssetIds: [String] = []
    ) {
        self.appealType = appealType.rawValue
        self.appealPeriodId = appealPeriodId
        self.reason = reason
        self.items = items
        self.fileAssetIds = fileAssetIds
    }
}

public struct DisciplineAppealSupplementItemInput: Encodable, Hashable, Sendable {
    public let appealItemId: String
    public let fileAssetIds: [String]

    public init(appealItemId: String, fileAssetIds: [String]) {
        self.appealItemId = appealItemId
        self.fileAssetIds = fileAssetIds
    }
}

public struct DisciplineAppealSupplementPayload: Encodable, Sendable {
    public let responseNote: String
    public let fileAssetIds: [String]
    public let items: [DisciplineAppealSupplementItemInput]?

    public init(
        responseNote: String,
        fileAssetIds: [String] = [],
        items: [DisciplineAppealSupplementItemInput]? = nil
    ) {
        self.responseNote = responseNote
        self.fileAssetIds = fileAssetIds
        self.items = items
    }
}

public struct DisciplineDraftLineInput: Encodable, Hashable, Sendable {
    public let criterionId: String
    public let score: Double
    public let note: String?

    public init(criterionId: String, score: Double, note: String? = nil) {
        self.criterionId = criterionId
        self.score = score
        self.note = note
    }
}

public struct DisciplineSubmissionSavePayload: Encodable, Sendable {
    public let step: Int
    public let lines: [DisciplineDraftLineInput]

    public init(step: Int, lines: [DisciplineDraftLineInput]) {
        self.step = step
        self.lines = lines
    }
}

public enum DisciplineDateFormat {
    public static func shortVN(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date: Date?
        if let parsed = iso.date(from: raw) {
            date = parsed
        } else {
            let isoBasic = ISO8601DateFormatter()
            isoBasic.formatOptions = [.withInternetDateTime]
            date = isoBasic.date(from: raw)
        }
        guard let date else {
            let dateOnly = raw.split(separator: "T").first.map(String.init) ?? raw
            let parts = dateOnly.split(separator: "-")
            return parts.count == 3 ? "\(parts[2])/\(parts[1])/\(parts[0])" : dateOnly
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = TimeZone(secondsFromGMT: 7 * 3600)
        formatter.dateFormat = "dd/MM/yyyy HH:mm"
        return formatter.string(from: date)
    }

    public static func formatScore(_ value: Double) -> String {
        if abs(value.rounded() - value) < 0.001 {
            return String(Int(value.rounded()))
        }
        return String(format: "%.1f", value)
    }

    public static func appealStatusLabel(_ status: String, rejectedAtStage: String? = nil, language: AppLanguage = .vi) -> String {
        switch status {
        case "PendingAdvisor":
            language == .en ? "Pending Advisor" : "Chờ CVHT duyệt"
        case "PendingFaculty":
            language == .en ? "Pending Faculty" : "Chờ Khoa duyệt"
        case "PendingStudentAffairs", "Submitted":
            language == .en ? "Pending Student Affairs" : "Chờ Phòng TS&CTSV duyệt"
        case "NeedsSupplement":
            language == .en ? "Needs Supplement" : "Yêu cầu bổ sung"
        case "InReview":
            language == .en ? "In Review" : "Đang xem xét"
        case "Approved":
            language == .en ? "Approved" : "Đã chấp thuận"
        case "PartiallyApproved":
            language == .en ? "Partially Approved" : "Chấp thuận một phần"
        case "Rejected":
            if let stage = stageLabel(rejectedAtStage, language: language) {
                language == .en ? "Rejected (\(stage))" : "Không chấp thuận (\(stage))"
            } else {
                language == .en ? "Rejected" : "Không chấp thuận"
            }
        case "Withdrawn":
            language == .en ? "Withdrawn" : "Đã rút"
        default:
            status
        }
    }

    public static func stageLabel(_ stage: String?, language: AppLanguage = .vi) -> String? {
        switch stage {
        case "Advisor": language == .en ? "Advisor" : "CVHT"
        case "Faculty": language == .en ? "Faculty" : "Khoa"
        case "StudentAffairs": language == .en ? "Student Affairs" : "Phòng TS&CTSV"
        default: nil
        }
    }

    public static func rankLabel(code: String?, name: String?, language: AppLanguage = .vi) -> String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        switch (code ?? "").uppercased() {
        case "XUAT_SAC", "XS": return language == .en ? "Excellent" : "Xuất sắc"
        case "TOT": return language == .en ? "Good" : "Tốt"
        case "KHA": return language == .en ? "Fair" : "Khá"
        case "TRUNG_BINH", "TB": return language == .en ? "Average" : "Trung bình"
        case "YEU": return language == .en ? "Weak" : "Yếu"
        case "KEM": return language == .en ? "Poor" : "Kém"
        default: return language == .en ? "Pending" : "Chưa xếp loại"
        }
    }
}
