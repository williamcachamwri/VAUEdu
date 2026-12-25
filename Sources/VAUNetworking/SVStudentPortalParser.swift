import Foundation
import VAUCore

/// Targeted HTML parsers for `sv.vau.edu.vn` AJAX responses.
public enum SVStudentPortalParser: Sendable {

    // MARK: - General helpers

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    }

    private static func captures(in text: String, pattern: String) -> [[String]] {
        guard let regex = regex(pattern) else { return [] }
        let full = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: full).map { match in
            (0..<match.numberOfRanges).compactMap { idx in
                guard let range = Range(match.range(at: idx), in: text) else { return nil }
                return String(text[range])
            }
        }
    }

    private static func firstMatch(in text: String, pattern: String, group: Int = 1) -> String? {
        guard let regex = regex(pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > group,
              let range = Range(match.range(at: group), in: text)
        else { return nil }
        return String(text[range])
    }

    private static func clean(_ raw: String?) -> String {
        guard let raw else { return "" }
        let stripped = raw.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
        return HTMLEntityDecoder.decode(stripped)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanCell(_ cell: String) -> String {
        clean(cell)
    }

    private static func tableCells(_ row: String) -> [String] {
        captures(in: row, pattern: #"<t[dh][^>]*>(.*?)</t[dh]>"#).compactMap { $0.dropFirst().first }
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        firstMatch(in: tag, pattern: #"\b\#(name)="([^"]*)""#)
    }

    private static func intValue(_ text: String?) -> Int? {
        guard let text else { return nil }
        let digits = text.replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression)
        return Int(digits)
    }

    private static func doubleValue(_ text: String?) -> Double? {
        guard let text else { return nil }
        let normalized = text.replacingOccurrences(of: "[^0-9.,]", with: "", options: .regularExpression)
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: ".")
        return Double(normalized)
    }

    // MARK: - Semesters & window

    public static func parseSemesterOptions(_ html: String) -> [SVSemesterOption] {
        guard let select = firstMatch(in: html, pattern: #"<select[^>]*id="cboIDDotDangKy"[^>]*>(.*?)</select>"#) else {
            return []
        }
        return captures(in: select, pattern: #"<option[^>]*value="([^"]+)"[^>]*>(.*?)</option>"#)
            .compactMap { groups in
                guard groups.count >= 3 else { return nil }
                let id = groups[1].trimmingCharacters(in: .whitespacesAndNewlines)
                let name = clean(groups[2])
                guard !id.isEmpty, !name.isEmpty else { return nil }
                return SVSemesterOption(id: id, name: name)
            }
    }

    public static func parseWindowCheck(_ data: Data) -> SVWindowCheck? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let code = (object["Code"] as? String) ?? ""
        let message = object["Message"] as? String
        return SVWindowCheck(code: code, message: message?.isEmpty == true ? nil : message)
    }

    // MARK: - Registrable courses

    public static func parseCourseOptions(_ html: String) -> [SVCourseOption] {
        captures(in: html, pattern: #"<tr[^>]*onclick="SelectMonHocChoDangKy\(this\);"([^>]*)>(.*?)</tr>"#)
            .compactMap { groups in
                guard groups.count >= 3 else { return nil }
                let attrs = groups[1]
                let cells = tableCells(groups[2])
                guard cells.count >= 6 else { return nil }
                let id = attribute("data-id", in: attrs) ?? ""
                let subjectCode = attribute("data-mamh", in: attrs) ?? ""
                let courseCodes = (attribute("data-mahpduochoc", in: attrs) ?? "")
                    .split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                let master = attribute("data-mhmaster", in: attrs)
                let code = cleanCell(cells[2])
                let name = cleanCell(cells[3])
                let credits = intValue(cleanCell(cells[4])) ?? 0
                let isRequired = cells[5].contains("class=\"check\"")
                let prereqCell = cells.count > 6 ? cells[6] : ""
                let (prereqText, prereqs) = parsePrerequisites(prereqCell)
                guard !code.isEmpty || !name.isEmpty else { return nil }
                return SVCourseOption(
                    id: id,
                    subjectCode: subjectCode,
                    courseCodes: courseCodes.isEmpty ? [code] : courseCodes,
                    masterCourseCode: master?.isEmpty == true ? nil : master,
                    code: code,
                    name: name,
                    credits: credits,
                    isRequired: isRequired,
                    prerequisiteText: prereqText,
                    prerequisites: prereqs
                )
            }
    }

    private static func parsePrerequisites(_ cell: String) -> (String?, [SVPrerequisite]) {
        let tooltips = captures(in: cell, pattern: #"<div class="tooltip"[^>]*title="([^"]*)"[^>]*>(.*?)</div>"#)
        guard !tooltips.isEmpty else {
            let plain = cleanCell(cell)
            return (plain.isEmpty ? nil : plain, [])
        }
        var items: [SVPrerequisite] = []
        for groups in tooltips where groups.count >= 3 {
            let title = clean(groups[1])
            let inner = groups[2]
            let kind = firstMatch(in: inner, pattern: #"\(([abc])\)"#)
            let codes = captures(in: title, pattern: #"\b(\d{6,})\b"#).compactMap { $0.dropFirst().first }
            for code in codes {
                if !items.contains(where: { $0.code == code && $0.kind == kind }) {
                    items.append(SVPrerequisite(code: code, name: nil, kind: kind))
                }
            }
        }
        let text = cleanCell(cell)
        return (text.isEmpty ? nil : text, items)
    }

    // MARK: - Class sections

    public static func parseClassSections(_ html: String) -> [SVClassSection] {
        captures(in: html, pattern: #"<tr[^>]*onclick="SelectLopHocPhanChoDangKy\(this\);?"([^>]*)>(.*?)</tr>"#)
            .compactMap { groups in
                guard groups.count >= 3 else { return nil }
                let attrs = groups[1]
                let cells = tableCells(groups[2])
                guard cells.count >= 3 else { return nil }
                let guid = attribute("data-guidlhp", in: attrs) ?? ""
                let master = attribute("data-mhmaster", in: attrs)
                let info = cells[1]
                let courseName = clean(firstMatch(in: info, pattern: #"<div class="name"[^>]*>(.*?)</div>"#))
                let statusRaw = clean(firstMatch(
                    in: info,
                    pattern: #"lang="dkhp-trangthai"[^>]*>[^<]*</span>\s*:\s*(.*?)(?:<br|</)"#
                ))
                let classCode = clean(firstMatch(
                    in: info,
                    pattern: #"lang="dkhp-malhp"[^>]*>[^<]*</span>\s*:\s*(.*?)(?:<|$)"#
                ))
                let capacity = cleanCell(cells[2])
                let counts = captures(in: capacity, pattern: #"(\d+)\s*/\s*(\d+)"#).first
                let enrolled = counts != nil && counts!.count >= 3 ? Int(counts![1]) : nil
                let maxSeats = counts != nil && counts!.count >= 3 ? Int(counts![2]) : nil
                let locked = statusRaw.localizedCaseInsensitiveContains("khóa")
                    || statusRaw.localizedCaseInsensitiveContains("đóng")
                guard !guid.isEmpty else { return nil }
                return SVClassSection(
                    guid: guid,
                    masterCourseCode: master?.isEmpty == true ? nil : master,
                    courseName: courseName,
                    statusText: statusRaw,
                    isLocked: locked,
                    classCode: classCode,
                    enrolledCount: enrolled,
                    maxSeats: maxSeats
                )
            }
    }

    // MARK: - Class section detail

    public static func parseClassSectionDetail(_ html: String, guid: String, masterCourseCode: String?) -> SVClassSectionDetail {
        let status = clean(firstMatch(
            in: html,
            pattern: #"lang="dkhp-trangthai"[^>]*>[^<]*</span>\s*:\s*<span[^>]*>(.*?)</span>"#
        ))
        let maxSeats = intValue(firstMatch(in: html, pattern: #"Sĩ số tối đa</span>\s*:\s*(?:<[^>]*>)*\s*(\d+)"#))

        // Attribute capture needs the full <tr> tag; parse rows with open tag included.
        let fullRows = captures(in: html, pattern: #"(<tr[^>]*tr-chitietlichdangky[^>]*>)(.*?)</tr>"#)
        var slots: [SVScheduleSlot] = []
        var practiceGroups: Set<Int> = []
        var requiresGroup = false

        for groups in fullRows where groups.count >= 3 {
            let attrs = groups[1]
            let cells = tableCells(groups[2])
            guard cells.count >= 2 else { continue }
            if attribute("data-chonnhom", in: attrs)?.lowercased() == "true" {
                requiresGroup = true
                if let group = intValue(attribute("data-nhomth", in: attrs)), group > 0 {
                    practiceGroups.insert(group)
                }
            }
            let scheduleRaw = clean(firstMatch(in: cells[0], pattern: #"lang="dkhp-lichhoc"[^>]*>[^<]*</span>\s*:\s*<b>(.*?)</b>"#))
            let campus = clean(firstMatch(in: cells[0], pattern: #"lang="dkhp-coso"[^>]*>[^<]*</span>\s*:\s*<b>(.*?)</b>"#))
            let building = clean(firstMatch(in: cells[0], pattern: #"lang="dkhp-daynha"[^>]*>[^<]*</span>\s*:\s*<b>(.*?)</b>"#))
            let room = clean(firstMatch(in: cells[0], pattern: #"lang="dkhp-phong"[^>]*>[^<]*</span>\s*:\s*<b>(.*?)</b>"#))
            let lecturer = clean(firstMatch(in: cells[1], pattern: #"lang="dkhp-gv"[^>]*>[^<]*</span>\s*:\s*(.*?)(?:</div>|<|$)"#))
            let dates = captures(in: cells[1], pattern: #"(\d{2}/\d{2}/\d{4})\s*-\s*(\d{2}/\d{2}/\d{4})"#).first
            let startDate = dates != nil && dates!.count >= 3 ? dates![1] : nil
            let endDate = dates != nil && dates!.count >= 3 ? dates![2] : nil
            let (sessionType, day, start, end) = parseScheduleLine(scheduleRaw)
            slots.append(SVScheduleSlot(
                sessionType: sessionType,
                dayOfWeek: day,
                startPeriod: start,
                endPeriod: end,
                campus: campus.isEmpty ? nil : campus,
                building: building.isEmpty ? nil : building,
                room: room.isEmpty ? nil : room,
                lecturer: lecturer.isEmpty ? nil : lecturer,
                startDate: startDate,
                endDate: endDate,
                practiceGroup: intValue(attribute("data-nhomth", in: attrs)).flatMap { $0 > 0 ? $0 : nil },
                rawSchedule: scheduleRaw
            ))
        }
        let locked = status.localizedCaseInsensitiveContains("khóa") || status.localizedCaseInsensitiveContains("đóng")
        let canEnroll = !slots.isEmpty && !locked && html.contains("DangKyHocPhan(this)")
        return SVClassSectionDetail(
            guid: guid,
            masterCourseCode: masterCourseCode,
            statusText: status.isEmpty ? nil : status,
            isLocked: locked,
            maxSeats: maxSeats,
            slots: slots,
            requiresPracticeGroup: requiresGroup,
            practiceGroups: practiceGroups.sorted(),
            canEnroll: canEnroll
        )
    }

    private static func parseScheduleLine(_ line: String) -> (String, Int?, Int?, Int?) {
        guard !line.isEmpty else { return ("", nil, nil, nil) }
        let parts = line.components(separatedBy: "-")
        let sessionType = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let day: Int? = {
            if let m = firstMatch(in: line, pattern: #"Thứ\s*(\d+)"#) { return Int(m) }
            if line.localizedCaseInsensitiveContains("chủ nhật") { return 8 }
            return nil
        }()
        let periods = captures(in: line, pattern: #"Tiết\s*(\d+)\s*->\s*(\d+)"#).first
        let start = periods != nil && periods!.count >= 3 ? Int(periods![1]) : intValue(firstMatch(in: line, pattern: #"Tiết\s*(\d+)"#))
        let end = periods != nil && periods!.count >= 3 ? Int(periods![2]) : start
        return (sessionType, day, start, end)
    }

    // MARK: - Enrolled courses

    public static func parseEnrollmentSummary(_ html: String) -> SVEnrollmentSummary {
        var totalCredits: Int = 0
        var totalTuition: Double?

        let totalRow = firstMatch(in: html, pattern: #"<tr>\s*<td colspan="5"[^>]*>Tổng</td>(.*?)</tr>"#)
        if let totalRow {
            let cells = tableCells("<tr>\(totalRow)</tr>")
            if cells.count > 1 { totalCredits = intValue(cleanCell(cells[1])) ?? 0 }
            if cells.count > 3 { totalTuition = doubleValue(cleanCell(cells[3])) }
        }

        let primaryTable = firstMatch(in: html, pattern: #"<table[^>]*id="dkHocPhan"[^>]*>(.*?)</table>"#) ?? html
        let rows = captures(in: primaryTable, pattern: #"<tr[^>]*onclick="SelectHocPhanDaDangKy\(this\);?"[^>]*>(.*?)</tr>"#)
        var courses: [SVEnrolledCourse] = []
        for groups in rows where !groups.isEmpty {
            let row = groups[0]
            let cells = tableCells(row)
            guard cells.count >= 13 else { continue }
            let actions = cells[0]
            let scheduleGUID = firstMatch(in: actions, pattern: #"XemChiTietLichHoc\(this,'([^']*)'"#)
            let dataID = attribute("data-idlhpdk", in: actions) ?? ""
            let dataGUID = attribute("data-guid", in: actions) ?? ""
            let canCancel = actions.contains("HuyLopHocPhanDangKy") || actions.contains("HuyDeHocLaiLopHocPhanDangKy")
            let code = cleanCell(cells[2])
            let name = cleanCell(cells[3])
            guard !code.isEmpty || !name.isEmpty else { continue }
            courses.append(SVEnrolledCourse(
                enrollmentID: dataID,
                enrollmentGUID: dataGUID,
                scheduleGUID: scheduleGUID,
                classCode: code,
                name: name,
                expectedClass: cleanCell(cells[4]),
                credits: intValue(cleanCell(cells[5])) ?? 0,
                practiceGroup: cleanCell(cells[6]),
                tuition: doubleValue(cleanCell(cells[7])),
                paymentDeadline: cleanCell(cells[8]),
                isPaid: cells[9].contains("class=\"check\""),
                registrationStatus: cleanCell(cells[10]),
                registeredDate: cleanCell(cells[11]),
                classStatus: cleanCell(cells[12]),
                canCancel: canCancel
            ))
        }

        if totalCredits == 0 {
            totalCredits = courses.reduce(0) { $0 + $1.credits }
        }
        if totalTuition == nil {
            let sum = courses.compactMap(\.tuition).reduce(0.0, +)
            totalTuition = sum > 0 ? sum : nil
        }
        return SVEnrollmentSummary(totalCredits: totalCredits, totalTuition: totalTuition, courses: courses)
    }

    // MARK: - Enrollment schedule detail

    public static func parseScheduleSlots(_ html: String) -> [SVScheduleSlot] {
        guard let table = firstMatch(in: html, pattern: #"<table[^>]*id="tbChiTietDKHP"[^>]*>(.*?)</table>"#) else {
            return []
        }
        let body = firstMatch(in: table, pattern: #"<tbody>(.*?)</tbody>"#) ?? table
        return captures(in: body, pattern: #"<tr[^>]*>(.*?)</tr>"#).compactMap { groups in
            guard let first = groups.dropFirst().first else { return nil }
            let cells = tableCells("<tr>\(first)</tr>")
            guard cells.count >= 8 else { return nil }
            let raw = cleanCell(cells[1])
            let dates = captures(in: cleanCell(cells[7]), pattern: #"(\d{2}/\d{2}/\d{4})"#).map { $0[0] }
            let (sessionType, day, start, end) = parseScheduleLine(raw)
            return SVScheduleSlot(
                sessionType: sessionType,
                dayOfWeek: day,
                startPeriod: start,
                endPeriod: end,
                campus: cleanCell(cells[5]),
                building: cleanCell(cells[4]),
                room: cleanCell(cells[3]),
                lecturer: cleanCell(cells[6]),
                startDate: dates.first,
                endDate: dates.count > 1 ? dates.last : nil,
                practiceGroup: intValue(cleanCell(cells[2])).flatMap { $0 > 0 ? $0 : nil },
                rawSchedule: raw
            )
        }
    }

    // MARK: - Curriculum framework (CTK)

    public static func parseFrameworkProgram(_ html: String) -> SVFrameworkProgram {
        let rows = captures(in: html, pattern: #"(<tr[^>]*>)(.*?)</tr>"#)
        var semesters: [SVFrameworkSemester] = []
        var currentSemester: Int = 0
        var currentGroupTitle: String = ""
        var currentGroupCredits: Int = 0
        var currentCourses: [SVFrameworkCourse] = []
        var totalRequired = 0
        var totalElective = 0
        var total = 0

        func flushGroup() {
            guard !currentGroupTitle.isEmpty || !currentCourses.isEmpty else { return }
            var sem = semesters.last
            if sem == nil || sem!.number != currentSemester {
                sem = SVFrameworkSemester(number: currentSemester, credits: 0, groups: [])
                semesters.append(sem!)
            }
            sem!.groups.append(SVFrameworkGroup(
                title: currentGroupTitle.isEmpty ? "Học phần" : currentGroupTitle,
                credits: currentGroupCredits,
                courses: currentCourses
            ))
            semesters[semesters.count - 1] = sem!
            currentGroupTitle = ""
            currentGroupCredits = 0
            currentCourses = []
        }

        for groups in rows where groups.count >= 3 {
            let openTag = groups[1]
            let row = groups[2]
            let cells = tableCells("<tr>\(row)</tr>")
            let texts = cells.map(cleanCell)
            guard !texts.isEmpty else { continue }

            let joined = texts.joined(separator: " ")
            if joined.contains("Tổng TC yêu cầu") {
                total = intValue(texts.dropFirst().first { intValue($0) != nil } ?? "") ?? total
                continue
            }
            if joined.contains("Tổng TC bắt buộc") {
                totalRequired = intValue(texts.dropFirst().first { intValue($0) != nil } ?? "") ?? totalRequired
                continue
            }
            if joined.contains("Tổng TC tự chọn") {
                totalElective = intValue(texts.dropFirst().first { intValue($0) != nil } ?? "") ?? totalElective
                continue
            }

            if openTag.contains("row-head-hover"), let semNum = intValue(firstMatch(in: joined, pattern: #"Học kỳ\s*(\d+)"#)) {
                flushGroup()
                currentSemester = semNum
                semesters.append(SVFrameworkSemester(number: semNum, credits: 0, groups: []))
                continue
            }
            if openTag.contains("row-head"), !openTag.contains("row-head-hover"), currentSemester > 0 {
                let title = texts.first ?? ""
                if title.localizedCaseInsensitiveContains("học phần") {
                    flushGroup()
                    currentGroupTitle = title
                    currentGroupCredits = intValue(texts.count > 1 ? texts[1] : "") ?? 0
                }
                continue
            }
            guard currentSemester > 0, texts.count >= 9,
                  intValue(texts[0]) != nil,
                  firstMatch(in: texts[2], pattern: #"(\d{6,})"#) != nil
            else { continue }

            let countsForGPA = !texts[1].hasSuffix("*")
            let name = texts[1].trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "*")))
            let code = texts[2]
            let credits = intValue(texts[4]) ?? 0
            let theoryHours = intValue(texts[5]) ?? 0
            let practiceHours = intValue(texts[6]) ?? 0
            let prereq = texts[3].isEmpty ? nil : texts[3]
            let electiveGroup = (texts[7].isEmpty || texts[7] == "0") ? nil : texts[7]
            let requiredGroupCredits = intValue(texts[8])
            let passCell = cells.count > 9 ? cells[9] : ""
            let result: SVFrameworkCourseResult = {
                if passCell.contains("class=\"check\"") { return .passed }
                if passCell.contains("class=\"no-check\"") { return .failed }
                if openTag.contains("colorSTLichHoc") { return .studying }
                return .pending
            }()
            currentCourses.append(SVFrameworkCourse(
                code: code,
                name: name,
                credits: credits,
                theoryHours: theoryHours,
                practiceHours: practiceHours,
                prerequisiteText: prereq,
                electiveGroup: electiveGroup,
                requiredGroupCredits: requiredGroupCredits,
                result: result,
                countsForGPA: countsForGPA
            ))
        }
        flushGroup()

        // Fill semester credit totals from the first group of each semester header when available.
        for idx in semesters.indices {
            let sum = semesters[idx].groups.reduce(into: 0) { $0 += $1.credits }
            if semesters[idx].credits == 0 {
                semesters[idx].credits = sum > 0 ? sum : semesters[idx].courses.reduce(into: 0) { $0 += $1.credits }
            }
        }

        if total == 0 { total = semesters.reduce(into: 0) { $0 += $1.credits } }
        if totalRequired == 0 {
            totalRequired = semesters.reduce(into: 0) { acc, sem in
                acc += sem.groups.filter { $0.title.contains("bắt buộc") }.reduce(into: 0) { $0 += $1.credits }
            }
        }
        if totalElective == 0 {
            totalElective = semesters.reduce(into: 0) { acc, sem in
                acc += sem.groups.filter { $0.title.contains("tự chọn") }.reduce(into: 0) { $0 += $1.credits }
            }
        }
        return SVFrameworkProgram(
            totalCredits: total,
            totalRequiredCredits: totalRequired,
            totalElectiveCredits: totalElective,
            semesters: semesters
        )
    }
}
