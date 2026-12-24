import Foundation

/// A week of classroom information plus compact VAU LMS progress & soonest-due assignments,
/// with no account, credentials, student ID or exam seat.
public struct WidgetAgenda: Codable, Equatable, Sendable {
    public static let kind = "VAUClassSchedule"

    public struct Class: Codable, Equatable, Sendable {
        public let subject: String
        public let room: String?
        public let start: Date
        public let end: Date
        public let isExam: Bool
    }

    public struct LMSTask: Codable, Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let courseName: String
        public let dueDate: Date?
        public let kind: LMSDeadlineKind
        public let allowsLateSubmission: Bool

        public init(
            id: String,
            title: String,
            courseName: String,
            dueDate: Date? = nil,
            kind: LMSDeadlineKind = .assignment,
            allowsLateSubmission: Bool = false
        ) {
            self.id = id
            self.title = title
            self.courseName = courseName
            self.dueDate = dueDate
            self.kind = kind
            self.allowsLateSubmission = allowsLateSubmission
        }

        public func isOverdue(at now: Date) -> Bool {
            guard let dueDate else { return false }
            return dueDate < now
        }
    }

    public struct LMSSnapshot: Codable, Equatable, Sendable {
        public let activeSemesterLabel: String?
        public let percentageInt: Int
        public let completedTasks: Int
        public let totalTasks: Int
        public let pendingTasks: Int
        public let submittedLateCount: Int
        public let tasks: [LMSTask]
        public let updatedAt: Date

        public init(
            activeSemesterLabel: String? = nil,
            percentageInt: Int,
            completedTasks: Int,
            totalTasks: Int,
            pendingTasks: Int,
            submittedLateCount: Int = 0,
            tasks: [LMSTask] = [],
            updatedAt: Date = Date()
        ) {
            self.activeSemesterLabel = activeSemesterLabel
            self.percentageInt = min(max(percentageInt, 0), 100)
            self.completedTasks = max(0, completedTasks)
            self.totalTasks = max(0, totalTasks)
            self.pendingTasks = max(0, pendingTasks)
            self.submittedLateCount = max(0, submittedLateCount)
            self.tasks = tasks
            self.updatedAt = updatedAt
        }

        /// Builds a compact, widget-safe LMS progress snapshot with upcoming assignments sorted
        /// soonest-due FIRST, followed by actionable overdue tasks and undated active assignments.
        public init(from overview: LMSDashboardOverview, now: Date = Date(), maxTasks: Int = 6) {
            let summary = overview.makeProgressSummary(now: now)
            self.activeSemesterLabel = summary.activeSemesterLabel
            self.percentageInt = summary.percentageInt
            self.completedTasks = summary.completedTasks
            self.totalTasks = summary.totalTasks
            self.pendingTasks = summary.pendingTasks
            self.submittedLateCount = summary.submittedLateCount
            self.updatedAt = overview.fetchedAt

            let courseByID = Dictionary(uniqueKeysWithValues: overview.courses.map { ($0.id, $0) })
            var collected: [LMSTask] = []
            var seenIDs = Set<String>()

            // 1. All actionable deadlines (future soonest-first, then late-submittable overdue).
            for deadline in summary.upcomingDeadlines {
                guard seenIDs.insert(deadline.id).inserted else { continue }
                collected.append(
                    LMSTask(
                        id: deadline.id,
                        title: deadline.title,
                        courseName: deadline.courseName,
                        dueDate: deadline.dueDate,
                        kind: deadline.kind,
                        allowsLateSubmission: deadline.allowsLateSubmission
                    )
                )
            }

            // 2. Remaining open/unsubmitted assignments & quizzes without a due date.
            for assign in overview.assignments where !assign.isSubmitted && assign.dueDate == nil {
                guard seenIDs.insert(assign.deadlineID).inserted else { continue }
                let courseName = courseByID[assign.courseID]?.cleanTitle ?? assign.courseName
                collected.append(
                    LMSTask(
                        id: assign.deadlineID,
                        title: assign.name,
                        courseName: courseName,
                        dueDate: nil,
                        kind: .assignment,
                        allowsLateSubmission: true
                    )
                )
            }

            for quiz in overview.quizzes where !quiz.isFinished && quiz.timeClose == nil {
                let qid = "quiz-\(quiz.id)"
                guard seenIDs.insert(qid).inserted else { continue }
                let courseName = courseByID[quiz.courseID]?.cleanTitle ?? quiz.courseName
                collected.append(
                    LMSTask(
                        id: qid,
                        title: quiz.name,
                        courseName: courseName,
                        dueDate: nil,
                        kind: .quiz,
                        allowsLateSubmission: quiz.canAttempt
                    )
                )
            }

            self.tasks = Array(collected.prefix(maxTasks))
        }

        public var progressFraction: Double {
            if totalTasks > 0 {
                return min(max(Double(completedTasks) / Double(totalTasks), 0), 1)
            }
            return min(max(Double(percentageInt) / 100.0, 0), 1)
        }

        /// Returns tasks prioritized for widget display at `date`:
        /// 1. Upcoming deadlines soonest-due FIRST
        /// 2. Actionable overdue tasks (still accepting late submissions)
        /// 3. Active unsubmitted tasks with no fixed due date
        public func prioritizedTasks(at date: Date) -> [LMSTask] {
            let upcoming = tasks
                .filter { task in
                    guard let due = task.dueDate else { return false }
                    return due >= date.addingTimeInterval(-1800)
                }
                .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }

            let lateActionable = tasks
                .filter { task in
                    guard let due = task.dueDate else { return false }
                    return due < date.addingTimeInterval(-1800) && task.allowsLateSubmission
                }
                .sorted { ($0.dueDate ?? .distantPast) > ($1.dueDate ?? .distantPast) }

            let undated = tasks.filter { $0.dueDate == nil }
            return upcoming + lateActionable + undated
        }
    }

    public let language: AppLanguage
    public let expiresAt: Date
    public let classes: [Class]
    public let lms: LMSSnapshot?

    private enum CodingKeys: String, CodingKey {
        case language, expiresAt, classes, lms
    }

    public init(
        entries: [ScheduleEntry],
        bells: PeriodClockSchedule,
        language: AppLanguage,
        date: Date,
        lms: LMSSnapshot? = nil,
        calendar: Calendar = .current
    ) {
        self.language = language
        var week = calendar
        week.firstWeekday = 2
        let cutoff = week.dateInterval(of: .weekOfYear, for: date)?.end ?? date
        expiresAt = cutoff
        let start = week.startOfDay(for: date)
        classes = entries.compactMap { entry -> Class? in
            guard let slot = bells.resolveTimeInterval(for: entry, calendar: week),
                  slot.duration > 0, slot.start >= start, slot.start < cutoff else { return nil }
            return Class(subject: entry.subjectName, room: entry.displayRoomCode, start: slot.start,
                         end: slot.end, isExam: entry.kind.isExam)
        }.sorted { $0.start < $1.start }.prefix(48).map { $0 }
        self.lms = lms
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.language = try c.decode(AppLanguage.self, forKey: .language)
        self.expiresAt = try c.decode(Date.self, forKey: .expiresAt)
        self.classes = try c.decode([Class].self, forKey: .classes)
        self.lms = try c.decodeIfPresent(LMSSnapshot.self, forKey: .lms)
    }

    public func remaining(at date: Date) -> [Class] {
        guard date < expiresAt else { return [] }
        return classes.filter { $0.end > date }
    }

    /// WidgetKit can advance between classes and LMS deadlines even if the app is suspended.
    public func refreshDates(from now: Date, calendar: Calendar = .current) -> [Date] {
        var dates: Set<Date> = [now]
        if now < expiresAt {
            dates.insert(expiresAt)
            for item in classes {
                for date in [calendar.startOfDay(for: item.start), item.start, item.end]
                where date > now && date < expiresAt {
                    dates.insert(date)
                }
            }
        }
        if let lms {
            let horizon = now.addingTimeInterval(7 * 86_400)
            for task in lms.tasks {
                guard let due = task.dueDate, due > now, due <= horizon else { continue }
                dates.insert(due)
                let sixHoursBefore = due.addingTimeInterval(-6 * 3600)
                if sixHoursBefore > now {
                    dates.insert(sixHoursBefore)
                }
            }
        }
        return dates.sorted()
    }
}
