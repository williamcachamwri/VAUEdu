import Foundation

public enum VietnameseLetterGrade: String, Codable, Hashable, Sendable, CaseIterable {
    case a = "A"
    case bPlus = "B+"
    case b = "B"
    case cPlus = "C+"
    case c = "C"
    case dPlus = "D+"
    case d = "D"
    case f = "F"

    public var gradePoint4: Double {
        switch self {
        case .a: 4.0
        case .bPlus: 3.5
        case .b: 3.0
        case .cPlus: 2.5
        case .c: 2.0
        case .dPlus: 1.5
        case .d: 1.0
        case .f: 0.0
        }
    }

    public var representativeScore10: Double {
        switch self {
        case .a: 9.0
        case .bPlus: 8.2
        case .b: 7.4
        case .cPlus: 6.7
        case .c: 5.9
        case .dPlus: 5.2
        case .d: 4.4
        case .f: 2.0
        }
    }

    public var isPassing: Bool {
        self != .f
    }

    public static func from(letter: String) -> VietnameseLetterGrade? {
        VietnameseLetterGrade(
            rawValue: letter.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        )
    }

    public static func from(score10: Double) -> VietnameseLetterGrade {
        switch score10 {
        case 8.5...: .a
        case 8.0..<8.5: .bPlus
        case 7.0..<8.0: .b
        case 6.5..<7.0: .cPlus
        case 5.5..<6.5: .c
        case 5.0..<5.5: .dPlus
        case 4.0..<5.0: .d
        default: .f
        }
    }
}

public struct AcademicOverview: Codable, Hashable, Sendable {
    public let cumulativeGPA4: Double
    public let cumulativeGPA10: Double
    public let cumulativeCredits: Int
    public let registeredCredits: Int
    public let debtCredits: Int
    public let requiredCredits: Int
    public let academicRank: String

    public init(
        cumulativeGPA4: Double,
        cumulativeGPA10: Double,
        cumulativeCredits: Int,
        registeredCredits: Int,
        debtCredits: Int,
        requiredCredits: Int,
        academicRank: String
    ) {
        self.cumulativeGPA4 = cumulativeGPA4
        self.cumulativeGPA10 = cumulativeGPA10
        self.cumulativeCredits = cumulativeCredits
        self.registeredCredits = registeredCredits
        self.debtCredits = debtCredits
        self.requiredCredits = requiredCredits
        self.academicRank = academicRank
    }

    public var creditCompletionRatio: Double {
        guard requiredCredits > 0 else { return 0 }
        return min(max(Double(cumulativeCredits) / Double(requiredCredits), 0), 1)
    }
}

public struct CourseGrade: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let courseSectionCode: String
    public let subjectName: String
    public let credits: Int
    public let selfStudyScore: Double?
    public let midterm1Score: Double?
    public let midterm2Score: Double?
    public let processScore: Double?
    public let finalExamScore: Double?
    public let totalScore10: Double?
    public let score4: Double?
    public let letterGrade: String?
    public let rank: String?
    public let isPassed: Bool?
    public let isSecondMajor: Bool
    public let facultyName: String?
    public let note: String?

    public init(
        id: String,
        courseSectionCode: String,
        subjectName: String,
        credits: Int,
        selfStudyScore: Double? = nil,
        midterm1Score: Double? = nil,
        midterm2Score: Double? = nil,
        processScore: Double? = nil,
        finalExamScore: Double? = nil,
        totalScore10: Double? = nil,
        score4: Double? = nil,
        letterGrade: String? = nil,
        rank: String? = nil,
        isPassed: Bool? = nil,
        isSecondMajor: Bool = false,
        facultyName: String? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.courseSectionCode = courseSectionCode
        self.subjectName = subjectName
        self.credits = credits
        self.selfStudyScore = selfStudyScore
        self.midterm1Score = midterm1Score
        self.midterm2Score = midterm2Score
        self.processScore = processScore
        self.finalExamScore = finalExamScore
        self.totalScore10 = totalScore10
        self.score4 = score4
        self.letterGrade = letterGrade
        self.rank = rank
        self.isPassed = isPassed
        self.isSecondMajor = isSecondMajor
        self.facultyName = facultyName
        self.note = note
    }

    public var parsedLetterGrade: VietnameseLetterGrade? {
        if let letterGrade, let parsed = VietnameseLetterGrade.from(letter: letterGrade) {
            return parsed
        }
        if let totalScore10 {
            return VietnameseLetterGrade.from(score10: totalScore10)
        }
        return nil
    }
}

public struct SemesterTranscript: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let semesterName: String
    public let academicYear: String
    public let semesterGPA4: Double?
    public let semesterGPA10: Double?
    public let semesterRank: String?
    public let registeredCredits: Int
    public let passedCredits: Int
    public let conductScore: Int?
    public let conductRank: String?
    public let courses: [CourseGrade]

    public init(
        id: String,
        semesterName: String,
        academicYear: String,
        semesterGPA4: Double? = nil,
        semesterGPA10: Double? = nil,
        semesterRank: String? = nil,
        registeredCredits: Int,
        passedCredits: Int,
        conductScore: Int? = nil,
        conductRank: String? = nil,
        courses: [CourseGrade]
    ) {
        self.id = id
        self.semesterName = semesterName
        self.academicYear = academicYear
        self.semesterGPA4 = semesterGPA4
        self.semesterGPA10 = semesterGPA10
        self.semesterRank = semesterRank
        self.registeredCredits = registeredCredits
        self.passedCredits = passedCredits
        self.conductScore = conductScore
        self.conductRank = conductRank
        self.courses = courses
    }
}

public struct AcademicTranscript: Codable, Hashable, Sendable {
    public let overview: AcademicOverview
    public let semesters: [SemesterTranscript]

    public init(overview: AcademicOverview, semesters: [SemesterTranscript]) {
        self.overview = overview
        self.semesters = semesters
    }

    public var totalCourseCount: Int {
        semesters.reduce(into: 0) { $0 += $1.courses.count }
    }
}

public struct WhatIfCourse: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public let title: String
    public let credits: Int
    public let expectedGrade: VietnameseLetterGrade
    public let isRetake: Bool
    public let previousGrade: VietnameseLetterGrade?

    public init(
        id: UUID = UUID(),
        title: String,
        credits: Int,
        expectedGrade: VietnameseLetterGrade,
        isRetake: Bool = false,
        previousGrade: VietnameseLetterGrade? = nil
    ) {
        self.id = id
        self.title = title
        self.credits = max(0, credits)
        self.expectedGrade = expectedGrade
        self.isRetake = isRetake
        self.previousGrade = previousGrade
    }
}

public struct ProjectedGPA: Codable, Hashable, Sendable {
    public let projectedGPA4: Double
    public let projectedGPA10: Double
    public let deltaGPA4: Double
    public let deltaGPA10: Double
    public let projectedCredits: Int
    public let addedCredits: Int
    public let projectedRank: String

    public init(
        projectedGPA4: Double,
        projectedGPA10: Double,
        deltaGPA4: Double,
        deltaGPA10: Double,
        projectedCredits: Int,
        addedCredits: Int,
        projectedRank: String
    ) {
        self.projectedGPA4 = projectedGPA4
        self.projectedGPA10 = projectedGPA10
        self.deltaGPA4 = deltaGPA4
        self.deltaGPA10 = deltaGPA10
        self.projectedCredits = projectedCredits
        self.addedCredits = addedCredits
        self.projectedRank = projectedRank
    }
}
