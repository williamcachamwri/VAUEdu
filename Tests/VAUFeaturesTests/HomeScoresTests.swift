import Foundation
import Testing
import VAUCore
import VAUNetworking
@testable import VAUFeatures

@MainActor
struct HomeScoresTests {
    @Test func eachScoreOpensTheCorrectHomeDestination() {
        let router = AppRouter()
        router.openHomeScore(.gpa)
        router.openHomeScore(.gpa)
        #expect(router.homePath == [.grades])
        #expect(router.homeScoreSource == .grades)
        router.setPath([], for: .home)
        #expect(router.homeScoreSource == nil)
        router.openRoute(.grades)
        #expect(router.homeScoreSource == nil)
        router.popToRoot()
        router.openHomeScore(.conduct)
        #expect(router.homePath == [.disciplineResults])
        #expect(router.homeScoreSource == .disciplineResults)
        #expect(router.personalPath.isEmpty)
        router.resetAll()
        #expect(router.homeScoreSource == nil)
    }

    @Test func cumulativeGPAAndCreditsAreIndependent() {
        let overview = AcademicOverview(cumulativeGPA4: 2.25, cumulativeGPA10: 6.43, cumulativeCredits: 12,
                                        registeredCredits: 20, debtCredits: 0, requiredCredits: 128, academicRank: "")
        let transcript = AcademicTranscript(overview: overview, semesters: [])
        let card = ScoreReadout.gpa(transcript, language: .vi)
        #expect(card.value == 2.25)
        #expect(card.detail == "12/128 tín chỉ · 9%")
        #expect(card.caption == "Hệ 10: 6.43")
        #expect(ScoreReadout.gpa(transcript, language: .en, stale: true).stale)
    }

    @Test func missingScoresAreNotZeros() {
        let empty = AcademicOverview(cumulativeGPA4: 0, cumulativeGPA10: 0, cumulativeCredits: 0,
                                     registeredCredits: 0, debtCredits: 0, requiredCredits: 132, academicRank: "")
        #expect(ScoreReadout.gpa(.init(overview: empty, semesters: []), language: .vi).value == nil)
        #expect(ScoreReadout.conduct(nil, language: .vi).detail == "Đang tải…")
        #expect(ScoreReadout.conduct([], language: .en).detail == "No scores yet")
        #expect(ScoreReadout.gpa(nil, language: .vi, failed: true).detail == "Chưa tải được")
        let zero = DisciplineResultItem(semesterName: "HK1", conductScore: 0, totalScore: 0)
        #expect(ScoreReadout.conduct([zero], language: .vi).value == 0)
    }

    @Test func conductMatchesLatestTotalAndAppealEligibility() {
        let recent = DisciplineResultItem(semesterName: "HK2", conductScore: 38, academicScore: 5,
                                          totalScore: 43, rankCode: "YEU", appealWindowOpen: true, canSubmitAppeal: true)
        let previous = DisciplineResultItem(semesterName: "HK1", conductScore: 77, totalScore: 88)
        let card = ScoreReadout.conduct([recent, previous], language: .vi)
        #expect(card.value == 43)
        #expect(card.detail == "Yếu")
        #expect(card.caption == "Đang mở phúc khảo")
        #expect(ScoreReadout.conduct([previous, recent], language: .en).caption == "HK1")
        let stale = ScoreReadout.conduct([recent], language: .vi, failed: true)
        #expect(stale.stale && stale.caption == "HK2")
    }

    @Test func homeAndDetailShareResultsAndFailedRefreshRetainsScores() async throws {
        let transport = ResultsTransport()
        let feed = DisciplineResultsFeed(endpoints: DisciplineEndpoints(
            client: HTTPClient(transport: transport), cookieProvider: { _ in "test" }
        ))
        async let first = feed.load()
        async let second = feed.load()
        let (a, b) = try await (first, second)
        #expect(a.first?.totalScore == 77)
        #expect(a == b)
        #expect(await transport.calls == 1)
        let store = DisciplineStore(feed: feed)
        #expect(store.latestResult == a.first)
        await store.load()
        #expect(store.latestResult == a.first)
        #expect(await transport.calls == 1)
        await transport.fail()
        _ = try? await feed.load(force: true)
        #expect(feed.failed)
        #expect(feed.recentResults == nil)
        #expect(feed.results == a)
        #expect(await transport.calls == 2)
    }
}

private actor ResultsTransport: HTTPTransport {
    private(set) var calls = 0
    private var offline = false
    func fail() { offline = true }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard request.url.path.hasSuffix("/conduct/me/results") else {
            return HTTPResponse(statusCode: 200, body: Data("[]".utf8))
        }
        calls += 1
        if offline { throw URLError(.notConnectedToInternet) }
        return HTTPResponse(statusCode: 200, body: Data(#"[{"semesterName":"HK2","totalScore":77}]"#.utf8))
    }
}
