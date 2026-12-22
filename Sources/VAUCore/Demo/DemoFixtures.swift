import Foundation

public enum DemoFixtures: Sendable {
    public static let studentCode = "2254810128"

    public static let identity = StudentIdentity(
        accountID: "demo-student-2254810128",
        studentCode: studentCode,
        fullName: "Nguyễn Minh Khang",
        email: "2254810128@vau.edu.vn",
        role: .student,
        sessionID: "demo-session-vau"
    )

    public static let sessionContext = SessionContext(
        mode: .demo,
        identity: identity,
        profileConfirmed: true
    )

    public static let summaryProfile = StudentSummaryProfile(
        studentCode: studentCode,
        fullName: "Nguyễn Minh Khang",
        className: "22ĐHTH01",
        major: "Công nghệ thông tin",
        faculty: "Khoa Công nghệ thông tin",
        dateOfBirth: "14/08/2004",
        academicStatus: "Đang học"
    )

    public static let fullProfile = StudentFullProfile(
        summary: summaryProfile,
        basic: BasicInfo(
            studentID: studentCode,
            status: "Đang học",
            gender: "Nam",
            dateOfBirth: "14/08/2004",
            birthplace: "TP. Hồ Chí Minh",
            nativePlace: "Bình Định",
            classRole: "Lớp phó học tập",
            ethnicity: "Kinh",
            religion: "Không",
            nationality: "Việt Nam"
        ),
        identityCard: IdentityCardInfo(
            identityNumber: "079204018291",
            issuedDate: "12/05/2021",
            issuedPlace: "Cục Cảnh sát QLHC về TTXH"
        ),
        academic: AcademicInfo(
            level: "Đại học",
            courseYear: "2022 - 2026",
            major: "Công nghệ thông tin",
            specialization: "Kỹ thuật phần mềm hàng không",
            faculty: "Khoa Công nghệ thông tin",
            secondMajor: nil,
            className: "22ĐHTH01",
            campus: "Cơ sở 1 - 104 Nguyễn Văn Trỗi",
            trainingType: "Chính quy"
        ),
        advisor: AdvisorInfo(
            homeroomTeacherName: "ThS. Trần Quốc Bảo",
            homeroomTeacherPhone: "0903812445",
            academicAdvisorName: "TS. Lê Hoàng Nam",
            academicAdvisorPhone: "0918442109"
        ),
        contact: ContactInfo(
            phone: "0934810128",
            email: "2254810128@vau.edu.vn",
            secondaryEmail: "minhkhang.dev@gmail.com",
            contactAddress: "18A/1 Cộng Hòa, Phường Tân Sơn Nhất, TP. Hồ Chí Minh",
            permanentAddress: "104 Nguyễn Văn Trỗi, Phường Phú Nhuận, TP. Hồ Chí Minh"
        ),
        bank: BankInfo(
            accountNumber: "19038844120018",
            accountHolderName: "NGUYEN MINH KHANG",
            bankName: "Vietcombank",
            branchName: "Chi nhánh Tân Bình"
        ),
        insurance: InsuranceInfo(
            socialInsuranceCode: "7922548101",
            healthInsuranceCode: "SV4797922548101",
            healthInsuranceValidFrom: "01/01/2026",
            healthInsuranceValidTo: "31/12/2026",
            registeredHospital: "Bệnh viện Quận Phú Nhuận"
        ),
        youthPolicy: YouthPolicyInfo(
            youthUnionJoinDate: "26/03/2020",
            priorityCategory: "Không",
            region: "Khu vực 3",
            policyCategory: "Sinh viên chính quy"
        ),
        entranceScore: EntranceScoreInfo(
            totalScore: "25.40",
            academicRanking: "Giỏi",
            highSchoolName: "THPT Phú Nhuận",
            graduationYear: "2022"
        ),
        familyRelations: [
            FamilyRelation(
                id: "fam-father",
                relationType: "Cha",
                fullName: "Nguyễn Văn Hùng",
                yearOfBirth: "1974",
                occupation: "Kỹ sư bảo dưỡng tàu bay",
                phone: "0908112233"
            ),
            FamilyRelation(
                id: "fam-mother",
                relationType: "Mẹ",
                fullName: "Trần Thị Lan Anh",
                yearOfBirth: "1977",
                occupation: "Kế toán trưởng",
                phone: "0909445566"
            ),
            FamilyRelation(
                id: "fam-sister",
                relationType: "Em gái",
                fullName: "Nguyễn Ngọc Bảo Trân",
                yearOfBirth: "2009",
                occupation: "Học sinh THPT",
                phone: nil
            ),
        ]
    )

    public static let semesters: [SemesterInfo] = [
        SemesterInfo(id: 20261, name: "Học kỳ 1 (2026 - 2027)", academicYear: "2026 - 2027", isActive: true),
        SemesterInfo(id: 20252, name: "Học kỳ 2 (2025 - 2026)", academicYear: "2025 - 2026", isActive: false),
        SemesterInfo(id: 20251, name: "Học kỳ 1 (2025 - 2026)", academicYear: "2025 - 2026", isActive: false),
        SemesterInfo(id: 20242, name: "Học kỳ 2 (2024 - 2025)", academicYear: "2024 - 2025", isActive: false),
    ]

