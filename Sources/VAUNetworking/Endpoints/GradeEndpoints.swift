import Foundation
import VAUCore

public struct GradeEndpoints: Sendable {
    public let environment: AppEnvironment
    public let client: AuthenticatedHTTPClient

    public init(
        environment: AppEnvironment = .production,
        client: AuthenticatedHTTPClient
    ) {
        self.environment = environment
        self.client = client
    }

    public func fetchAcademicTranscript() async throws -> AcademicTranscript {
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/academic/results",
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)

        let payload: Any
        do {
            (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        } catch BFFDecodeError.missingDataField {
            let emptyOverview = AcademicOverview(
                cumulativeGPA4: 0,
                cumulativeGPA10: 0,
                cumulativeCredits: 0,
                registeredCredits: 0,
                debtCredits: 0,
                requiredCredits: 132,
                academicRank: ""
            )
            return AcademicTranscript(overview: emptyOverview, semesters: [])
        }

        if let semesterList = payload as? [[String: Any]] {
            let semesters = semesterList.enumerated().map { index, semDict in
                parseSemester(from: semDict, fallbackIndex: index)
            }
            let registered = semesters.reduce(0) { $0 + $1.registeredCredits }
            let passed = semesters.reduce(0) { $0 + $1.passedCredits }
            let overview = AcademicOverview(
                cumulativeGPA4: 0,
                cumulativeGPA10: 0,
                cumulativeCredits: passed,
                registeredCredits: registered,
                debtCredits: max(0, registered - passed),
                requiredCredits: 132,
                academicRank: ""
            )
            return AcademicTranscript(overview: overview, semesters: semesters)
        }

        guard let root = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for academic transcript")
        }

        let overviewDict = JSONExtract.object(root, keys: ["overview", "summary", "tongKet"]) ?? root
        let overview = AcademicOverview(
            cumulativeGPA4: JSONExtract.double(overviewDict, keys: ["diemTBTinChiTichLuy", "cumulativeGPA4", "gpa4"]) ?? 0,
            cumulativeGPA10: JSONExtract.double(overviewDict, keys: ["diemTBHocLucTichLuy", "cumulativeGPA10", "gpa10"]) ?? 0,
            cumulativeCredits: JSONExtract.int(overviewDict, keys: ["soTCTichLuy", "cumulativeCredits"]) ?? 0,
            registeredCredits: JSONExtract.int(overviewDict, keys: ["soTCDangKy", "registeredCredits"]) ?? 0,
            debtCredits: JSONExtract.int(overviewDict, keys: ["soTCKhongDat", "debtCredits"]) ?? 0,
            requiredCredits: JSONExtract.int(overviewDict, keys: ["soTCYeuCau", "requiredCredits"]) ?? 132,
            academicRank: JSONExtract.string(overviewDict, keys: ["xepLoaiTichLuy", "academicRank", "xepLoai"]) ?? ""
        )

        let semesterObjects = JSONExtract.objectArray(
            root,
            keys: ["semesters", "items", "hocKys", "ketQuaTheoHocKy", "ketQuaHocTap", "list"]
        ) ?? []

        let semesters = semesterObjects.enumerated().map { index, semDict in
            parseSemester(from: semDict, fallbackIndex: index)
        }

        return AcademicTranscript(overview: overview, semesters: semesters)
    }

    private func parseSemester(from dict: [String: Any], fallbackIndex: Int) -> SemesterTranscript {
        let summaryDict = JSONExtract.object(dict, keys: ["summary", "tongKet"]) ?? dict
        let courseObjects = JSONExtract.objectArray(
            dict,
            keys: ["courses", "items", "results", "chiTiet", "monHocs"]
        ) ?? []

        let courses = courseObjects.enumerated().map { idx, courseDict in
            parseCourse(from: courseDict, semesterIndex: fallbackIndex, courseIndex: idx)
        }

        let id = JSONExtract.string(dict, keys: ["id", "semesterId", "dotId"]) ?? "sem-\(fallbackIndex + 1)"
        let semesterName = JSONExtract.string(dict, keys: ["semesterName", "tenDot", "hocKy", "name"]) ?? id
        let academicYear = JSONExtract.string(dict, keys: ["academicYear", "namHoc"]) ?? ""

        return SemesterTranscript(
            id: id,
            semesterName: semesterName,
            academicYear: academicYear,
            semesterGPA4: JSONExtract.double(summaryDict, keys: ["diemTBTinChi", "semesterGPA4", "gpa4"]),
            semesterGPA10: JSONExtract.double(summaryDict, keys: ["diemTBHocLuc", "semesterGPA10", "gpa10"]),
            semesterRank: JSONExtract.string(summaryDict, keys: ["tongKetDot", "semesterRank", "xepLoaiHocLuc"]),
            registeredCredits: JSONExtract.int(summaryDict, keys: ["stcDangKyHocKy", "registeredCredits"]) ?? courses.reduce(0) { $0 + $1.credits },
            passedCredits: JSONExtract.int(summaryDict, keys: ["stcDatHocKy", "passedCredits"]) ?? 0,
            conductScore: JSONExtract.int(summaryDict, keys: ["soDiemRenLuyen", "conductScore"]),
            conductRank: JSONExtract.string(summaryDict, keys: ["xepLoaiDiemRenLuyen", "conductRank"]),
            courses: courses
        )
    }

    private func parseCourse(
        from dict: [String: Any],
        semesterIndex: Int,
        courseIndex: Int
    ) -> CourseGrade {
        let sectionCode = JSONExtract.string(dict, keys: ["maLopHocPhan", "courseSectionCode", "courseCode"]) ?? ""
        let id = JSONExtract.string(dict, keys: ["id"]) ?? "course-\(semesterIndex)-\(courseIndex)-\(sectionCode)"

        return CourseGrade(
            id: id,
            courseSectionCode: sectionCode,
            subjectName: JSONExtract.string(dict, keys: ["tenMonHoc", "subjectName", "name"]) ?? sectionCode,
            credits: JSONExtract.int(dict, keys: ["soTinChi", "credits"]) ?? 0,
            selfStudyScore: JSONExtract.double(dict, keys: ["diemTuHoc", "selfStudyScore"]),
            midterm1Score: JSONExtract.double(dict, keys: ["diemGiuaKy1", "midterm1Score"]),
            midterm2Score: JSONExtract.double(dict, keys: ["diemGiuaKy2", "midterm2Score"]),
            processScore: JSONExtract.double(dict, keys: ["diemTBThuongKy", "processScore"]),
            finalExamScore: JSONExtract.double(dict, keys: ["diemThi", "finalExamScore"]),
            totalScore10: JSONExtract.double(dict, keys: ["diemTongKet", "totalScore10"]),
            score4: JSONExtract.double(dict, keys: ["diemTinChi", "score4"]),
            letterGrade: JSONExtract.string(dict, keys: ["diemChu", "letterGrade"]),
            rank: JSONExtract.string(dict, keys: ["xepLoai", "rank"]),
            isPassed: JSONExtract.bool(dict, keys: ["isDat", "isPassed"]),
            isSecondMajor: JSONExtract.bool(dict, keys: ["isNganh2", "isSecondMajor"]) ?? false,
            facultyName: JSONExtract.string(dict, keys: ["tenKhoa", "facultyName"]),
            note: JSONExtract.string(dict, keys: ["ghiChu", "note"])
        )
    }
}
