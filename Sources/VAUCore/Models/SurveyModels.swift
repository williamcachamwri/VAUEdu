import Foundation

public enum SurveyListStatus: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case pending
    case completed

    public var id: String { rawValue }
}

public struct SurveySummary: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let formID: Int?
    public let periodID: Int?
    public let title: String
    public let courseCode: String?
    public let courseName: String?
    public let scopeLabel: String?
    public let mandatory: Bool
    public let lecturerName: String?
    public let status: SurveyListStatus
    public let startAt: String?
    public let endAt: String?
    public let canUpdate: Bool
    public let isDraft: Bool
    public let scopeID: Int?
    public let targetMode: String?
    public let audienceType: String?

    public init(
        id: Int,
        formID: Int? = nil,
        periodID: Int? = nil,
        title: String,
        courseCode: String? = nil,
        courseName: String? = nil,
        scopeLabel: String? = nil,
        mandatory: Bool = false,
        lecturerName: String? = nil,
        status: SurveyListStatus = .pending,
        startAt: String? = nil,
        endAt: String? = nil,
        canUpdate: Bool = false,
        isDraft: Bool = false,
        scopeID: Int? = nil,
        targetMode: String? = nil,
        audienceType: String? = nil
    ) {
        self.id = id
        self.formID = formID
        self.periodID = periodID
        self.title = title
        self.courseCode = courseCode
        self.courseName = courseName
        self.scopeLabel = scopeLabel
        self.mandatory = mandatory
        self.lecturerName = lecturerName
        self.status = status
        self.startAt = startAt
        self.endAt = endAt
        self.canUpdate = canUpdate
        self.isDraft = isDraft
        self.scopeID = scopeID
        self.targetMode = targetMode
        self.audienceType = audienceType
    }

    public var courseDisplayLine: String? {
        let code = courseCode?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = courseName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !code.isEmpty && !name.isEmpty {
            return "\(code) — \(name)"
        }
        if !name.isEmpty { return name }
        if !code.isEmpty { return code }
        return nil
    }

    public var displayHeading: String {
        if let courseName = courseName?.trimmingCharacters(in: .whitespacesAndNewlines), !courseName.isEmpty {
            return courseName
        }
        return title
    }

    public var formattedDeadline: String? {
        guard let endAt = endAt?.trimmingCharacters(in: .whitespacesAndNewlines), !endAt.isEmpty else {
            return nil
        }
        let datePart = endAt.split(separator: "T").first.map(String.init) ?? endAt
        let parts = datePart.split(separator: "-")
        guard parts.count == 3 else { return datePart }
        return "\(parts[2])/\(parts[1])/\(parts[0])"
    }
}

public struct SurveyOption: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let text: String
    public let sortOrder: Int

    public init(id: Int, text: String, sortOrder: Int = 0) {
        self.id = id
        self.text = text
        self.sortOrder = sortOrder
    }
}

public struct SurveyQuestion: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let text: String
    public let sortOrder: Int
    public let isOpenText: Bool
    public let options: [SurveyOption]
    public let selectedAnswerID: Int?
    public let comment: String?

    public init(
        id: Int,
        text: String,
        sortOrder: Int = 0,
        isOpenText: Bool = false,
        options: [SurveyOption] = [],
        selectedAnswerID: Int? = nil,
        comment: String? = nil
    ) {
        self.id = id
        self.text = text
        self.sortOrder = sortOrder
        self.isOpenText = isOpenText
        self.options = options
        self.selectedAnswerID = selectedAnswerID
        self.comment = comment
    }
}

public struct SurveySection: Identifiable, Codable, Hashable, Sendable {
    public let id: Int
    public let title: String
    public let sortOrder: Int
    public let questions: [SurveyQuestion]

    public init(id: Int, title: String, sortOrder: Int = 0, questions: [SurveyQuestion] = []) {
        self.id = id
        self.title = title
        self.sortOrder = sortOrder
        self.questions = questions
    }
}

