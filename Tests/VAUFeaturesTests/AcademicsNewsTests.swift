import Foundation
import Testing
import VAUCore
import VAUFeatures
import VAUNetworking
import VAUStorage

private actor TestPlatformBridge: PlatformBridge {
    private var reminders: [LocalStudyReminder]
    private(set) var cancelAllCallCount = 0

    init(reminders: [LocalStudyReminder] = []) {
        self.reminders = reminders
    }

    nonisolated var appVersionString: String { "1.0.9" }
    nonisolated var appBuildNumber: String { "31" }

    func performSilentOIDCLogin(
        transaction: OIDCAuthorizationTransaction,
        username: String,
        password: String
    ) async throws -> SilentOIDCLoginResult {
        SilentOIDCLoginResult(authorizationCode: "test-code", state: transaction.state)
    }

    func isBiometricAuthenticationAvailable() async -> Bool { false }
    func authenticateBiometrically(reason: String) async throws -> Bool { false }
    func generateQRCodePNGData(payload: String, pixelSize: Int) async -> Data? { nil }

    func syncStudyReminders(_ reminders: [LocalStudyReminder]) async throws {
        self.reminders = reminders
    }

    func listScheduledStudyReminders() async -> [LocalStudyReminder] {
        reminders
    }

    func cancelAllStudyReminders() async {
        cancelAllCallCount += 1
        reminders = []
    }

    func openExternalURL(_ url: URL) async -> Bool { true }
    func openAppleMapsDirections(
        destinationName: String,
        address: String,
        latitude: Double,
        longitude: Double
    ) async -> Bool { true }
    func inspectDeviceSecurity(strictMode: Bool) async -> DeviceSecurityReport {
        DeviceSecurityReport()
    }
    func loadAdmissionEncryptionKey() async -> String? { nil }
    func saveAdmissionEncryptionKey(_ base64Key: String) async throws {}
    func copyToClipboard(_ text: String) async {}
    func triggerHaptic(_ style: HapticFeedbackStyle) async {}
    func setScreenBrightnessBoost(enabled: Bool) async {}
}

@Suite("GradesStore and What-If Projections")
@MainActor
struct GradesStoreTests {
    @Test func loadsTranscriptAndComputesWhatIfProjection() async throws {
        let repository = StubStudentRepository()
        let store = GradesStore(repository: repository)

        await store.load()

        let transcript = try #require(store.transcript)
        #expect(store.loadState == .loaded)
        #expect(transcript.semesters.count == 4)
        #expect(transcript.overview.cumulativeCredits == 92)

        let baseline = try #require(store.projectedGPA)
        #expect(abs(baseline.deltaGPA4) < 0.0001)
        #expect(baseline.projectedCredits == 92)

        let added = store.addWhatIfCourse(
            title: "Flight Systems Capstone",
            credits: 4,
            expectedGrade: .a
        )
        let afterAdd = try #require(store.projectedGPA)
        #expect(afterAdd.projectedGPA4 > transcript.overview.cumulativeGPA4)
        #expect(afterAdd.deltaGPA4 > 0)
        #expect(afterAdd.deltaGPA10 > 0)
        #expect(afterAdd.projectedCredits == 96)
        #expect(afterAdd.addedCredits == 4)

        store.updateWhatIfCourse(id: added.id, credits: 12, expectedGrade: .f)
        #expect(store.whatIfCourses.first?.credits == 6)
        let afterFail = try #require(store.projectedGPA)
        #expect(afterFail.deltaGPA4 < 0)

        store.resetWhatIfCourses()
        #expect(!store.hasWhatIfChanges)
        let afterReset = try #require(store.projectedGPA)
        #expect(abs(afterReset.deltaGPA4) < 0.0001)
    }

