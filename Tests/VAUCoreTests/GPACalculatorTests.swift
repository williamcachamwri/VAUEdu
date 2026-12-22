import Testing
import VAUCore

@Suite("GPACalculator")
struct GPACalculatorTests {
    @Test func projectsCumulativeGPAForNewCourses() {
        let overview = AcademicOverview(
            cumulativeGPA4: 3.00,
            cumulativeGPA10: 7.50,
            cumulativeCredits: 60,
            registeredCredits: 60,
            debtCredits: 0,
            requiredCredits: 132,
            academicRank: "Khá"
        )
        let transcript = AcademicTranscript(overview: overview, semesters: [])

        let projected = GPACalculator.project(
            current: transcript,
            hypotheticalCourses: [
                WhatIfCourse(title: "Kỹ thuật phần mềm", credits: 20, expectedGrade: .a),
            ]
        )

        #expect(abs(projected.projectedGPA4 - 3.25) < 0.0001)
        #expect(abs(projected.deltaGPA4 - 0.25) < 0.0001)
        #expect(projected.projectedCredits == 80)
        #expect(projected.addedCredits == 20)
        #expect(projected.projectedRank == "Giỏi")
    }

    @Test func retakeReplacesPassingGradeWithoutInflatingCredits() {
        let overview = AcademicOverview(
            cumulativeGPA4: 3.00,
            cumulativeGPA10: 7.40,
            cumulativeCredits: 30,
            registeredCredits: 30,
            debtCredits: 0,
            requiredCredits: 132,
            academicRank: "Khá"
        )

        let projected = GPACalculator.project(
            overview: overview,
            hypotheticalCourses: [
                WhatIfCourse(
                    title: "Giải tích 1",
                    credits: 3,
                    expectedGrade: .a,
                    isRetake: true,
                    previousGrade: .d
                ),
            ]
        )

        // Replacing D (1.0) with A (4.0) on 3 credits adds +9.0 quality points over 30 credits = +0.30.
        #expect(projected.projectedCredits == 30)
        #expect(projected.addedCredits == 0)
        #expect(abs(projected.projectedGPA4 - 3.30) < 0.0001)
        #expect(projected.projectedRank == "Giỏi")
    }

    @Test func handlesZeroCreditsAndComputesSemesterSummary() {
        let emptyOverview = AcademicOverview(
            cumulativeGPA4: 0,
            cumulativeGPA10: 0,
            cumulativeCredits: 0,
            registeredCredits: 0,
            debtCredits: 0,
            requiredCredits: 132,
            academicRank: "--"
        )
        let emptyProjected = GPACalculator.project(overview: emptyOverview, hypotheticalCourses: [])
        #expect(emptyProjected.projectedGPA4 == 0)
        #expect(emptyProjected.projectedCredits == 0)

        let summary = GPACalculator.semesterSummary(for: [
            CourseGrade(
                id: "1",
                courseSectionCode: "CS1",
                subjectName: "Cấu trúc dữ liệu",
                credits: 3,
                totalScore10: 9.0,
                score4: 4.0,
                letterGrade: "A",
                isPassed: true
            ),
            CourseGrade(
                id: "2",
                courseSectionCode: "CS2",
                subjectName: "Xác suất thống kê",
                credits: 3,
                totalScore10: 7.4,
                score4: 3.0,
                letterGrade: "B",
                isPassed: true
            ),
        ])
        #expect(abs(summary.gpa4 - 3.5) < 0.0001)
        #expect(abs(summary.gpa10 - 8.2) < 0.0001)
        #expect(summary.passedCredits == 6)
    }
}