    public static func scheduleEntries(
        around referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [ScheduleEntry] {
        let today = calendar.startOfDay(for: referenceDate)
        let day = { (offset: Int) -> Date in
            calendar.date(byAdding: .day, value: offset, to: today) ?? today
        }

        let lessons: [ScheduleEntry] = [
            ScheduleEntry(
                id: "demo-today-morning",
                kind: .lesson,
                courseCode: "010100420101",
                subjectName: "Kiến trúc hệ thống hàng không",
                roomCode: "A303",
                date: day(0),
                startPeriod: 1,
                endPeriod: 3,
                startTimeText: "07:00",
                endTimeText: "09:40",
                lecturerName: "TS. Lê Hoàng Nam",
                campusName: "Cơ sở 1"
            ),
            ScheduleEntry(
                id: "demo-today-afternoon",
                kind: .lesson,
                courseCode: "010100420502",
                subjectName: "Phát triển ứng dụng iOS nâng cao",
                roomCode: "G506",
                date: day(0),
                startPeriod: 7,
                endPeriod: 9,
                startTimeText: "13:20",
                endTimeText: "16:00",
                lecturerName: "ThS. Trần Quốc Bảo",
                campusName: "Cơ sở 2"
            ),
            ScheduleEntry(
                id: "demo-day1-lab",
                kind: .lesson,
                courseCode: "010100420901",
                subjectName: "Thực hành An toàn thông tin",
                roomCode: "Phòng máy E01",
                date: day(1),
                startPeriod: 2,
                endPeriod: 4,
                startTimeText: "07:50",
                endTimeText: "10:30",
                lecturerName: "ThS. Phạm Minh Tuấn",
                campusName: "Cơ sở 1"
            ),
            ScheduleEntry(
                id: "demo-day2-lecture",
                kind: .lesson,
                courseCode: "010100421201",
                subjectName: "Học máy ứng dụng trong không lưu",
                roomCode: "D13",
                date: day(2),
                startPeriod: 6,
                endPeriod: 8,
                startTimeText: "12:30",
                endTimeText: "15:10",
                lecturerName: "PGS.TS. Võ Thành Đạt",
                campusName: "Cơ sở 1"
            ),
            ScheduleEntry(
                id: "demo-day3-lab",
                kind: .lesson,
                courseCode: "010100421402",
                subjectName: "Cơ sở dữ liệu phân tán",
                roomCode: "A113",
                date: day(3),
                startPeriod: 1,
                endPeriod: 3,
                startTimeText: "07:00",
                endTimeText: "09:40",
                lecturerName: "ThS. Nguyễn Thị Thu Hà",
                campusName: "Cơ sở 1"
            ),
            ScheduleEntry(
                id: "demo-prev-day",
                kind: .lesson,
                courseCode: "010100420301",
                subjectName: "Quản trị dự án phần mềm",
                roomCode: "G405",
                date: day(-1),
                startPeriod: 3,
                endPeriod: 5,
                startTimeText: "08:50",
                endTimeText: "11:30",
                lecturerName: "TS. Đặng Hải Đăng",
                campusName: "Cơ sở 2"
            ),
            ScheduleEntry(
                id: "demo-next-week",
                kind: .lesson,
                courseCode: "010100420101",
                subjectName: "Kiến trúc hệ thống hàng không",
                roomCode: "A303",
                date: day(7),
                startPeriod: 1,
                endPeriod: 3,
                startTimeText: "07:00",
                endTimeText: "09:40",
                lecturerName: "TS. Lê Hoàng Nam",
                campusName: "Cơ sở 1"
            ),
        ]

        return lessons + examEntries(around: referenceDate, calendar: calendar)
    }

    public static func examEntries(
        around referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [ScheduleEntry] {
        let today = calendar.startOfDay(for: referenceDate)
        let day = { (offset: Int) -> Date in
            calendar.date(byAdding: .day, value: offset, to: today) ?? today
        }

        return [
            ScheduleEntry(
                id: "demo-exam-g506",
                kind: .exam(
                    ExamMetadata(
                        formatTitle: "Trắc nghiệm máy tính",
                        sitting: 1,
                        seatNumber: "042",
                        durationMinutes: 60,
                        isFinalExam: true,
                        notes: "Mang theo thẻ sinh viên và CCCD bản chính."
                    )
                ),
                courseCode: "010100420502",
                subjectName: "Phát triển ứng dụng iOS nâng cao",
                roomCode: "Phòng thi G506",
                date: day(4),
                startPeriod: 2,
                endPeriod: 3,
                startTimeText: "08:00",
                endTimeText: "09:00",
                campusName: "Cơ sở 2"
            ),
            ScheduleEntry(
                id: "demo-exam-f100",
                kind: .exam(
                    ExamMetadata(
                        formatTitle: "Tự luận tập trung",
                        sitting: 1,
                        seatNumber: "118",
                        durationMinutes: 90,
                        isFinalExam: true,
                        notes: "Có mặt trước giờ thi 15 phút tại Hội trường F100 - Dãy H."
                    )
                ),
                courseCode: "010100420101",
                subjectName: "Kiến trúc hệ thống hàng không",
                roomCode: "F100",
                date: day(9),
                startPeriod: 7,
                endPeriod: 8,
                startTimeText: "13:30",
                endTimeText: "15:00",
                campusName: "Cơ sở 2"
            ),
        ]
    }

    public static let transcript = AcademicTranscript(
        overview: AcademicOverview(
            cumulativeGPA4: 3.46,
            cumulativeGPA10: 8.38,
            cumulativeCredits: 92,
            registeredCredits: 95,
            debtCredits: 0,
            requiredCredits: 132,
            academicRank: "Giỏi"
        ),
        semesters: [
            SemesterTranscript(
                id: "20261",
                semesterName: "Học kỳ 1 (2026 - 2027)",
                academicYear: "2026 - 2027",
                semesterGPA4: 3.65,
                semesterGPA10: 8.68,
                semesterRank: "Xuất sắc",
                registeredCredits: 15,
                passedCredits: 15,
                conductScore: 92,
                conductRank: "Xuất sắc",
                courses: [
                    CourseGrade(
                        id: "20261-1",
                        courseSectionCode: "010100420101",
                        subjectName: "Kiến trúc hệ thống hàng không",
                        credits: 3,
                        selfStudyScore: 9.0,
                        midterm1Score: 8.5,
                        processScore: 8.8,
                        finalExamScore: 8.7,
                        totalScore10: 8.8,
                        score4: 4.0,
                        letterGrade: "A",
                        rank: "Giỏi",
                        isPassed: true,
                        facultyName: "Khoa Công nghệ thông tin"
                    ),
                    CourseGrade(
                        id: "20261-2",
                        courseSectionCode: "010100420502",
                        subjectName: "Phát triển ứng dụng iOS nâng cao",
                        credits: 3,
                        selfStudyScore: 9.5,
                        midterm1Score: 9.0,
                        processScore: 9.2,
                        finalExamScore: 9.0,
                        totalScore10: 9.1,
                        score4: 4.0,
                        letterGrade: "A",
                        rank: "Xuất sắc",
                        isPassed: true,
                        facultyName: "Khoa Công nghệ thông tin"
                    ),
                    CourseGrade(
                        id: "20261-3",
                        courseSectionCode: "010100420901",
                        subjectName: "An toàn thông tin mạng",
                        credits: 3,
                        midterm1Score: 8.0,
                        processScore: 8.2,
                        finalExamScore: 8.3,
                        totalScore10: 8.3,
                        score4: 3.5,
                        letterGrade: "B+",
                        rank: "Khá",
                        isPassed: true,
                        facultyName: "Khoa Công nghệ thông tin"
                    ),
                    CourseGrade(
                        id: "20261-4",
                        courseSectionCode: "010100421201",
                        subjectName: "Học máy ứng dụng trong không lưu",
                        credits: 3,
                        midterm1Score: 8.4,
                        processScore: 8.5,
                        finalExamScore: 8.6,
                        totalScore10: 8.6,
                        score4: 4.0,
                        letterGrade: "A",
                        rank: "Giỏi",
                        isPassed: true,
                        facultyName: "Khoa Công nghệ thông tin"
                    ),
                    CourseGrade(
                        id: "20261-5",
                        courseSectionCode: "010100421402",
                        subjectName: "Cơ sở dữ liệu phân tán",
                        credits: 3,
                        midterm1Score: 7.5,
                        processScore: 7.8,
                        finalExamScore: 7.6,
                        totalScore10: 7.7,
                        score4: 3.0,
                        letterGrade: "B",
                        rank: "Khá",
                        isPassed: true,
                        facultyName: "Khoa Công nghệ thông tin"
                    ),
                ]
            ),
            SemesterTranscript(
                id: "20252",
                semesterName: "Học kỳ 2 (2025 - 2026)",
                academicYear: "2025 - 2026",
                semesterGPA4: 3.50,
                semesterGPA10: 8.42,
                semesterRank: "Giỏi",
                registeredCredits: 16,
                passedCredits: 16,
                conductScore: 89,
                conductRank: "Tốt",
                courses: [
                    CourseGrade(
                        id: "20252-1",
                        courseSectionCode: "010100350101",
                        subjectName: "Kỹ thuật phần mềm",
                        credits: 4,
                        midterm1Score: 8.8,
                        processScore: 8.9,
                        finalExamScore: 8.6,
                        totalScore10: 8.7,
                        score4: 4.0,
                        letterGrade: "A",
                        isPassed: true
                    ),
                    CourseGrade(
                        id: "20252-2",
                        courseSectionCode: "010100350201",
                        subjectName: "Mạng máy tính nâng cao",
                        credits: 3,
                        midterm1Score: 8.0,
                        processScore: 8.1,
                        finalExamScore: 8.2,
                        totalScore10: 8.2,
                        score4: 3.5,
                        letterGrade: "B+",
                        isPassed: true
                    ),
                    CourseGrade(
                        id: "20252-3",
                        courseSectionCode: "010100350302",
                        subjectName: "Hệ điều hành",
                        credits: 3,
                        midterm1Score: 8.5,
                        processScore: 8.4,
                        finalExamScore: 8.5,
                        totalScore10: 8.5,
                        score4: 4.0,
                        letterGrade: "A",
                        isPassed: true
                    ),
                    CourseGrade(
                        id: "20252-4",
                        courseSectionCode: "010100350401",
                        subjectName: "Tiếng Anh chuyên ngành Hàng không 2",
                        credits: 3,
                        midterm1Score: 7.5,
                        processScore: 7.8,
                        finalExamScore: 7.9,
                        totalScore10: 7.8,
                        score4: 3.0,
                        letterGrade: "B",
                        isPassed: true
                    ),
                    CourseGrade(
                        id: "20252-5",
                        courseSectionCode: "010100350501",
                        subjectName: "Đồ án chuyên ngành 1",
                        credits: 3,
                        processScore: 8.6,
                        finalExamScore: 8.4,
                        totalScore10: 8.5,
                        score4: 4.0,
                        letterGrade: "A",
                        isPassed: true
                    ),
                ]
            ),
            SemesterTranscript(
                id: "20251",
                semesterName: "Học kỳ 1 (2025 - 2026)",
                academicYear: "2025 - 2026",
                semesterGPA4: 3.35,
                semesterGPA10: 8.15,
                semesterRank: "Giỏi",
                registeredCredits: 15,
                passedCredits: 15,
                conductScore: 86,
                conductRank: "Tốt",
                courses: [
                    CourseGrade(
                        id: "20251-1",
                        courseSectionCode: "010100310101",
                        subjectName: "Cấu trúc dữ liệu và giải thuật",
                        credits: 4,
                        midterm1Score: 8.8,
                        processScore: 8.7,
                        finalExamScore: 8.6,
                        totalScore10: 8.7,
                        score4: 4.0,
                        letterGrade: "A",
                        isPassed: true
                    ),
                    CourseGrade(
                        id: "20251-2",
                        courseSectionCode: "010100310201",
                        subjectName: "Hệ quản trị cơ sở dữ liệu",
                        credits: 3,
                        midterm1Score: 8.1,
                        processScore: 8.2,
                        finalExamScore: 8.0,
                        totalScore10: 8.1,
                        score4: 3.5,
                        letterGrade: "B+",
                        isPassed: true
                    ),
                    CourseGrade(
                        id: "20251-3",
                        courseSectionCode: "010100310301",
                        subjectName: "Xác suất thống kê",
                        credits: 3,
                        midterm1Score: 6.8,
                        processScore: 7.0,
                        finalExamScore: 7.2,
                        totalScore10: 7.1,
                        score4: 3.0,
                        letterGrade: "B",
                        isPassed: true
                    ),
                    CourseGrade(
                        id: "20251-4",
                        courseSectionCode: "010100310401",
                        subjectName: "Kiến trúc máy tính",
                        credits: 3,
                        midterm1Score: 7.8,
                        processScore: 7.9,
                        finalExamScore: 8.2,
                        totalScore10: 8.1,
                        score4: 3.5,
                        letterGrade: "B+",
                        isPassed: true
                    ),
                    CourseGrade(
                        id: "20251-5",
                        courseSectionCode: "010100310501",
                        subjectName: "Kinh tế vận tải hàng không",
                        credits: 2,
                        midterm1Score: 7.2,
                        processScore: 7.5,
                        finalExamScore: 7.3,
                        totalScore10: 7.4,
                        score4: 3.0,
                        letterGrade: "B",
                        isPassed: true
                    ),
                ]
            ),
            SemesterTranscript(
                id: "20242",
                semesterName: "Học kỳ 2 (2024 - 2025)",
                academicYear: "2024 - 2025",
                semesterGPA4: 3.28,
                semesterGPA10: 8.04,
                semesterRank: "Giỏi",
                registeredCredits: 14,
                passedCredits: 14,
                conductScore: 84,
                conductRank: "Tốt",
                courses: [
                    CourseGrade(
                        id: "20242-1",
                        courseSectionCode: "010100220101",
                        subjectName: "Lập trình hướng đối tượng",
                        credits: 4,
                        midterm1Score: 8.5,
                        processScore: 8.6,
                        finalExamScore: 8.8,
                        totalScore10: 8.7,
                        score4: 4.0,
                        letterGrade: "A",
                        isPassed: true
                    ),
                    CourseGrade(
                        id: "20242-2",
                        courseSectionCode: "010100220201",
                        subjectName: "Toán rời rạc",
                        credits: 3,
                        midterm1Score: 7.5,
                        processScore: 7.7,
                        finalExamScore: 7.6,
                        totalScore10: 7.6,
                        score4: 3.0,
                        letterGrade: "B",
                        isPassed: true
                    ),
                    CourseGrade(
                        id: "20242-3",
                        courseSectionCode: "010100220301",
                        subjectName: "Giải tích 2",
                        credits: 4,
                        midterm1Score: 6.5,
                        processScore: 6.8,
                        finalExamScore: 6.7,
                        totalScore10: 6.7,
                        score4: 2.5,
                        letterGrade: "C+",
                        isPassed: true
                    ),
                    CourseGrade(
                        id: "20242-4",
                        courseSectionCode: "010100220401",
                        subjectName: "Nhập môn ngành Hàng không",
                        credits: 3,
                        midterm1Score: 8.2,
                        processScore: 8.4,
                        finalExamScore: 8.5,
                        totalScore10: 8.4,
                        score4: 3.5,
                        letterGrade: "B+",
                        isPassed: true
                    ),
                ]
            ),
        ]
    )

    public static func attendanceHistory(
        around referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> AttendanceHistory {
        let today = calendar.startOfDay(for: referenceDate)
        let day = { (offset: Int) -> Date in
            calendar.date(byAdding: .day, value: offset, to: today) ?? today
        }

        let records: [AttendanceSessionRecord] = [
            AttendanceSessionRecord(
                id: "att-1",
                courseSectionCode: "010100420101",
                subjectName: "Kiến trúc hệ thống hàng không",
                sessionDate: day(0),
                startPeriod: 1,
                endPeriod: 3,
                roomCode: "A303",
                lecturerName: "TS. Lê Hoàng Nam",
                status: .present,
                auditLog: [
                    AttendanceAuditEntry(
                        id: "aud-1",
                        timestamp: day(0).addingTimeInterval(7 * 3600 + 600),
                        actorName: "TS. Lê Hoàng Nam",
                        previousStatus: .unmarked,
                        newStatus: .present,
                        note: "Điểm danh đầu giờ"
                    )
                ]
            ),
            AttendanceSessionRecord(
                id: "att-2",
                courseSectionCode: "010100420502",
                subjectName: "Phát triển ứng dụng iOS nâng cao",
                sessionDate: day(-1),
                startPeriod: 7,
                endPeriod: 9,
                roomCode: "G506",
                lecturerName: "ThS. Trần Quốc Bảo",
                status: .late(seconds: 420),
                note: "Kẹt xe đường Cộng Hòa",
                auditLog: [
                    AttendanceAuditEntry(
                        id: "aud-2",
                        timestamp: day(-1).addingTimeInterval(13 * 3600 + 1620),
                        actorName: "ThS. Trần Quốc Bảo",
                        previousStatus: .absent,
                        newStatus: .late(seconds: 420),
                        note: "Cập nhật sau khi sinh viên vào lớp"
                    )
                ]
            ),
            AttendanceSessionRecord(
                id: "att-3",
                courseSectionCode: "010100420901",
                subjectName: "An toàn thông tin mạng",
                sessionDate: day(-2),
                startPeriod: 2,
                endPeriod: 4,
                roomCode: "E01",
                lecturerName: "ThS. Phạm Minh Tuấn",
                status: .present
            ),
            AttendanceSessionRecord(
                id: "att-4",
                courseSectionCode: "010100421201",
                subjectName: "Học máy ứng dụng trong không lưu",
                sessionDate: day(-7),
                startPeriod: 6,
                endPeriod: 8,
                roomCode: "D13",
                lecturerName: "PGS.TS. Võ Thành Đạt",
                status: .absent,
                note: "Vắng không phép",
                auditLog: [
                    AttendanceAuditEntry(
                        id: "aud-4",
                        timestamp: day(-7).addingTimeInterval(13 * 3600),
                        actorName: "PGS.TS. Võ Thành Đạt",
                        previousStatus: .unmarked,
                        newStatus: .absent
                    )
                ],
                complaint: AttendanceComplaint(
                    id: "cmp-1",
                    recordID: "att-4",
                    content: "Em có mặt tiết 7 sau khi tham gia hỗ trợ sự kiện Khoa CNTT và đã gửi giấy xác nhận.",
                    status: .pending,
                    submittedAt: day(-6)
                )
            ),
            AttendanceSessionRecord(
                id: "att-5",
                courseSectionCode: "010100421402",
                subjectName: "Cơ sở dữ liệu phân tán",
                sessionDate: day(-9),
                startPeriod: 1,
                endPeriod: 3,
                roomCode: "A113",
                lecturerName: "ThS. Nguyễn Thị Thu Hà",
                status: .excused,
                note: "Nghỉ khám sức khỏe có giấy xác nhận"
            ),
            AttendanceSessionRecord(
                id: "att-6",
                courseSectionCode: "010100420101",
                subjectName: "Kiến trúc hệ thống hàng không",
                sessionDate: day(-16),
                startPeriod: 1,
                endPeriod: 3,
                roomCode: "A303",
                lecturerName: "TS. Lê Hoàng Nam",
                status: .present
            ),
            AttendanceSessionRecord(
                id: "att-7",
                courseSectionCode: "010100420502",
                subjectName: "Phát triển ứng dụng iOS nâng cao",
                sessionDate: day(-18),
                startPeriod: 7,
                endPeriod: 9,
                roomCode: "G506",
                lecturerName: "ThS. Trần Quốc Bảo",
                status: .present
            ),
        ]

        let stats = AttendanceStats(
            presentCount: 4,
            lateCount: 1,
            excusedCount: 1,
            absentCount: 1,
            unmarkedCount: 0
        )
        return AttendanceHistory(stats: stats, records: records)
    }

    public static func tuitionOverview(around referenceDate: Date = Date()) -> TuitionOverview {
        let day: TimeInterval = 86_400
        let sections: [TuitionSectionItem] = [
            TuitionSectionItem(
                id: "tui-1",
                courseSectionCode: "010100420101",
                subjectCode: "IT4201",
                subjectName: "Kiến trúc hệ thống hàng không",
                isPaid: true
            ),
            TuitionSectionItem(
                id: "tui-2",
                courseSectionCode: "010100420502",
                subjectCode: "IT4205",
                subjectName: "Phát triển ứng dụng iOS nâng cao",
                isPaid: true
            ),
            TuitionSectionItem(
                id: "tui-3",
                courseSectionCode: "010100420901",
                subjectCode: "IT4209",
                subjectName: "An toàn thông tin mạng",
                isPaid: true
            ),
            TuitionSectionItem(
                id: "tui-4",
                courseSectionCode: "010100421201",
                subjectCode: "IT4212",
                subjectName: "Học máy ứng dụng trong không lưu",
                isPaid: false,
                hasTuitionExtension: true,
                tuitionExtensionDate: referenceDate.addingTimeInterval(day * 18),
                tuitionExtensionDeadline: referenceDate.addingTimeInterval(day * 25),
                tuitionPaymentDeadline: referenceDate.addingTimeInterval(day * 5),
                reasonText: "Đợi giải ngân học bổng khuyến khích học tập"
            ),
            TuitionSectionItem(
                id: "tui-5",
                courseSectionCode: "010100421402",
                subjectCode: "IT4214",
                subjectName: "Cơ sở dữ liệu phân tán",
                isPaid: false,
                hasTuitionExtension: false,
                tuitionExtensionDeadline: referenceDate.addingTimeInterval(day * 20),
                tuitionPaymentDeadline: referenceDate.addingTimeInterval(day * 10)
            ),
            TuitionSectionItem(
                id: "tui-6",
                courseSectionCode: "010100421801",
                subjectCode: "IT4218",
                subjectName: "Đồ án tổng hợp Hàng không",
                isPaid: false,
                hasTuitionExtension: false,
                tuitionExtensionDeadline: referenceDate.addingTimeInterval(day * 14),
                tuitionPaymentDeadline: referenceDate.addingTimeInterval(-day * 3)
            ),
        ]

        return TuitionOverview(
            studentCode: studentCode,
            externalTermID: 20261,
            semesterID: "20261",
            semesterName: "Học kỳ 1 (2026 - 2027)",
            hasTuitionExtension: true,
            totalCourseSections: sections.count,
            extendedCourseSectionCount: 1,
            hasPaidAllTuition: false,
            paidCourseSectionCount: 3,
            courseSections: sections
        )
    }

    public static let newsCategories: [NewsCategory] = NewsCategory.allStandard

    public static func newsArticles(around referenceDate: Date = Date()) -> [NewsArticleDetail] {
        let day: TimeInterval = 86_400
        let summaryPool: [(id: String, title: String, cat: NewsCategory, offsetDays: Double, body: String, attachment: NewsAttachment?)] = [
            (
                "news-1",
                "Thông báo lịch thi kết thúc học phần Học kỳ 1 năm học 2026 - 2027",
                NewsCategory.allStandard[4],
                0.2,
                "Phòng Đào tạo thông báo danh sách phòng thi tập trung tại Cơ sở 1 và Cơ sở 2 (bao gồm Hội trường F100 - Dãy H và tòa G). Sinh viên kiểm tra số báo danh trước 48 giờ và mang theo thẻ sinh viên điện tử hoặc CCCD khi vào phòng thi.",
                NewsAttachment(
                    id: "att-news-1",
                    fileName: "LichThi_HK1_2026_2027.pdf",
                    fileURL: AppEnvironment.production.portalBaseURL.appending(path: "files/LichThi_HK1_2026_2027.pdf"),
                    fileSizeBytes: 428_500,
                    mimeType: "application/pdf"
                )
            ),
            (
                "news-2",
                "Mở cổng đăng ký học bổng Khuyến khích học tập Học kỳ 1",
                NewsCategory.allStandard[3],
                1.0,
                "Sinh viên đạt GPA từ 3.20 trở lên và điểm rèn luyện từ 80 điểm đủ điều kiện xét học bổng Khuyến khích học tập. Hồ sơ nộp trực tuyến qua mục Dịch vụ sinh viên trước ngày 30 tháng này.",
                NewsAttachment(
                    id: "att-news-2",
                    fileName: "HuongDan_HocBong_KKHT_2026.pdf",
                    fileURL: AppEnvironment.production.portalBaseURL.appending(path: "files/HuongDan_HocBong_KKHT_2026.pdf"),
                    fileSizeBytes: 215_000,
                    mimeType: "application/pdf"
                )
            ),
            (
                "news-3",
                "Hướng dẫn sử dụng phòng máy thực hành E01 và A113 học kỳ mới",
                NewsCategory.allStandard[8],
                2.0,
                "Trung tâm Công nghệ thông tin cập nhật nội quy sử dụng phòng máy E01 (Lầu 1 Tòa E) và A113 (Lầu 1 Tòa A). Sinh viên đăng nhập bằng tài khoản VAU ID để đồng bộ bài thực hành.",
                nil
            ),
            (
                "news-4",
                "Thông báo gia hạn học phí đợt 1 và hướng dẫn kê khai trực tuyến",
                NewsCategory.allStandard[0],
                3.0,
                "Phòng Kế hoạch - Tài chính (Phòng A018) tiếp nhận đề nghị gia hạn học phí trực tuyến ngay trên ứng dụng VAU Edu. Sinh viên có thể chọn ngày gia hạn dự kiến và cập nhật lý do trước thời hạn quy định.",
                nil
            ),
            (
                "news-5",
                "Kế hoạch đánh giá Điểm rèn luyện và hoạt động Ngày rèn luyện",
                NewsCategory.allStandard[2],
                4.0,
                "Bộ phận Công tác sinh viên (A014) triển khai đợt cập nhật minh chứng Ngày rèn luyện trên hệ thống nrl.vau.edu.vn. Sinh viên kiểm tra danh sách hoạt động đã tham gia trước khi chốt điểm cuối kỳ.",
                nil
            ),
            (
                "news-6",
                "Đăng ký học phần học kỳ 2 năm học 2026 - 2027",
                NewsCategory.allStandard[1],
                5.0,
                "Phòng Đào tạo (Phòng A303) mở cổng đăng ký học phần theo từng khóa từ 08:00 thứ Hai tuần tới. Sinh viên lưu ý hoàn tất khảo sát môn học trước khi đăng ký.",
                nil
            ),
            (
                "news-7",
                "Ngày hội việc làm Hàng không & Công nghệ VAU Career Day 2026",
                NewsCategory.allStandard[5],
                6.0,
                "Hơn 30 doanh nghiệp hàng không, công nghệ phần mềm và logistics sẽ phỏng vấn trực tiếp tại sảnh Tòa G và Hội trường F100 Cơ sở 2.",
                nil
            ),
            (
                "news-8",
                "Khảo sát chất lượng giảng dạy và cơ sở vật chất Học kỳ 1",
                NewsCategory.allStandard[6],
                7.0,
                "Học viện trân trọng mời toàn thể sinh viên tham gia khảo sát ẩn danh về chất lượng môn học, phòng máy và thư viện nhằm nâng cao trải nghiệm học tập.",
                nil
            ),
            (
                "news-9",
                "Cập nhật bộ biểu mẫu miễn giảm học phần và xét tốt nghiệp",
                NewsCategory.allStandard[7],
                8.0,
                "Phòng Đào tạo ban hành phiên bản biểu mẫu thống nhất năm học 2026 - 2027 cho thủ tục chuyển điểm, đăng ký thực tập tốt nghiệp và nhận chứng chỉ GDQP-AN.",
                nil
            ),
            (
                "news-10",
                "Công bố đề án tuyển sinh Đại học chính quy VAU 2026",
                NewsCategory.allStandard[9],
                9.0,
                "Học viện Hàng không Việt Nam công bố 5 phương thức xét tuyển năm 2026 cùng các chương trình đào tạo mới về Trí tuệ nhân tạo hàng không và Khai thác cảng.",
                nil
            ),
        ]

        let summaries = summaryPool.map { item in
            NewsArticleSummary(
                id: item.id,
                title: item.title,
                excerpt: item.body,
                categoryID: item.cat.id,
                categoryName: item.cat.fallbackTitle,
                publishedAt: referenceDate.addingTimeInterval(-day * item.offsetDays),
                slug: item.id,
                isPinned: item.id == "news-1"
            )
        }

        return summaryPool.enumerated().map { index, item in
            let related = summaries.filter { $0.id != item.id }.prefix(3)
            let html = "<article><h2>\(item.title)</h2><p>\(item.body)</p><p>Mọi thắc mắc xin liên hệ Phòng Đào tạo (A303) hoặc gửi phản ánh qua mục Tiếng nói của bạn.</p></article>"
            return NewsArticleDetail(
                id: item.id,
                title: item.title,
                categoryID: item.cat.id,
                categoryName: item.cat.fallbackTitle,
                publishedAt: summaries[index].publishedAt,
                htmlContent: html,
                plainTextContent: item.body,
                shareURL: AppEnvironment.production.portalBaseURL.appending(path: "news-share/\(item.id)"),
                attachments: item.attachment.map { [$0] } ?? [],
                relatedArticles: Array(related)
            )
        }
    }

    public static func newsSummaries(around referenceDate: Date = Date()) -> [NewsArticleSummary] {
        newsArticles(around: referenceDate).map { detail in
            NewsArticleSummary(
                id: detail.id,
                title: detail.title,
                excerpt: detail.plainTextContent,
                categoryID: detail.categoryID,
                categoryName: detail.categoryName,
                publishedAt: detail.publishedAt,
                slug: detail.id,
                isPinned: detail.id == "news-1"
            )
        }
    }

    public static let libraryBooks: [LibraryBook] = [
        LibraryBook(
            id: "lib-book-1",
            title: "Giáo trình Khí động lực học và Nguyên lý bay",
            author: "PGS.TS. Nguyễn Hữu Hưng",
            publisher: "NXB Giao thông Vận tải",
            publicationYear: 2025,
            isbn: "978-604-76-2841-2",
            location: "Kệ A2 - Tầng 1 Thư viện CS2",
            description: "Tổng hợp nguyên lý khí động học dưới âm, lực nâng, ổn định bay và hiệu năng tàu bay dân dụng.",
            pageCount: 12,
            hasPDF: true
        ),
        LibraryBook(
            id: "lib-book-2",
            title: "Kiến trúc Hệ thống Thông tin Hàng không Hiện đại",
            author: "TS. Lê Hoàng Nam",
            publisher: "NXB Đại học Quốc gia TP.HCM",
            publicationYear: 2026,
            isbn: "978-604-73-9102-8",
            location: "Kệ C1 - Tầng 1 Thư viện CS2",
            description: "Thiết kế hệ thống phân tán độ sẵn sàng cao cho điều hành bay, quản lý cảng và dữ liệu thời gian thực.",
            pageCount: 10,
            hasPDF: true
        ),
        LibraryBook(
            id: "lib-book-3",
            title: "Kiểm soát Không lưu và Dẫn đường Radar",
            author: "TS. Phạm Văn Khánh",
            publisher: "NXB Khoa học và Kỹ thuật",
            publicationYear: 2024,
            isbn: "978-604-67-5120-5",
            location: "Kệ A4 - Tầng 1 Thư viện CS2",
            description: "Quy chuẩn ICAO Doc 4444, phân cách radar sơ cấp và thứ cấp cùng các tình huống xử lý khẩn nguy.",
            pageCount: 14,
            hasPDF: true
        ),
        LibraryBook(
            id: "lib-book-4",
            title: "Cấu trúc Dữ liệu và Giải thuật với Swift",
            author: "ThS. Trần Quốc Bảo",
            publisher: "NXB Thông tin và Truyền thông",
            publicationYear: 2026,
            isbn: "978-604-80-6612-3",
            location: "Kệ C3 - Tầng 1 Thư viện CS2",
            description: "Phân tích độ phức tạp thuật toán, đồ thị Dijkstra, cây cân bằng và tối ưu bộ nhớ trong Swift 6.",
            pageCount: 12,
            hasPDF: true
        ),
        LibraryBook(
            id: "lib-book-5",
            title: "An toàn Hàng không & Quản trị Rủi ro SMS",
            author: "TS. Võ Minh Quân",
            publisher: "NXB Giao thông Vận tải",
            publicationYear: 2025,
            isbn: "978-604-76-3011-8",
            location: "Kệ B1 - Tầng 1 Thư viện CS2",
            description: "Khung hệ thống quản lý an toàn SMS theo Phụ ước 19 ICAO và phân tích nhân tố con người SHELL.",
            pageCount: 10,
            hasPDF: true
        ),
        LibraryBook(
            id: "lib-book-6",
            title: "Kinh tế Vận tải Hàng không và Quản trị Cảng",
            author: "PGS.TS. Đỗ Thị Mai",
            publisher: "NXB Kinh tế TP.HCM",
            publicationYear: 2024,
            isbn: "978-604-92-4401-1",
            location: "Kệ D2 - Tầng 1 Thư viện CS2",
            description: "Cấu trúc chi phí hãng bay, tối ưu doanh thu mạng đường bay và vận hành khai thác nhà ga hành khách.",
            pageCount: 11,
            hasPDF: true
        ),
        LibraryBook(
            id: "lib-book-7",
            title: "An toàn Thông tin & Mật mã Ứng dụng",
            author: "ThS. Phạm Minh Tuấn",
            publisher: "NXB Đại học Quốc gia TP.HCM",
            publicationYear: 2025,
            isbn: "978-604-73-8820-2",
            location: "Kệ C2 - Tầng 1 Thư viện CS2",
            description: "Mật mã đối xứng AES-GCM, chữ ký số, OAuth2/OIDC PKCE và bảo mật ứng dụng di động hiện đại.",
            pageCount: 10,
            hasPDF: true
        ),
        LibraryBook(
            id: "lib-book-8",
            title: "Sổ tay Sinh viên Học viện Hàng không Việt Nam",
            author: "Phòng Công tác Sinh viên VAU",
            publisher: "Học viện Hàng không Việt Nam",
            publicationYear: 2026,
            isbn: "978-604-99-2026-0",
            location: "Tài liệu lưu hành nội bộ VAU",
            description: "Quy chế đào tạo tín chỉ, học bổng, điểm rèn luyện, bản đồ cơ sở và hướng dẫn thủ tục hành chính.",
            pageCount: 8,
            hasPDF: true
        ),
    ]

    public static func libraryTOC(for bookID: String) -> [LibraryTOCItem] {
        let book = libraryBooks.first { $0.id == bookID }
        let total = max(6, book?.pageCount ?? 10)
        return [
            LibraryTOCItem(id: "\(bookID)-ch1", title: "Chương 1: Tổng quan và Khái niệm nền tảng", pageNumber: 1, level: 0),
            LibraryTOCItem(id: "\(bookID)-ch2", title: "Chương 2: Kiến trúc và Quy chuẩn kỹ thuật", pageNumber: min(3, total), level: 0),
            LibraryTOCItem(id: "\(bookID)-ch3", title: "Chương 3: Phân tích tình huống thực tế tại VAU", pageNumber: min(5, total), level: 0),
            LibraryTOCItem(id: "\(bookID)-ch4", title: "Chương 4: Bài tập ôn tập và Tài liệu tham khảo", pageNumber: max(1, total - 1), level: 0),
        ]
    }

    public static func studyReminders(
        around referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> [LocalStudyReminder] {
        let entries = scheduleEntries(around: referenceDate, calendar: calendar)
        let schedule = PeriodClockSchedule.defaultVAU
        let leadMinutes = 30

        return entries.compactMap { entry in
            guard let interval = schedule.resolveTimeInterval(for: entry, calendar: calendar) else {
                return nil
            }
            let trigger = interval.start.addingTimeInterval(TimeInterval(-leadMinutes * 60))
            guard trigger > referenceDate else { return nil }
            return LocalStudyReminder(
                id: "rem-\(entry.id)",
                scheduleEntryID: entry.id,
                subjectName: entry.subjectName,
                roomCode: entry.roomCode,
                classStartDate: interval.start,
                triggerDate: trigger,
                leadMinutes: leadMinutes,
                isExam: entry.kind.isExam
            )
        }
    }
}
