import Foundation
import Testing
import VAUCore

@Suite("ScheduleModels")
struct ScheduleModelsTests {
    @Test func scheduleEntryAutoNormalizesRoomAndBuildsLMSLink() throws {
        let entry = ScheduleEntry(
            id: "sched-1",
            kind: .lesson,
            courseCode: "010100123401",
            subjectName: "Cấu trúc dữ liệu và giải thuật",
            roomCode: "Phòng A.303",
            date: Date(timeIntervalSince1970: 1_766_384_400),
            startPeriod: 4,
            endPeriod: 2,
            startTimeText: "07:50",
            endTimeText: "10:20",
            lecturerName: "TS. Lê Hoàng Nam"
        )

        #expect(entry.startPeriod == 2)
        #expect(entry.endPeriod == 4)
        #expect(entry.periodRangeLabel == "2 - 4")
        #expect(!entry.kind.isExam)
        #expect(entry.normalizedRoom?.canonicalCode == "A303")
        #expect(entry.normalizedRoom?.buildingID == "toaA")

        let url = try #require(entry.lmsCourseURL())
        #expect(url.absoluteString == "https://lms.vau.edu.vn/course/view.php?idnumber=010100123401")
    }

    @Test func examEntryCarriesMetadataAndMapsF100Room() throws {
        let exam = ScheduleEntry(
            id: "exam-1",
            kind: .exam(
                ExamMetadata(
                    formatTitle: "Thi trắc nghiệm",
                    sitting: 1,
                    seatNumber: "24",
                    durationMinutes: 60,
                    isFinalExam: true
                )
            ),
            courseCode: "010100567802",
            subjectName: "An toàn hàng không",
            roomCode: "Phòng thi F100",
            date: Date(timeIntervalSince1970: 1_766_470_800),
            startPeriod: 7,
            endPeriod: 8
        )

        #expect(exam.kind.isExam)
        let metadata = try #require(exam.kind.examMetadata)
        #expect(metadata.seatNumber == "24")
        #expect(metadata.durationMinutes == 60)
        #expect(exam.normalizedRoom?.canonicalCode == "F100")
        #expect(exam.normalizedRoom?.buildingID == "toaH")
        #expect(exam.normalizedRoom?.floorIndex == 0)
    }
}
