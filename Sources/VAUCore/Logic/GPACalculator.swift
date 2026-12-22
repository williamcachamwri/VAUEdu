import Foundation

public enum GPACalculator: Sendable {
    public static func project(
        current: AcademicTranscript,
        hypotheticalCourses: [WhatIfCourse]
    ) -> ProjectedGPA {
        project(overview: current.overview, hypotheticalCourses: hypotheticalCourses)
    }

    public static func project(
        overview: AcademicOverview,
        hypotheticalCourses: [WhatIfCourse]
    ) -> ProjectedGPA {
        let baseCredits = max(0, overview.cumulativeCredits)
        var totalCredits = baseCredits
        var addedCredits = 0
        var weighted4 = overview.cumulativeGPA4 * Double(baseCredits)
        var weighted10 = overview.cumulativeGPA10 * Double(baseCredits)

        for course in hypotheticalCourses where course.credits > 0 {
            let weight = Double(course.credits)
            if course.isRetake, let previous = course.previousGrade, previous.isPassing {
                // Passing retakes replace existing credit points without inflating earned credit count.
                weighted4 += (course.expectedGrade.gradePoint4 - previous.gradePoint4) * weight
                weighted10 += (course.expectedGrade.representativeScore10 - previous.representativeScore10) * weight
                continue
            }

            if course.isRetake && !course.expectedGrade.isPassing {
                continue
            }

            totalCredits += course.credits
            addedCredits += course.credits
            weighted4 += course.expectedGrade.gradePoint4 * weight
            weighted10 += course.expectedGrade.representativeScore10 * weight
        }

        let projected4: Double
        let projected10: Double
        if totalCredits > 0 {
            projected4 = min(max(weighted4 / Double(totalCredits), 0), 4.0)
            projected10 = min(max(weighted10 / Double(totalCredits), 0), 10.0)
        } else {
            projected4 = 0
            projected10 = 0
        }

        return ProjectedGPA(
            projectedGPA4: projected4,
            projectedGPA10: projected10,
            deltaGPA4: projected4 - overview.cumulativeGPA4,
            deltaGPA10: projected10 - overview.cumulativeGPA10,
            projectedCredits: totalCredits,
            addedCredits: addedCredits,
            projectedRank: academicRank(forGPA4: projected4)
        )
    }

    public static func academicRank(forGPA4 gpa4: Double) -> String {
        switch gpa4 {
        case 3.60...: "Xuất sắc"
        case 3.20..<3.60: "Giỏi"
        case 2.50..<3.20: "Khá"
        case 2.00..<2.50: "Trung bình"
        case 1.00..<2.00: "Yếu"
        default: "Kém"
        }
    }

    public static func semesterSummary(
        for courses: [CourseGrade]
    ) -> (gpa4: Double, gpa10: Double, passedCredits: Int) {
        var totalCredits = 0
        var passedCredits = 0
        var weighted4 = 0.0
        var weighted10 = 0.0

        for course in courses where course.credits > 0 {
            let resolved4 = course.score4 ?? course.parsedLetterGrade?.gradePoint4
            let resolved10 = course.totalScore10 ?? course.parsedLetterGrade?.representativeScore10
            guard let resolved4, let resolved10 else { continue }

            totalCredits += course.credits
            weighted4 += resolved4 * Double(course.credits)
            weighted10 += resolved10 * Double(course.credits)

            let passed = course.isPassed ?? (resolved4 >= 1.0)
            if passed {
                passedCredits += course.credits
            }
        }

        guard totalCredits > 0 else {
            return (0, 0, 0)
        }
        return (
            gpa4: weighted4 / Double(totalCredits),
            gpa10: weighted10 / Double(totalCredits),
            passedCredits: passedCredits
        )
    }
}
