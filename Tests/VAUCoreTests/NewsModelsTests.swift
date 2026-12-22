import Foundation
import Testing
import VAUCore

@Suite("NewsModels")
struct NewsModelsTests {
    @Test func standardNewsCategoriesCoverAllTenVerifiedDomains() {
        let categories = NewsCategory.allStandard
        #expect(categories.count == 10)
        #expect(Set(categories.map(\.id)).count == 10)
        #expect(Set(categories.map(\.localizationKey)).count == 10)
        #expect(categories.contains { $0.localizationKey == "news.cat_thong_bao" })
        #expect(categories.contains { $0.localizationKey == "news.cat_hoc_bong" })
        #expect(categories.contains { $0.localizationKey == "news.cat_tuyen_sinh" })
    }

    @Test func newsPageTracksPaginationAndReminderSupportsStandardLeads() {
        let page1 = NewsPage(items: [], pageNumber: 1, pageSize: 10, totalItems: 25, totalPages: 3)
        let page3 = NewsPage(items: [], pageNumber: 3, pageSize: 10, totalItems: 25, totalPages: 3)

        #expect(page1.hasNextPage)
        #expect(!page3.hasNextPage)
        #expect(LocalStudyReminder.supportedLeadMinutes == [15, 30, 60])
    }
}