public struct SurveyDetail: Codable, Hashable, Sendable {
    public let meta: SurveySummary
    public let header: String?
    public let footer: String?
    public let canSubmit: Bool
    public let sections: [SurveySection]

    public init(
        meta: SurveySummary,
        header: String? = nil,
        footer: String? = nil,
        canSubmit: Bool = true,
        sections: [SurveySection] = []
    ) {
        self.meta = meta
        self.header = header
        self.footer = footer
        self.canSubmit = canSubmit
        self.sections = sections
    }

    public var choiceQuestions: [SurveyQuestion] {
        sections.flatMap { $0.questions.filter { !$0.isOpenText } }
    }

    public var openTextQuestions: [SurveyQuestion] {
        sections.flatMap { $0.questions.filter(\.isOpenText) }
    }

    public var plainHeader: String? {
        Self.cleanHTMLText(header)
    }

    public var plainFooter: String? {
        Self.cleanHTMLText(footer)
    }

    public static func cleanHTMLText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var text = raw
            .replacingOccurrences(of: "</br>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "<br/>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "<br />", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "<br>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "</p>", with: "\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = HTMLEntityDecoder.decode(text)
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let joined = lines.joined(separator: "\n")
        return joined.isEmpty ? nil : joined
    }
}

public struct SurveyAnswerInput: Codable, Hashable, Sendable {
    public let questionId: Int
    public let answerId: Int?
    public let comment: String?

    public init(questionId: Int, answerId: Int?, comment: String?) {
        self.questionId = questionId
        self.answerId = answerId
        self.comment = comment
    }
}

public struct SurveySubmissionBody: Encodable, Sendable {
    public let answers: [SurveyAnswerInput]

    public init(answers: [SurveyAnswerInput]) {
        self.answers = answers
    }
}

public enum SurveyAutoFiller: Sendable {
    public static let defaultOpenTextComment = "Không có"

    /// Selects "Hoàn toàn đồng ý" (excluding "không đồng ý"), falling back to the highest positive
    /// agreement option or highest `sortOrder` option on the Likert scale.
    public static func preferredOption(for question: SurveyQuestion) -> SurveyOption? {
        let sorted = question.options.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.id < $1.id
        }
        guard !sorted.isEmpty else { return nil }

        if let stronglyAgree = sorted.first(where: { option in
            let folded = RoomCodeNormalizer.foldVietnameseDiacritics(option.text).lowercased()
            return folded.contains("hoan toan dong y") && !folded.contains("khong dong y")
        }) {
            return stronglyAgree
        }

        if let stronglyPositive = sorted.first(where: { option in
            let folded = RoomCodeNormalizer.foldVietnameseDiacritics(option.text).lowercased()
            let positive = folded.contains("rat hai long")
                || folded.contains("hoan toan hai long")
                || folded.contains("rat tot")
                || folded.contains("strongly agree")
            return positive && !folded.contains("khong") && !folded.contains("disagree")
        }) {
            return stronglyPositive
        }

        return sorted.last
    }

    public static func autoFill(
        detail: SurveyDetail,
        openTextComment: String = defaultOpenTextComment
    ) -> (answers: [Int: Int], comments: [Int: String]) {
        var answers: [Int: Int] = [:]
        var comments: [Int: String] = [:]

        for section in detail.sections {
            for question in section.questions {
                if question.isOpenText {
                    comments[question.id] = openTextComment
                } else if let preferred = preferredOption(for: question) {
                    answers[question.id] = preferred.id
                }
            }
        }
        return (answers, comments)
    }

    public static func buildPayload(
        for detail: SurveyDetail,
        selectedAnswers: [Int: Int],
        comments: [Int: String]
    ) -> [SurveyAnswerInput] {
        detail.sections.flatMap { section in
            section.questions.map { question in
                let trimmedComment = comments[question.id]?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let normalizedComment = (trimmedComment?.isEmpty == false) ? trimmedComment : nil
                return SurveyAnswerInput(
                    questionId: question.id,
                    answerId: question.isOpenText ? nil : selectedAnswers[question.id],
                    comment: normalizedComment
                )
            }
        }
    }
}
