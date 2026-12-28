import Foundation
import Testing
@testable import VAUCore

@Suite("ExamSlotConflictChecker")
struct ExamSlotConflictCheckerTests {
    private func lesson(
        _ name: String,
        code: String,
        day: Int,
        periods: ClosedRange<Int>,
        from: String,
        to: String,
        room: String = "CHG505"
    ) -> SemesterScheduleBlock {
        SemesterScheduleBlock(
            id: "\(code)-\(day)",
            isClassSchedule: true,
            isTheory: true,
            classCode: "26IT202",
            subjectCode: code,
            classGroupCode: code,
            subjectName: name,
            dayOfWeek: day,
            periodFrom: periods.lowerBound,
            periodTo: periods.upperBound,
            startDate: from,
            endDate: to,
            roomCode: room,
            roomName: room
        )
    }

    private func slot(_ start: String, _ end: String, left: Int = 10) -> ExamAvailableDateSlot {
        ExamAvailableDateSlot(
            examRegistrationSlotID: "\(start)-\(end)",
            startTime: start,
            endTime: end,
            remainingCapacity: left,
            totalCapacity: 40,
            roomName: "G505",
            note: nil
        )
    }

    @Test func parsesClockTextsAndVietnameseWeekdays() {
        #expect(ExamSlotConflictChecker.minutes(fromClock: "07:30") == 450)
        #expect(ExamSlotConflictChecker.minutes(fromClock: "14:05:00") == 845)
        #expect(ExamSlotConflictChecker.minutes(fromClock: "2027-01-06T18:15:00") == 1095)
        #expect(ExamSlotConflictChecker.minutes(fromClock: "bad") == nil)
        // 2027-01-06 is a Wednesday (Thứ 4); 2027-01-10 is a Sunday (CN = 8).
        #expect(ExamSlotConflictChecker.vietnameseWeekday(isoDate: "2027-01-06") == 4)
        #expect(ExamSlotConflictChecker.vietnameseWeekday(isoDate: "2027-01-10") == 8)
    }

    @Test func expandsWeeklyLessonsOnlyInsideTheirDateRangeAndWeekday() {
        let blocks = [
            lesson("Lập trình cơ bản", code: "511004", day: 4, periods: 1...4, from: "2026-12-23", to: "2027-03-10"),
            lesson("Toán cơ sở", code: "100068", day: 4, periods: 6...9, from: "2027-02-01", to: "2027-04-25"),
            lesson("Kiến trúc máy tính", code: "511003", day: 5, periods: 1...3, from: "2026-12-21", to: "2027-04-25"),
        ]
        let busy = ExamSlotConflictChecker.busyBlocks(
            on: "2027-01-06",
            classBlocks: blocks,
            registeredExams: [],
            bells: .defaultVAU
        )
        #expect(busy.count == 1)
        #expect(busy.first?.title == "Lập trình cơ bản")
        #expect(busy.first?.startMinutes == 7 * 60)
        #expect(busy.first?.endMinutes == 10 * 60 + 30)
        #expect(busy.first?.room == "G505")
        #expect(busy.first?.periodLabel == "T1–4")
    }

    @Test func classifiesConflictTightAndFreeSlots() {
        let blocks = [
            lesson("Lập trình cơ bản", code: "511004", day: 4, periods: 1...4, from: "2026-12-23", to: "2027-03-10"),
        ]
        let busy = ExamSlotConflictChecker.busyBlocks(
            on: "2027-01-06",
            classBlocks: blocks,
            registeredExams: [],
            bells: .defaultVAU
        )

        let overlapping = ExamSlotConflictChecker.evaluate(slotStart: "09:00", slotEnd: "09:45", busy: busy)
        #expect(overlapping.isConflict)

        // Lesson ends at 10:30, exam starts at 10:40 — no overlap but only 10 minutes apart.
        if case let .tight(block, gap) = ExamSlotConflictChecker.evaluate(slotStart: "10:40", slotEnd: "11:25", busy: busy) {
            #expect(block.title == "Lập trình cơ bản")
            #expect(gap == 10)
        } else {
            Issue.record("Expected a tight fit")
        }

        #expect(ExamSlotConflictChecker.evaluate(slotStart: "14:30", slotEnd: "15:15", busy: busy) == .free)
        #expect(
            ExamSlotConflictChecker.evaluate(slotStart: "14:30", slotEnd: "15:15", busy: [], scheduleVerified: false)
                == .unknown
        )
        _ = slot("14:30", "15:15")
    }

    @Test func flagsOtherBookedExamsButNeverTheOneBeingRebooked() {
        func exam(id: String, period: String, section: String, start: String, end: String) -> ExamRegistrationItem {
            ExamRegistrationItem(
                id: id,
                examPeriodID: period,
                examPeriodName: "Thi cuối kỳ",
                courseSectionID: section,
                courseSectionCode: section,
                courseSectionName: "Môn \(section)",
                academicYearID: nil,
                academicYearName: nil,
                semesterID: nil,
                semesterName: nil,
                examDate: "2027-01-06",
                examStartTime: start,
                examEndTime: end,
                examDurationMinutes: 45,
                examFormat: nil,
                examFormatTitle: nil,
                examSessionName: nil,
                examSessionStatus: "scheduled",
                examSessionType: "FINAL",
                sittingNumber: 1,
                subjectCredit: 2,
                examRegistrationStatus: nil,
                roomName: "CHG306",
                computerName: nil,
                documentNote: nil,
                note: nil,
                canExam: true,
                canExamReason: nil,
                isNonOnlineMCQ: false
            )
        }
        let other = exam(id: "r1", period: "ep-1", section: "cs-A", start: "13:00:00", end: "13:45:00")
        let same = exam(id: "r2", period: "ep-2", section: "cs-B", start: "15:00:00", end: "15:45:00")

        let busy = ExamSlotConflictChecker.busyBlocks(
            on: "2027-01-06",
            classBlocks: [],
            registeredExams: [other, same],
            bells: .defaultVAU,
            excludingExamPeriodID: "ep-2",
            excludingCourseSectionID: "cs-B"
        )
        #expect(busy.count == 1)
        #expect(busy.first?.kind == .exam)
        #expect(busy.first?.room == "G306")
        #expect(ExamSlotConflictChecker.evaluate(slotStart: "13:30", slotEnd: "14:15", busy: busy).isConflict)
    }
}
