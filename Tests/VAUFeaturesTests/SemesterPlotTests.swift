import Testing
import VAUCore
@testable import VAUFeatures

@MainActor
@Test func chartUsesAvailableGradesAndOrdersSameYearTerms() {
    func term(_ id: String, _ grade: Double?) -> SemesterTranscript {
        .init(id: id, semesterName: "HK " + id, academicYear: "2026-2027", registeredCredits: 3,
              passedCredits: 0, courses: [.init(id: id, courseSectionCode: id, subjectName: id,
                                               credits: 3, score4: grade)])
    }
    let first = term("1", 2.5)
    let pending = term("2", nil)
    #expect(SemesterPlot.points([pending, first]).map(\.gpa) == [2.5])
    #expect(SemesterPlot.points([term("2", 0), first]).map(\.gpa) == [2.5, 0])
}
