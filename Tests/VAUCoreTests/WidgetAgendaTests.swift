import Foundation
import Testing
import VAUCore

@Suite("Widget schedule")
struct WidgetAgendaTests {
    let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 7 * 3600)!
        return value
    }()

    func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    func lesson(_ day: Int, _ hour: Int, exam: Bool = false) -> ScheduleEntry {
        ScheduleEntry(id: "private-value", kind: exam ? .exam(.init(seatNumber: "private-value")) : .lesson,
                      courseCode: "private-value", subjectName: "Aerodynamics", roomCode: "A101",
                      date: date(day, 0), startPeriod: 1, endPeriod: 2, startTimeText: "\(hour):00",
                      endTimeText: "\(hour + 1):00", lecturerName: "private-value")
    }

    @Test func timelineHandlesMidnightAndConsecutiveLessons() {
        let now = date(22, 8)
        let agenda = WidgetAgenda(entries: [lesson(23, 10), lesson(22, 10), lesson(22, 9)],
                                  bells: .defaultVAU, language: .vi, date: now, calendar: calendar)
        #expect(agenda.refreshDates(from: now, calendar: calendar) == [
            now, date(22, 9), date(22, 10), date(22, 11), date(23, 0), date(23, 10), date(23, 11), date(28, 0)
        ])
        #expect(agenda.remaining(at: date(22, 10)).first?.start == date(22, 10))
        #expect(agenda.remaining(at: date(23, 11)).isEmpty)
    }

    @Test func expiresOnMondayAndOmitsUnneededFields() throws {
        let agenda = WidgetAgenda(entries: [lesson(21, 9), lesson(27, 12, exam: true), lesson(28, 9)],
                                  bells: .defaultVAU, language: .en, date: date(22, 9), calendar: calendar)
        #expect(agenda.classes.count == 1)
        #expect(agenda.classes.first?.isExam == true)
        #expect(agenda.expiresAt == date(28, 0))
        #expect(agenda.remaining(at: date(28, 0)).isEmpty)
        let data = try JSONEncoder().encode(agenda)
        #expect(!String(decoding: data, as: UTF8.self).contains("private-value"))
        #expect(try JSONDecoder().decode(WidgetAgenda.self, from: data) == agenda)
    }

    @Test func normalizesCongHoaPrefixedRoomCodesForWidgetDisplay() {
        let now = date(24, 8)
        let chgEntry = ScheduleEntry(
            id: "chg-1",
            kind: .lesson,
            courseCode: "0101",
            subjectName: "Kiến trúc máy tính",
            roomCode: "CHG505",
            date: date(24, 0),
            startPeriod: 6,
            endPeriod: 9,
            startTimeText: "12:00",
            endTimeText: "15:35"
        )
        let agenda = WidgetAgenda(entries: [chgEntry], bells: .defaultVAU, language: .vi, date: now, calendar: calendar)
        #expect(agenda.classes.first?.room == "G505")
    }

    @Test func resolvesIdenticalRuntimeSharedGroupsAcrossResignedAppAndWidgetExtension() throws {
        // Simulates an IPA originally built under Team RV2GXBQQP2, then re-signed by ESign/Feather/Sideloadly
        // under a different Team (ABC9876543) with a renamed Bundle ID (com.custom.vau) and wildcard keychain + App Group!
        let mockCMSPrefix = Data([0x30, 0x82, 0x01, 0x00])
        let plistXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>ApplicationIdentifierPrefix</key>
            <array><string>ABC9876543</string></array>
            <key>TeamIdentifier</key>
            <array><string>ABC9876543</string></array>
            <key>Entitlements</key>
            <dict>
                <key>application-identifier</key>
                <string>ABC9876543.*</string>
                <key>com.apple.developer.team-identifier</key>
                <string>ABC9876543</string>
                <key>keychain-access-groups</key>
                <array><string>ABC9876543.*</string></array>
                <key>com.apple.security.application-groups</key>
                <array><string>group.com.custom.vau</string></array>
            </dict>
        </dict>
        </plist>
        """
        let mockProvision = mockCMSPrefix + Data(plistXML.utf8) + Data([0x00, 0x01, 0x02])
        let parsed = try #require(WidgetSharedAccessResolver.parseMobileProvision(mockProvision))

        #expect(parsed.teamIdentifier == "ABC9876543")
        #expect(parsed.applicationIdentifierPrefix == "ABC9876543.")
        #expect(parsed.applicationGroups == ["group.com.custom.vau"])
        #expect(parsed.keychainAccessGroups == ["ABC9876543.*"])

        // Stale build-time Info.plist value left over from original Xcode archive
        let staleInfoPlistGroup = "RV2GXBQQP2.com.vinhkhang.vau.edu.agenda"

        let appPlan = WidgetSharedAccessResolver.resolvePlan(
            bundleIdentifier: "com.custom.vau",
            isExtension: false,
            infoPlistAgendaGroup: staleInfoPlistGroup,
            provisioning: parsed
        )
        let widgetPlan = WidgetSharedAccessResolver.resolvePlan(
            bundleIdentifier: "com.custom.vau.schedule",
            isExtension: true,
            infoPlistAgendaGroup: staleInfoPlistGroup,
            provisioning: parsed
        )

        #expect(appPlan == widgetPlan)
        #expect(appPlan.hostBundleIdentifier == "com.custom.vau")
        #expect(appPlan.runtimeTeamPrefix == "ABC9876543.")
        #expect(appPlan.appGroupIdentifiers.first == "group.com.custom.vau")
        #expect(appPlan.keychainAccessGroups.first == "ABC9876543.com.custom.vau.agenda")
        #expect(appPlan.keychainAccessGroups.contains("ABC9876543.com.vinhkhang.vau.edu.agenda"))
        // Must preserve literal `"<TEAM>.*"` (required by web `zsign` IPA signers) and exclude private app bundle ID!
        #expect(appPlan.keychainAccessGroups.contains("ABC9876543.*"))
        #expect(!appPlan.keychainAccessGroups.contains("ABC9876543.com.custom.vau"))
    }

    @Test func fallsBackToProbedKeychainTeamPrefixWhenMobileProvisionIsAbsent() {
        let appPlan = WidgetSharedAccessResolver.resolvePlan(
            bundleIdentifier: "com.vinhkhang.vau.edu",
            isExtension: false,
            infoPlistAgendaGroup: "RV2GXBQQP2.com.vinhkhang.vau.edu.agenda",
            provisioning: nil,
            probedDefaultKeychainGroup: "NEWTEAM999.com.vinhkhang.vau.edu"
        )
        let widgetPlan = WidgetSharedAccessResolver.resolvePlan(
            bundleIdentifier: "com.vinhkhang.vau.edu.schedule",
            isExtension: true,
            infoPlistAgendaGroup: "RV2GXBQQP2.com.vinhkhang.vau.edu.agenda",
            provisioning: nil,
            probedDefaultKeychainGroup: "NEWTEAM999.com.vinhkhang.vau.edu.schedule"
        )

        #expect(appPlan == widgetPlan)
        #expect(appPlan.runtimeTeamPrefix == "NEWTEAM999.")
        #expect(appPlan.keychainAccessGroups.first == "NEWTEAM999.com.vinhkhang.vau.edu.agenda")
    }

    @Test func widgetLMSSnapshotPrioritizesSoonestDueFirstAndDecodesLegacyPayloads() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let course = LMSCourse(id: 10, shortName: "511003", fullName: "Kiến trúc máy tính - HK2 26-27")
        let soonest = LMSAssignment(
            id: 1, cmid: 101, courseID: 10, courseName: "Kiến trúc máy tính",
            name: "Lab 1 (Sắp hạn)", dueDate: now.addingTimeInterval(4 * 3600),
            submissionStatus: .notSubmitted
        )
        let later = LMSAssignment(
            id: 2, cmid: 102, courseID: 10, courseName: "Kiến trúc máy tính",
            name: "Lab 2 (Tuần sau)", dueDate: now.addingTimeInterval(72 * 3600),
            submissionStatus: .notSubmitted
        )
        let undated = LMSAssignment(
            id: 3, cmid: 103, courseID: 10, courseName: "Kiến trúc máy tính",
            name: "Bài tập mở không hạn", dueDate: nil,
            submissionStatus: .notSubmitted
        )
        let submitted = LMSAssignment(
            id: 4, cmid: 104, courseID: 10, courseName: "Kiến trúc máy tính",
            name: "Lab 0 (Đã nộp)", dueDate: now.addingTimeInterval(2 * 3600),
            submissionStatus: .submitted
        )
        let overview = LMSDashboardOverview(
            courses: [course],
            assignments: [later, undated, submitted, soonest],
            quizzes: [],
            upcomingEvents: [
                LMSCalendarEvent(id: 500, name: "Điểm danh", moduleName: "attendance", courseID: 10, startDate: now.addingTimeInterval(1800))
            ],
            fetchedAt: now
        )

        let snapshot = WidgetAgenda.LMSSnapshot(from: overview, now: now)
        #expect(snapshot.completedTasks == 1)
        #expect(snapshot.totalTasks == 4)
        #expect(snapshot.percentageInt == 25)
        let ordered = snapshot.prioritizedTasks(at: now)
        #expect(ordered.map { $0.title } == ["Lab 1 (Sắp hạn)", "Lab 2 (Tuần sau)", "Bài tập mở không hạn"])

        let agenda = WidgetAgenda(entries: [], bells: .defaultVAU, language: .vi, date: now, lms: snapshot)
        let encoded = try JSONEncoder().encode(agenda)
        let decoded = try JSONDecoder().decode(WidgetAgenda.self, from: encoded)
        #expect(decoded.lms == snapshot)
        #expect(decoded.refreshDates(from: now).contains(now.addingTimeInterval(4 * 3600)))

        // Backward-compatibility check: legacy JSON payload without `lms` key decodes cleanly.
        let legacyJSON = #"{"language":"vi","expiresAt":\#(now.addingTimeInterval(3600).timeIntervalSinceReferenceDate),"classes":[]}"#
        let legacyDecoded = try JSONDecoder().decode(WidgetAgenda.self, from: Data(legacyJSON.utf8))
        #expect(legacyDecoded.lms == nil)
    }
}
