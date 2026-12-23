import Foundation
import Testing
import VAUCore
import VAUNetworking
@testable import VAUFeatures

@MainActor
struct TuitionLedgerTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var sections: [TuitionSectionItem] { TestStudentFixtures.tuitionOverview(around: now).courseSections }

    @Test func filtersAndMatchesVietnameseAndSectionCodes() {
        var ledger = TuitionLedger(filter: .unpaid, search: "  do an tong hop ")
        #expect(ledger.rows(sections, now: now).map(\.id) == ["tui-6"])
        ledger.search = "it4212"
        #expect(ledger.rows(sections, now: now).map(\.id) == ["tui-4"])
        ledger.search = "010100421402"
        #expect(ledger.rows(sections, now: now).map(\.id) == ["tui-5"])
        ledger.filter = .paid
        #expect(ledger.rows(sections, now: now).isEmpty)
        ledger.search = ""
        #expect(ledger.rows(sections, now: now).count == 3)
    }

    @Test func deadlineOrderUsesExtendedDateAndIgnoresPaidCourses() {
        let unpaid = TuitionLedger(filter: .unpaid, order: .deadline)
        #expect(unpaid.rows(sections, now: now).map(\.id) == ["tui-6", "tui-5", "tui-4"])
        let overdue = TuitionLedger(filter: .overdue)
        #expect(overdue.rows(sections, now: now).map(\.id) == ["tui-6"])
        #expect(overdue.rows(sections, now: now.addingTimeInterval(10 * 86_400)).count == 1)
        #expect(overdue.rows(sections, now: now.addingTimeInterval(19 * 86_400)).count == 3)
        #expect(TuitionLedger(filter: .extended).rows(sections, now: now).count == 1)
    }

    @Test func extensionCutoffIsNotADueDate() {
        let item = TuitionSectionItem(id: "X", courseSectionCode: "1", subjectCode: "2", subjectName: "X",
                                     isPaid: false, hasTuitionExtension: true,
                                     tuitionExtensionDeadline: now.addingTimeInterval(-10))
        #expect(item.outstandingDeadline == nil)
        #expect(item.status(asOf: now) == .noDeadline)
        #expect(!item.canEditExtension(asOf: now))
        #expect(TuitionLedger(filter: .overdue).rows([item], now: now).isEmpty)
    }

    @Test func neverRequestsAnInventedSemester() async {
        let repo = StubStudentRepository()
        await repo.setSemesters([])
        await repo.setTuitionLoader { _ in
            Issue.record("Should not request tuition with no semester")
            throw URLError(.badURL)
        }
        let store = TuitionStore(repository: repo)
        await store.load()
        #expect(store.failureStage == .semesters)
        #expect(store.loadState == .failed("missing-data"))
        #expect(store.selectedSemesterID == nil)
        await repo.setSemesters(TestStudentFixtures.semesters)
        await repo.setTuitionLoader(nil)
        await store.load(forceRefresh: true)
        #expect(store.loadState == .loaded)
    }

    @Test func overviewFailureIdentifiesStageAndRedactsServerDetails() async {
        let repo = StubStudentRepository()
        await repo.setTuitionLoader { _ in
            throw HTTPError.httpStatus(code: 401, message: "private", body: Data("private".utf8))
        }
        let store = TuitionStore(repository: repo)
        await store.load()
        #expect(store.failureStage == .overview)
        #expect(store.loadState == .failed("HTTP 401"))
        #expect(TuitionStore.diagnostic(HTTPError.transportError("private")) == "transport")
        #expect(TuitionStore.diagnostic(BFFDecodeError.serverRejected(statusCode: 403, message: "private")) == "server 403")
    }

    @Test func accountIdentifierIsReplacedByTheCurrentProfileCode() async throws {
        let repo = StubStudentRepository()
        let store = TuitionStore(repository: repo, studentCode: "account-identifier")
        await store.load()
        #expect(store.resolvedStudentCode == TestStudentFixtures.summaryProfile.studentCode)
        #expect(store.loadState == .loaded)
    }

    @Test func accessDeniedClearsTheOverviewAndWaitsForExplicitRetry() async {
        let repo = StubStudentRepository()
        let store = TuitionStore(repository: repo)
        await store.load()
        #expect(store.overview != nil)
        await repo.setTuitionLoader { _ in
            throw HTTPError.httpStatus(code: 401, message: nil, body: Data())
        }
        await store.load(forceRefresh: true)
        #expect(store.accessDenied)
        #expect(store.overview == nil)
        #expect(!store.refreshFailed)
        await repo.setTuitionLoader(nil)
        await store.load()
        await store.returnedFromPortal()
        #expect(store.loadState == .failed("HTTP 401"))
        await store.load(forceRefresh: true)
        #expect(!store.accessDenied)
        #expect(store.overview != nil)
    }

    @Test func failedRefreshPreservesOnlyTheCurrentSemester() async {
        let repo = StubStudentRepository()
        let store = TuitionStore(repository: repo)
        await store.load()
        let original = store.overview
        await repo.setTuitionLoader { _ in throw URLError(.notConnectedToInternet) }
        await store.load(forceRefresh: true)
        #expect(store.refreshFailed)
        #expect(store.overview == original)
        await store.selectSemester(20252)
        #expect(store.overview == nil)
        #expect(store.selectedSemesterID == 20252)
        guard case .failed = store.loadState else { Issue.record("Expected load failure"); return }
    }

    @Test func overlappingRetriesOnlyLoadOnce() async {
        let repo = StubStudentRepository()
        let store = TuitionStore(repository: repo)
        let (requests, started) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        await repo.setTuitionLoader { _ in
            started.yield(())
            for await _ in release { break }
            throw HTTPError.httpStatus(code: 401, message: nil, body: Data())
        }
        let first = Task { await store.load() }
        for await _ in requests { break }
        await repo.setTuitionLoader { _ in
            Issue.record("Repeated the same in-flight request")
            throw URLError(.badURL)
        }
        await store.load(forceRefresh: true)
        resume.finish()
        await first.value
        #expect(store.accessDenied)
    }

    @Test func lateFailureDoesNotReplaceMoreRecentSelection() async {
        let repo = StubStudentRepository()
        let store = TuitionStore(repository: repo)
        await store.load()
        let (requests, started) = AsyncStream<Void>.makeStream()
        let (release, resume) = AsyncStream<Void>.makeStream()
        await repo.setTuitionLoader { _ in
            started.yield(())
            for await _ in release { break }
            throw URLError(.timedOut)
        }
        let old = Task { await store.selectSemester(20252) }
        for await _ in requests { break }
        await repo.setTuitionLoader(nil)
        await store.selectSemester(20261)
        resume.finish()
        await old.value
        #expect(store.selectedSemesterID == 20261)
        #expect(store.loadState == .loaded)
        #expect(!store.refreshFailed)
        #expect(store.overview?.externalTermID == 20261)
    }

    @Test func portalDestinationsUseSchoolOriginAndNoAccountData() {
        #expect(TuitionPortal.home.url == AppEnvironment.production.portalBaseURL)
        #expect(TuitionPortal.installments.url.absoluteString == "https://portal.vau.edu.vn/tuition/course-installment-payment")
        #expect(TuitionPortal.debt.url.absoluteString == "https://portal.vau.edu.vn/tuition/debt-lookup")
        #expect(TuitionPortal.transactions.url.absoluteString == "https://portal.vau.edu.vn/tuition/transactions")
    }

    @Test func tuitionServicesIncludeExactlyTheThreeStudentPages() {
        #expect(TuitionPortal.services == [.installments, .debt, .transactions])
        for service in TuitionPortal.services {
            #expect(service.url.query == nil)
            #expect(service.url.fragment == nil)
            #expect(!service.title(.vi).isEmpty)
            #expect(!service.title(.en).isEmpty)
        }
    }
}