    @Test func passingRetakeReplacesGradePointsWithoutInflatingCredits() async throws {
        let repository = StubStudentRepository()
        let store = GradesStore(repository: repository)
        await store.load()

        let candidates = store.retakeCandidateCourses
        #expect(!candidates.isEmpty)
        let lowest = try #require(candidates.first)
        #expect(lowest.parsedLetterGrade != .a)

        let retake = store.addRetakeSimulation(for: lowest)
        #expect(retake.isRetake)
        #expect(retake.previousGrade == lowest.parsedLetterGrade)

        let projected = try #require(store.projectedGPA)
        #expect(projected.projectedCredits == TestStudentFixtures.transcript.overview.cumulativeCredits)
        #expect(projected.addedCredits == 0)
        #expect(projected.deltaGPA4 > 0)

        store.removeWhatIfCourse(id: retake.id)
        #expect(store.whatIfCourses.isEmpty)
    }
}

@Suite("AttendanceStore Filtering and Complaint Validation")
@MainActor
struct AttendanceStoreTests {
    private static func makeReferenceDate() -> (date: Date, calendar: Calendar) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .gmt
        calendar.firstWeekday = 2
        // Wednesday ensures day(-1) and day(-2) fall inside .thisWeek while day(-7) falls in .lastWeek.
        let components = DateComponents(year: 2026, month: 12, day: 23, hour: 12, minute: 0)
        let date = calendar.date(from: components) ?? Date()
        return (date, calendar)
    }

    @Test func groupsTemporalSectionsAndFiltersBySubject() async throws {
        let (refDate, calendar) = Self.makeReferenceDate()
        let repository = StubStudentRepository(referenceDate: refDate, calendar: calendar)
        let store = AttendanceStore(
            repository: repository,
            calendar: calendar,
            nowProvider: { refDate }
        )

        await store.load()

        #expect(store.loadState == .loaded)
        #expect(store.availableSubjects.count == 5)

        let buckets = store.groupedSections.map(\.bucket)
        #expect(buckets.contains(.today))
        #expect(buckets.contains(.thisWeek))
        #expect(buckets.contains(.lastWeek))
        #expect(buckets.contains(.older))

        let targetSubject = "Phát triển ứng dụng iOS nâng cao"
        store.selectSubject(targetSubject)
        #expect(store.filteredRecords.count == 2)
        #expect(store.filteredRecords.allSatisfy { $0.subjectName == targetSubject })
        #expect(store.activeStats.presentCount == 1)
        #expect(store.activeStats.lateCount == 1)
        #expect(store.activeStats.absentCount == 0)

        store.selectSubject(nil)
        #expect(store.filteredRecords.count == 7)
    }

    @Test func validatesAndSubmitsAttendanceComplaintsAndLoadsAuditLog() async throws {
        let (refDate, calendar) = Self.makeReferenceDate()
        let repository = StubStudentRepository(referenceDate: refDate, calendar: calendar)
        let store = AttendanceStore(
            repository: repository,
            calendar: calendar,
            nowProvider: { refDate }
        )
        await store.load()

        let auditEntries = await store.fetchAttendanceRecordHistory(recordID: "att-2")
        #expect(!auditEntries.isEmpty)
        #expect(auditEntries.first?.actorName == "ThS. Trần Quốc Bảo")

        let emptyOK = await store.submitAttendanceComplaint(recordID: "att-2", content: "   \n\t ")
        #expect(!emptyOK)
        if case .failed = store.complaintSubmissionState {
            #expect(true)
        } else {
            Issue.record("Expected failed state for empty complaint content")
        }

        let overLimit = String(repeating: "a", count: AttendanceComplaint.maxContentLength + 1)
        let overLimitOK = await store.submitAttendanceComplaint(recordID: "att-2", content: overLimit)
        #expect(!overLimitOK)
        if case .failed = store.complaintSubmissionState {
            #expect(true)
        } else {
            Issue.record("Expected failed state for complaint over 2000 characters")
        }
        #expect(store.record(withID: "att-2")?.complaint == nil)

        let validContent = "  Em da quet the dau gio nhung may dong bo tre 5 phut.  "
        let submittedOK = await store.submitAttendanceComplaint(recordID: "att-2", content: validContent)
        #expect(submittedOK)
        let updatedRecord = try #require(store.record(withID: "att-2"))
        #expect(updatedRecord.complaint?.content == validContent.trimmingCharacters(in: .whitespacesAndNewlines))
        #expect(updatedRecord.complaint?.status == .pending)
    }
}

