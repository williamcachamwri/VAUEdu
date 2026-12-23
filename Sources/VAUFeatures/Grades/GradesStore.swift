import Foundation
import Observation
import os
import VAUCore

@Observable
public final class GradesStore {
    public enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "GradesStore"
    )

    public static let validCreditRange: ClosedRange<Int> = 1...6

    private let repository: any StudentDataRepository

    @ObservationIgnored private var pending: Task<Void, Never>?
    private(set) var refreshFailed = false

    public private(set) var loadState: LoadState = .idle
    public private(set) var transcriptEnvelope: CacheEnvelope<AcademicTranscript>?
    public private(set) var whatIfCourses: [WhatIfCourse] = []

    public init(
        repository: any StudentDataRepository,
        initialTranscript: CacheEnvelope<AcademicTranscript>? = nil
    ) {
        self.repository = repository
        self.transcriptEnvelope = initialTranscript
        if initialTranscript != nil {
            self.loadState = .loaded
        }
    }

    public var transcript: AcademicTranscript? {
        transcriptEnvelope?.value
    }

    public var isStale: Bool {
        transcriptEnvelope?.isStale ?? false
    }

    public var cachedAt: Date? {
        transcriptEnvelope?.cachedAt
    }

    public var hasWhatIfChanges: Bool {
        !whatIfCourses.isEmpty
    }

    public var projectedGPA: ProjectedGPA? {
        guard let transcript else { return nil }
        return GPACalculator.project(current: transcript, hypotheticalCourses: whatIfCourses)
    }

    /// Completed courses below an A grade, sorted lowest first for quick retake simulation.
    public var retakeCandidateCourses: [CourseGrade] {
        guard let transcript else { return [] }
        return transcript.semesters
            .flatMap(\.courses)
            .filter { course in
                guard course.credits > 0, let letter = course.parsedLetterGrade else {
                    return false
                }
                return letter != .a
            }
            .sorted { lhs, rhs in
                let leftPoint = lhs.score4 ?? lhs.parsedLetterGrade?.gradePoint4 ?? 4.0
                let rightPoint = rhs.score4 ?? rhs.parsedLetterGrade?.gradePoint4 ?? 4.0
                if leftPoint != rightPoint {
                    return leftPoint < rightPoint
                }
                return lhs.subjectName < rhs.subjectName
            }
    }

    public func semester(withID id: String) -> SemesterTranscript? {
        transcript?.semesters.first { $0.id == id }
    }

    public func load(forceRefresh: Bool = false) async {
        if let pending { return await pending.value }
        if !forceRefresh, !refreshFailed, let transcript, !transcript.semesters.isEmpty { return }
        let request = Task {
            defer { pending = nil }
            await fetchTranscript()
        }
        pending = request
        await request.value
    }

    private func fetchTranscript() async {
        if transcript == nil {
            loadState = .loading
        }

        do {
            let envelope = try await repository.fetchAcademicTranscript()
            refreshFailed = false
            transcriptEnvelope = envelope
            loadState = .loaded
        } catch {
            refreshFailed = true
            Self.logger.error(
                "Failed to load academic transcript: \(error.localizedDescription, privacy: .public)"
            )
            if transcript == nil {
                loadState = .failed(error.localizedDescription)
            }
        }
    }

    @discardableResult
    public func addWhatIfCourse(
        title: String = "",
        credits: Int = 3,
        expectedGrade: VietnameseLetterGrade = .a,
        isRetake: Bool = false,
        previousGrade: VietnameseLetterGrade? = nil
    ) -> WhatIfCourse {
        let clampedCredits = Self.clampCredits(credits)
        let resolvedPrevious = isRetake ? (previousGrade ?? .c) : nil
        let course = WhatIfCourse(
            title: title,
            credits: clampedCredits,
            expectedGrade: expectedGrade,
            isRetake: isRetake,
            previousGrade: resolvedPrevious
        )
        whatIfCourses.append(course)
        return course
    }

    @discardableResult
    public func addRetakeSimulation(for course: CourseGrade) -> WhatIfCourse {
        let previous = course.parsedLetterGrade ?? .c
        return addWhatIfCourse(
            title: course.subjectName,
            credits: course.credits,
            expectedGrade: .a,
            isRetake: true,
            previousGrade: previous
        )
    }

    public func updateWhatIfCourse(
        id: UUID,
        title: String? = nil,
        credits: Int? = nil,
        expectedGrade: VietnameseLetterGrade? = nil,
        isRetake: Bool? = nil,
        previousGrade: VietnameseLetterGrade?? = nil
    ) {
        guard let index = whatIfCourses.firstIndex(where: { $0.id == id }) else {
            return
        }
        let existing = whatIfCourses[index]
        let nextRetake = isRetake ?? existing.isRetake
        let candidatePrevious: VietnameseLetterGrade? = if let previousGrade {
            previousGrade
        } else {
            existing.previousGrade
        }
        let nextPrevious = nextRetake ? (candidatePrevious ?? .c) : nil

        whatIfCourses[index] = WhatIfCourse(
            id: existing.id,
            title: title ?? existing.title,
            credits: Self.clampCredits(credits ?? existing.credits),
            expectedGrade: expectedGrade ?? existing.expectedGrade,
            isRetake: nextRetake,
            previousGrade: nextPrevious
        )
    }

    public func removeWhatIfCourse(id: UUID) {
        whatIfCourses.removeAll { $0.id == id }
    }

    public func resetWhatIfCourses() {
        whatIfCourses.removeAll()
    }

    private static func clampCredits(_ raw: Int) -> Int {
        min(max(raw, validCreditRange.lowerBound), validCreditRange.upperBound)
    }
}
