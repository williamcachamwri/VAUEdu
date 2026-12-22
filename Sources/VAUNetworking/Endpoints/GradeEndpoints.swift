import Foundation
import os
import VAUCore

public struct GradeEndpoints: Sendable {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "GradeEndpoints"
    )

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

        var payload: Any
        do {
            (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        } catch BFFDecodeError.missingDataField {
            return emptyTranscript()
        }

        // Unwrap one additional nested envelope layer if the backend returns { data: { data: ... } }.
        if let dict = payload as? [String: Any],
           dict.count <= 3,
           let nested = ciValue(dict, keys: ["data", "result", "payload"]),
           nested is [String: Any] || nested is [[String: Any]]
        {
            payload = nested
        }

        if let rawList = payload as? [[String: Any]] {
            let parsed = parseFromBareArray(rawList)
            Self.logger.notice("Decoded bare academic results array into \(parsed.semesters.count, privacy: .public) semesters (\(parsed.totalCourseCount, privacy: .public) courses)")
            return parsed
        }

        guard let root = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for academic transcript")
        }

        let topKeys = root.keys.sorted().joined(separator: ",")
        let parsed = parseFromRootObject(root)
        Self.logger.notice("Decoded /api/academic/results keys=[\(topKeys, privacy: .public)] -> \(parsed.semesters.count, privacy: .public) semesters, \(parsed.totalCourseCount, privacy: .public) courses, GPA4=\(parsed.overview.cumulativeGPA4, privacy: .public)")
        return parsed
    }

    // MARK: - Top-Level Shape Normalization

    private struct CumulativeMetrics {
        let gpa4: Double?
        let gpa10: Double?
        let cumulativeCredits: Int?
        let debtCredits: Int?
        let academicRank: String?
    }

    private struct ParsedSemesterEntry {
        let transcript: SemesterTranscript
        let cumulative: CumulativeMetrics
    }

    private func parseFromBareArray(_ list: [[String: Any]]) -> AcademicTranscript {
        guard !list.isEmpty else { return emptyTranscript() }

        // Detect whether array elements are grouped semester containers or flat course/summary rows.
        let looksLikeFlatCourses = list.contains { item in
            ciObjectArray(item, keys: ["diems", "courses", "items", "results", "chiTiet", "monHocs"]) == nil
                && (ciString(item, keys: ["maLopHocPhan", "tenMonHoc", "courseSectionCode", "subjectName"]) != nil)
        }

        let entries: [ParsedSemesterEntry] = if looksLikeFlatCourses {
            groupFlatCoursesAndSummaries(courses: list, summaries: [])
        } else {
            list.enumerated().map { index, semDict in
                parseSemesterEntry(from: semDict, fallbackIndex: index)
            }
        }

        let overview = synthesizeOverview(root: [:], overviewDict: [:], semesterEntries: entries)
        return AcademicTranscript(overview: overview, semesters: entries.map(\.transcript))
    }

    private func parseFromRootObject(_ root: [String: Any]) -> AcademicTranscript {
        let overviewDict = ciObject(root, keys: ["overview", "summary", "tongKet"]) ?? root

        // Extract top-level summary list if the API returns per-semester summaries in tongKetDot / summaries.
        let rootSummaryArray = ciObjectArray(
            root,
            keys: ["tongKetDot", "tongKetDots", "summaries", "summaryList", "ketQuaTongKet"]
        ) ?? []

        // Check for explicit grouped semester containers first.
        let candidateGrouped = ciObjectArray(
            root,
            keys: ["semesters", "hocKys", "hocKy", "ketQuaTheoHocKy", "ketQuaHocTap", "items", "list", "results"]
        )

        // Check `diems` (used by VAU Kestrel StudyResultOverviewModel — can be either grouped semesters or flat courses).
        let diemsArray = ciObjectArray(root, keys: ["diems", "diemList", "bangDiem", "courses"])

        let entries: [ParsedSemesterEntry]
        if let grouped = candidateGrouped, !grouped.isEmpty {
            let groupedAreFlatCourses = grouped.allSatisfy { item in
                ciObjectArray(item, keys: ["diems", "courses", "items", "results", "chiTiet", "monHocs"]) == nil
                    && ciString(item, keys: ["maLopHocPhan", "tenMonHoc", "courseSectionCode", "subjectName"]) != nil
            }
            if groupedAreFlatCourses {
                entries = groupFlatCoursesAndSummaries(courses: grouped, summaries: rootSummaryArray)
            } else {
                entries = mergeGroupedSemesters(grouped, extraSummaries: rootSummaryArray)
            }
        } else if let diems = diemsArray, !diems.isEmpty {
            let diemsAreSemesterContainers = diems.contains { item in
                ciObjectArray(item, keys: ["diems", "courses", "items", "results", "chiTiet", "monHocs"]) != nil
                    || ciObject(item, keys: ["tongKetDot", "summary", "tongKet"]) != nil
            }
            if diemsAreSemesterContainers {
                entries = mergeGroupedSemesters(diems, extraSummaries: rootSummaryArray)
            } else {
                entries = groupFlatCoursesAndSummaries(courses: diems, summaries: rootSummaryArray)
            }
        } else if !rootSummaryArray.isEmpty {
            entries = groupFlatCoursesAndSummaries(courses: [], summaries: rootSummaryArray)
        } else if let nestedObject = ciObject(root, keys: ["studyResult", "transcript", "academicResult", "ketQua"]) {
            return parseFromRootObject(nestedObject)
        } else {
            entries = []
        }

        let overview = synthesizeOverview(root: root, overviewDict: overviewDict, semesterEntries: entries)
        return AcademicTranscript(overview: overview, semesters: entries.map(\.transcript))
    }

    private func mergeGroupedSemesters(
        _ grouped: [[String: Any]],
        extraSummaries: [[String: Any]]
    ) -> [ParsedSemesterEntry] {
        var summaryByKey: [String: [String: Any]] = [:]
        for summary in extraSummaries {
            if let key = semesterMatchKey(from: summary) {
                summaryByKey[key] = summary
            }
        }

        return grouped.enumerated().map { index, semDict in
            let matchKey = semesterMatchKey(from: semDict)
            let extraSummary = matchKey.flatMap { summaryByKey[$0] }
            return parseSemesterEntry(from: semDict, extraSummary: extraSummary, fallbackIndex: index)
        }
    }

    private func groupFlatCoursesAndSummaries(
        courses: [[String: Any]],
        summaries: [[String: Any]]
    ) -> [ParsedSemesterEntry] {
        var orderedKeys: [String] = []
        var displayNameByKey: [String: String] = [:]
        var academicYearByKey: [String: String] = [:]
        var coursesByKey: [String: [[String: Any]]] = [:]
        var summaryByKey: [String: [String: Any]] = [:]

        func registerKey(from dict: [String: Any], fallbackName: String) -> String {
            let displayName = extractSemesterDisplayName(from: dict) ?? fallbackName
            let normalized = normalizeSemesterKey(displayName)
            if displayNameByKey[normalized] == nil {
                orderedKeys.append(normalized)
                displayNameByKey[normalized] = displayName
            }
            if academicYearByKey[normalized]?.isEmpty != false,
               let year = extractAcademicYear(from: dict, displayName: displayName)
            {
                academicYearByKey[normalized] = year
            }
            return normalized
        }

        for (index, summary) in summaries.enumerated() {
            let key = registerKey(from: summary, fallbackName: "Học kỳ \(index + 1)")
            summaryByKey[key] = summary
        }

        for course in courses {
            let key = registerKey(from: course, fallbackName: "Học kỳ")
            coursesByKey[key, default: []].append(course)
        }

        return orderedKeys.enumerated().map { semIndex, key in
            let name = displayNameByKey[key] ?? "Học kỳ \(semIndex + 1)"
            let year = academicYearByKey[key] ?? ""
            let rawCourses = coursesByKey[key] ?? []
            let summaryDict = summaryByKey[key] ?? [:]

            let parsedCourses = rawCourses.enumerated().map { courseIndex, courseDict in
                parseCourse(from: courseDict, semesterIndex: semIndex, courseIndex: courseIndex)
            }
            return buildSemesterEntry(
                id: ciString(summaryDict, keys: ["id", "semesterId", "dotId"]) ?? key,
                semesterName: name,
                academicYear: year,
                summaryDict: summaryDict,
                courses: parsedCourses
            )
        }
    }

    // MARK: - Semester & Course Decoding

    private func parseSemesterEntry(
        from dict: [String: Any],
        extraSummary: [String: Any]? = nil,
        fallbackIndex: Int
    ) -> ParsedSemesterEntry {
        let nestedSummary = ciObject(dict, keys: ["tongKetDot", "summary", "tongKet"])
        let summaryDict = mergedDictionary(primary: nestedSummary ?? extraSummary ?? [:], fallback: dict)

        let courseObjects = ciObjectArray(
            dict,
            keys: ["diems", "courses", "items", "results", "chiTiet", "monHocs", "ketQua", "diemList"]
        ) ?? []

        let courses = courseObjects.enumerated().map { idx, courseDict in
            parseCourse(from: courseDict, semesterIndex: fallbackIndex, courseIndex: idx)
        }

        let id = ciString(dict, keys: ["id", "semesterId", "dotId"])
            ?? extractSemesterDisplayName(from: dict).map(normalizeSemesterKey)
            ?? "sem-\(fallbackIndex + 1)"
        let semesterName = extractSemesterDisplayName(from: dict) ?? id
        let academicYear = extractAcademicYear(from: dict, displayName: semesterName) ?? ""

        return buildSemesterEntry(
            id: id,
            semesterName: semesterName,
            academicYear: academicYear,
            summaryDict: summaryDict,
            courses: courses
        )
    }

    private func buildSemesterEntry(
        id: String,
        semesterName: String,
        academicYear: String,
        summaryDict: [String: Any],
        courses: [CourseGrade]
    ) -> ParsedSemesterEntry {
        let registered = ciInt(summaryDict, keys: ["stcDangKyHocKy", "soTCDangKy", "registeredCredits"])
            ?? courses.reduce(0) { $0 + $1.credits }

        let computedPassed = courses.reduce(0) { total, course in
            let passed = course.isPassed
                ?? course.parsedLetterGrade?.isPassing
                ?? (course.totalScore10.map { $0 >= 4.0 } ?? false)
            return total + (passed ? course.credits : 0)
        }
        let passed = ciInt(summaryDict, keys: ["stcDatHocKy", "soTCDat", "passedCredits"]) ?? computedPassed

        let semesterRank = ciString(summaryDict, keys: ["xepLoaiHocLuc", "semesterRank", "xepLoai"])
            ?? ciString(summaryDict, keys: ["tongKetDot"])

        let transcript = SemesterTranscript(
            id: id,
            semesterName: semesterName,
            academicYear: academicYear,
            semesterGPA4: ciDouble(summaryDict, keys: ["diemTBTinChi", "semesterGPA4", "gpa4"]),
            semesterGPA10: ciDouble(summaryDict, keys: ["diemTBHocLuc", "semesterGPA10", "gpa10"]),
            semesterRank: semesterRank,
            registeredCredits: registered,
            passedCredits: passed,
            conductScore: ciInt(summaryDict, keys: ["soDiemRenLuyen", "conductScore"]),
            conductRank: ciString(summaryDict, keys: ["xepLoaiDiemRenLuyen", "conductRank"]),
            courses: courses
        )

        let cumulative = CumulativeMetrics(
            gpa4: ciDouble(summaryDict, keys: ["diemTBTinChiTichLuy", "cumulativeGPA4"]),
            gpa10: ciDouble(summaryDict, keys: ["diemTBHocLucTichLuy", "cumulativeGPA10"]),
            cumulativeCredits: ciInt(summaryDict, keys: ["soTCTichLuy", "cumulativeCredits", "dat"]),
            debtCredits: ciInt(summaryDict, keys: ["soTCKhongDat", "debtCredits"]),
            academicRank: ciString(summaryDict, keys: ["xepLoaiHocLucTichLuy", "xepLoaiTichLuy", "academicRank"])
        )

        return ParsedSemesterEntry(transcript: transcript, cumulative: cumulative)
    }

    private func parseCourse(
        from dict: [String: Any],
        semesterIndex: Int,
        courseIndex: Int
    ) -> CourseGrade {
        let sectionCode = ciString(dict, keys: ["maLopHocPhan", "courseSectionCode", "courseCode", "maMonHoc"]) ?? ""
        let id = ciString(dict, keys: ["id"]) ?? "course-\(semesterIndex)-\(courseIndex)-\(sectionCode)"

        return CourseGrade(
            id: id,
            courseSectionCode: sectionCode,
            subjectName: ciString(dict, keys: ["tenMonHoc", "subjectName", "tenHocPhan", "name"]) ?? sectionCode,
            credits: ciInt(dict, keys: ["stc", "soTinChi", "credits", "tc"]) ?? 0,
            selfStudyScore: ciDouble(dict, keys: ["diemTuHoc", "selfStudyScore"]),
            midterm1Score: ciDouble(dict, keys: ["diemGiuaKy1", "midterm1Score"]),
            midterm2Score: ciDouble(dict, keys: ["diemGiuaKy2", "midterm2Score"]),
            processScore: ciDouble(dict, keys: ["diemTBThuongKy", "processScore"]),
            finalExamScore: ciDouble(dict, keys: ["diemThi", "finalExamScore"]),
            totalScore10: ciDouble(dict, keys: ["diemTongKet", "totalScore10"]),
            score4: ciDouble(dict, keys: ["diemTinChi", "score4"]),
            letterGrade: ciString(dict, keys: ["diemChu", "letterGrade"]),
            rank: ciString(dict, keys: ["xepLoai", "rank"]),
            isPassed: ciBool(dict, keys: ["isDat", "isPassed"]),
            isSecondMajor: ciBool(dict, keys: ["isNganh2", "isSecondMajor"]) ?? false,
            facultyName: ciString(dict, keys: ["tenKhoa", "facultyName"]),
            note: ciString(dict, keys: ["ghiChu", "note"])
        )
    }

    // MARK: - Overview Synthesis

    private func synthesizeOverview(
        root: [String: Any],
        overviewDict: [String: Any],
        semesterEntries: [ParsedSemesterEntry]
    ) -> AcademicOverview {
        // Pick the most informative cumulative snapshot across semesters (highest cumulative credits,
        // falling back to the last/first non-zero cumulative GPA entry).
        let bestSemesterCumulative: CumulativeMetrics? = semesterEntries
            .map(\.cumulative)
            .filter { ($0.gpa4 ?? 0) > 0 || ($0.gpa10 ?? 0) > 0 || ($0.cumulativeCredits ?? 0) > 0 }
            .max { lhs, rhs in
                let leftCredits = lhs.cumulativeCredits ?? -1
                let rightCredits = rhs.cumulativeCredits ?? -1
                if leftCredits != rightCredits {
                    return leftCredits < rightCredits
                }
                return (lhs.gpa4 ?? 0) < (rhs.gpa4 ?? 0)
            }

        let allCourses = semesterEntries.flatMap { $0.transcript.courses }
        let computedFromCourses = GPACalculator.semesterSummary(for: allCourses)

        let rawGPA4 = ciDouble(overviewDict, keys: ["diemTBTinChiTichLuy", "cumulativeGPA4", "gpa4"])
            ?? ciDouble(root, keys: ["diemTBTinChiTichLuy", "cumulativeGPA4", "gpa4"])
            ?? bestSemesterCumulative?.gpa4
            ?? computedFromCourses.gpa4

        let rawGPA10 = ciDouble(overviewDict, keys: ["diemTBHocLucTichLuy", "cumulativeGPA10", "gpa10"])
            ?? ciDouble(root, keys: ["diemTBHocLucTichLuy", "cumulativeGPA10", "gpa10"])
            ?? bestSemesterCumulative?.gpa10
            ?? computedFromCourses.gpa10

        let sumRegistered = semesterEntries.reduce(0) { $0 + $1.transcript.registeredCredits }
        let sumPassed = semesterEntries.reduce(0) { $0 + $1.transcript.passedCredits }
        let sumFailedCredits = allCourses.reduce(0) { total, course in
            if course.isPassed == false || course.parsedLetterGrade == .f {
                return total + course.credits
            }
            return total
        }

        let datCredits = ciInt(overviewDict, keys: ["soTCTichLuy", "dat", "cumulativeCredits"])
            ?? ciInt(root, keys: ["soTCTichLuy", "dat", "cumulativeCredits"])
            ?? bestSemesterCumulative?.cumulativeCredits
            ?? sumPassed

        let thieuCredits = ciInt(overviewDict, keys: ["thieu", "remainingCredits"])
            ?? ciInt(root, keys: ["thieu", "remainingCredits"])

        let requiredCredits = ciInt(overviewDict, keys: ["canDat", "soTCYeuCau", "requiredCredits", "tongTinChiYeuCau"])
            ?? ciInt(root, keys: ["canDat", "soTCYeuCau", "requiredCredits", "tongTinChiYeuCau"])
            ?? thieuCredits.map { max(1, datCredits + $0) }
            ?? 132

        let registeredCredits = ciInt(overviewDict, keys: ["soTCDangKy", "registeredCredits"])
            ?? ciInt(root, keys: ["soTCDangKy", "registeredCredits"])
            ?? max(sumRegistered, datCredits)

        let debtCredits = ciInt(overviewDict, keys: ["soTCKhongDat", "debtCredits"])
            ?? ciInt(root, keys: ["soTCKhongDat", "debtCredits"])
            ?? bestSemesterCumulative?.debtCredits
            ?? sumFailedCredits

        let academicRank = ciString(overviewDict, keys: ["xepLoaiHocLucTichLuy", "xepLoaiTichLuy", "academicRank", "xepLoaiHocLuc", "xepLoai"])
            ?? ciString(root, keys: ["xepLoaiHocLucTichLuy", "xepLoaiTichLuy", "academicRank", "xepLoaiHocLuc", "xepLoai"])
            ?? bestSemesterCumulative?.academicRank
            ?? (rawGPA4 > 0 ? GPACalculator.academicRank(forGPA4: rawGPA4) : "")

        return AcademicOverview(
            cumulativeGPA4: rawGPA4,
            cumulativeGPA10: rawGPA10,
            cumulativeCredits: datCredits,
            registeredCredits: registeredCredits,
            debtCredits: debtCredits,
            requiredCredits: requiredCredits,
            academicRank: academicRank
        )
    }

    private func emptyTranscript() -> AcademicTranscript {
        AcademicTranscript(
            overview: AcademicOverview(
                cumulativeGPA4: 0,
                cumulativeGPA10: 0,
                cumulativeCredits: 0,
                registeredCredits: 0,
                debtCredits: 0,
                requiredCredits: 132,
                academicRank: ""
            ),
            semesters: []
        )
    }

    // MARK: - Helpers (Case-Insensitive Extraction & Grouping)

    private func extractSemesterDisplayName(from dict: [String: Any]) -> String? {
        if let name = ciString(dict, keys: ["tenDot", "semesterName", "hocKy", "semester", "name"]) {
            if let year = ciString(dict, keys: ["namHoc", "academicYear"]),
               !name.contains(year)
            {
                return "\(name) (\(year))"
            }
            return name
        }
        return nil
    }

    private func extractAcademicYear(from dict: [String: Any], displayName: String) -> String? {
        if let direct = ciString(dict, keys: ["namHoc", "academicYear"]) {
            return direct
        }
        let yearRangePattern = #/\b(20\d{2}\s*[-–]\s*20\d{2})\b/#
        if let match = displayName.firstMatch(of: yearRangePattern) {
            return String(match.output.1)
        }
        return nil
    }

    private func semesterMatchKey(from dict: [String: Any]) -> String? {
        guard let raw = ciString(dict, keys: ["tenDot", "semesterName", "hocKy", "semester", "semesterId", "dotId", "name"]) else {
            return nil
        }
        return normalizeSemesterKey(raw)
    }

    private func normalizeSemesterKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    private func mergedDictionary(primary: [String: Any], fallback: [String: Any]) -> [String: Any] {
        var result = fallback
        for (key, value) in primary where !(value is NSNull) {
            result[key] = value
        }
        return result
    }

    private func ciValue(_ dict: [String: Any], keys: [String]) -> Any? {
        for key in keys {
            if let direct = dict[key], !(direct is NSNull) {
                return direct
            }
        }
        var lowerMap: [String: Any]?
        for key in keys {
            let map: [String: Any]
            if let existing = lowerMap {
                map = existing
            } else {
                var built: [String: Any] = [:]
                built.reserveCapacity(dict.count)
                for (k, v) in dict {
                    built[k.lowercased()] = v
                }
                lowerMap = built
                map = built
            }
            if let hit = map[key.lowercased()], !(hit is NSNull) {
                return hit
            }
        }
        return nil
    }

    private func ciString(_ dict: [String: Any], keys: [String]) -> String? {
        if let direct = JSONExtract.string(dict, keys: keys) {
            return direct
        }
        guard let raw = ciValue(dict, keys: keys) else { return nil }
        return JSONExtract.string(["_": raw], keys: ["_"])
    }

    private func ciDouble(_ dict: [String: Any], keys: [String]) -> Double? {
        if let direct = JSONExtract.double(dict, keys: keys) {
            return direct
        }
        guard let raw = ciValue(dict, keys: keys) else { return nil }
        return JSONExtract.double(["_": raw], keys: ["_"])
    }

    private func ciInt(_ dict: [String: Any], keys: [String]) -> Int? {
        if let direct = JSONExtract.int(dict, keys: keys) {
            return direct
        }
        guard let raw = ciValue(dict, keys: keys) else { return nil }
        return JSONExtract.int(["_": raw], keys: ["_"])
    }

    private func ciBool(_ dict: [String: Any], keys: [String]) -> Bool? {
        if let direct = JSONExtract.bool(dict, keys: keys) {
            return direct
        }
        guard let raw = ciValue(dict, keys: keys) else { return nil }
        return JSONExtract.bool(["_": raw], keys: ["_"])
    }

    private func ciObject(_ dict: [String: Any], keys: [String]) -> [String: Any]? {
        if let direct = JSONExtract.object(dict, keys: keys) {
            return direct
        }
        return ciValue(dict, keys: keys) as? [String: Any]
    }

    private func ciObjectArray(_ dict: [String: Any], keys: [String]) -> [[String: Any]]? {
        if let direct = JSONExtract.objectArray(dict, keys: keys) {
            return direct
        }
        if let raw = ciValue(dict, keys: keys) as? [[String: Any]] {
            return raw
        }
        if let anyArray = ciValue(dict, keys: keys) as? [Any] {
            let dicts = anyArray.compactMap { $0 as? [String: Any] }
            return dicts.isEmpty ? nil : dicts
        }
        return nil
    }
}