@Suite("TuitionStore Overview and Extension Updates")
@MainActor
struct TuitionStoreTests {
    @Test func loadsOverviewAndRoundTripsExtensionUpdateAgainstStubRepository() async throws {
        let refDate = Date(timeIntervalSince1970: 1_798_000_000)
        let repository = StubStudentRepository(referenceDate: refDate)
        let store = TuitionStore(repository: repository, nowProvider: { refDate })

        await store.load()

        #expect(store.loadState == .loaded)
        #expect(store.selectedSemesterID == 20261)
        #expect(store.resolvedStudentCode == TestStudentFixtures.studentCode)
        #expect(store.paidCount == 3)
        #expect(store.unpaidCount == 3)
        #expect(store.extendedCount == 1)

        let target = try #require(store.sections.first { $0.courseSectionCode == "010100421402" })
        #expect(!target.isPaid)
        #expect(!target.hasTuitionExtension)

        let newDate = refDate.addingTimeInterval(12 * 86_400)
        let formattedISO = TuitionStore.formatExtensionDateISO8601(newDate)
        #expect(formattedISO.hasSuffix("+07:00"))
        #expect(formattedISO.count == 25)

        let ok = await store.submitExtension(
            for: target,
            extensionDate: newDate,
            reason: "Cho gia dinh chuyen khoan dot 2",
            language: .vi
        )
        #expect(ok)
        #expect(store.extendedCount == 2)

        let refreshedTarget = try #require(store.sections.first { $0.courseSectionCode == "010100421402" })
        #expect(refreshedTarget.hasTuitionExtension)
        #expect(refreshedTarget.reasonText == "Cho gia dinh chuyen khoan dot 2")

        let paidSection = try #require(store.sections.first { $0.isPaid })
        let paidRejected = await store.submitExtension(
            for: paidSection,
            extensionDate: newDate,
            reason: nil,
            language: .en
        )
        #expect(!paidRejected)
        if case .failed = store.updateState {
            #expect(true)
        } else {
            Issue.record("Expected failed state when attempting to extend a paid section")
        }
    }
}

