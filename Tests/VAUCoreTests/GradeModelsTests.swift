import Testing
import VAUCore

@Suite("GradeModels")
struct GradeModelsTests {
    @Test(arguments: [
        (9.2, VietnameseLetterGrade.a, 4.0),
        (8.5, VietnameseLetterGrade.a, 4.0),
        (8.1, VietnameseLetterGrade.bPlus, 3.5),
        (7.2, VietnameseLetterGrade.b, 3.0),
        (6.6, VietnameseLetterGrade.cPlus, 2.5),
        (5.5, VietnameseLetterGrade.c, 2.0),
        (5.1, VietnameseLetterGrade.dPlus, 1.5),
        (4.0, VietnameseLetterGrade.d, 1.0),
        (3.9, VietnameseLetterGrade.f, 0.0),
    ])
    func convertsTenScaleToVietnameseLetterGrade(
        score10: Double,
        expectedLetter: VietnameseLetterGrade,
        expectedGPA4: Double
    ) {
        let converted = VietnameseLetterGrade.from(score10: score10)
        #expect(converted == expectedLetter)
        #expect(converted.gradePoint4 == expectedGPA4)
    }

    @Test func academicOverviewClampsCreditCompletionRatio() {
        let normal = AcademicOverview(
            cumulativeGPA4: 3.42,
            cumulativeGPA10: 8.31,
            cumulativeCredits: 90,
            registeredCredits: 93,
            debtCredits: 0,
            requiredCredits: 132,
            academicRank: "Giỏi"
        )
        #expect(abs(normal.creditCompletionRatio - (90.0 / 132.0)) < 0.0001)

        let zeroRequired = AcademicOverview(
            cumulativeGPA4: 0,
            cumulativeGPA10: 0,
            cumulativeCredits: 12,
            registeredCredits: 12,
            debtCredits: 0,
            requiredCredits: 0,
            academicRank: "--"
        )
        #expect(zeroRequired.creditCompletionRatio == 0)

        let exceeded = AcademicOverview(
            cumulativeGPA4: 3.8,
            cumulativeGPA10: 9.0,
            cumulativeCredits: 140,
            registeredCredits: 140,
            debtCredits: 0,
            requiredCredits: 132,
            academicRank: "Xuất sắc"
        )
        #expect(exceeded.creditCompletionRatio == 1.0)
    }

    @Test func courseGradeResolvesLetterFromStringOrTenScaleFallback() {
        let explicit = CourseGrade(
            id: "c1",
            courseSectionCode: "0101001",
            subjectName: "Lập trình Swift",
            credits: 3,
            totalScore10: 8.2,
            score4: 3.5,
            letterGrade: " b+ ",
            isPassed: true
        )
        #expect(explicit.parsedLetterGrade == .bPlus)

        let inferred = CourseGrade(
            id: "c2",
            courseSectionCode: "0101002",
            subjectName: "Mạng máy tính",
            credits: 3,
            totalScore10: 8.8
        )
        #expect(inferred.parsedLetterGrade == .a)
    }
}