@Suite("NewsStore Filtering, Pagination, Unread Tracking, and Reminders")
@MainActor
struct NewsStoreTests {
    @Test func paginatesFiltersByCategoryAndSearchAndPersistsReadState() async throws {
        let suiteName = "vau.tests.news.\(UUID().uuidString)"
        let preferences = UserPreferencesStore(suiteName: suiteName)
        await preferences.resetAll()

        let refDate = Date(timeIntervalSince1970: 1_798_000_000)
        let repository = StubStudentRepository(referenceDate: refDate)
        let store = NewsStore(
            repository: repository,
            preferences: preferences,
            pageSize: 4
        )

        await store.loadInitial()
        #expect(store.categories.count == 10)
        #expect(store.articles.count == 4)
        #expect(store.hasNextPage)
        #expect(store.unreadCount == 4)

        await store.loadNextPage()
        #expect(store.articles.count == 8)
        #expect(store.hasNextPage)

        await store.loadNextPage()
        #expect(store.articles.count == 10)
        #expect(!store.hasNextPage)
        #expect(store.unreadCount == 10)

        let detail = await store.loadDetail(articleID: "news-1")
        #expect(detail?.id == "news-1")
        #expect(detail?.attachments.count == 1)
        #expect(store.isRead("news-1"))
        #expect(store.unreadCount == 9)

        await store.markAllLoadedAsRead()
        #expect(store.unreadCount == 0)

        let restoredStore = NewsStore(
            repository: repository,
            preferences: preferences,
            pageSize: 10
        )
        await restoredStore.loadInitial()
        #expect(restoredStore.unreadCount == 0)

        await store.selectCategory("hoc-bong")
        #expect(store.articles.count == 1)
        #expect(store.articles.first?.categoryID == "hoc-bong")

        await store.selectCategory(nil)
        store.searchQuery = "F100"
        await store.submitSearchNow()
        #expect(!store.articles.isEmpty)
        #expect(store.articles.allSatisfy {
            ($0.title + " " + ($0.excerpt ?? "")).localizedCaseInsensitiveContains("F100")
        })

        let paragraphs = NewsHTMLFormatter.paragraphs(
            fromHTML: "<article><h2>Thong bao &amp; Lich thi</h2><p>Phong F100&nbsp;- Day H</p></article>",
            fallbackPlainText: ""
        )
        #expect(paragraphs == ["Thong bao & Lich thi", "Phong F100 - Day H"])

        await preferences.resetAll()
    }

    @Test func loadsAndCancelsScheduledRemindersViaPlatformBridge() async throws {
        let suiteName = "vau.tests.reminders.\(UUID().uuidString)"
        let preferences = UserPreferencesStore(suiteName: suiteName)
        await preferences.resetAll()

        let refDate = Date(timeIntervalSince1970: 1_798_000_000)
        let sampleReminder = LocalStudyReminder(
            id: "rem-1",
            scheduleEntryID: "test-exam-f100",
            subjectName: "Kiến trúc hệ thống hàng không",
            roomCode: "F100",
            classStartDate: refDate.addingTimeInterval(3600),
            triggerDate: refDate.addingTimeInterval(1800),
            leadMinutes: 30,
            isExam: true
        )
        let bridge = TestPlatformBridge(reminders: [sampleReminder])
        let repository = StubStudentRepository(referenceDate: refDate)
        let store = NewsStore(
            repository: repository,
            preferences: preferences,
            platformBridge: bridge
        )

        await store.loadReminders()
        #expect(store.scheduledReminders.count == 1)
        #expect(store.remindersEnabled)

        await store.updateReminderLeadMinutes(60)
        #expect(store.reminderLeadMinutes == 60)

        await store.toggleRemindersEnabled(false)
        #expect(!store.remindersEnabled)
        #expect(store.scheduledReminders.isEmpty)
        #expect(await bridge.cancelAllCallCount == 1)

        await preferences.resetAll()
    }

    @Test func decodesVietnameseNamedHTMLEntitiesAndBuildsRichBlocks() {
        let html = """
        <style>.x{color:red;}</style>
        <p>Căn cứ <strong>Th&ocirc;ng tư</strong> số 40/2026 ng&agrave;y 15/5/2026 của Bộ Gi&aacute;o dục v&agrave; Đ&agrave;o tạo về c&ocirc;ng t&aacute;c sinh vi&ecirc;n;</p>
        <ul><li>Ph&ograve;ng TS&amp;CTSV th&amp;ocirc;ng b&aacute;o hệ ch&iacute;nh quy r&egrave;n luyện v&agrave; ph&uacute;c khảo <a href="https://portal.vau.edu.vn/form">tại đây</a>.</li></ul>
        <img src="/media/news/banner.png" alt="banner" />
        """

        let paragraphs = NewsHTMLFormatter.paragraphs(fromHTML: html, fallbackPlainText: "")
        #expect(paragraphs.count == 2)
        #expect(paragraphs[0] == "Căn cứ Thông tư số 40/2026 ngày 15/5/2026 của Bộ Giáo dục và Đào tạo về công tác sinh viên;")
        #expect(paragraphs[1] == "Phòng TS&CTSV thông báo hệ chính quy rèn luyện và phúc khảo tại đây.")

        let blocks = NewsHTMLFormatter.blocks(fromHTML: html, fallbackPlainText: "")
        #expect(blocks.count == 3)
        if case let .paragraph(p) = blocks[0] {
            #expect(String(p.characters).contains("Thông tư"))
            #expect(!String(p.characters).contains("&ocirc;"))
        } else {
            Issue.record("Expected paragraph block first")
        }
        if case let .bullet(b) = blocks[1] {
            #expect(String(b.characters).contains("phúc khảo tại đây."))
        } else {
            Issue.record("Expected bullet block second")
        }
        if case let .image(url) = blocks[2] {
            #expect(url == AppEnvironment.production.mediaBaseURL.appending(path: "media/news/banner.png"))
        } else {
            Issue.record("Expected image block third")
        }
    }
}
