import Foundation
import Observation
import os
import VAUCore
import VAUStorage

@Observable
public final class NewsStore {
    public enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "NewsStore"
    )

    private let repository: any StudentDataRepository
    private let preferences: UserPreferencesStore?
    private let platformBridge: (any PlatformBridge)?
    public let pageSize: Int

    public private(set) var loadState: LoadState = .idle
    public private(set) var categories: [NewsCategory] = NewsCategory.allStandard
    public private(set) var selectedCategoryID: String?
    public var searchQuery: String = ""
    public private(set) var articles: [NewsArticleSummary] = []
    public private(set) var currentPage: Int = 1
    public private(set) var totalPages: Int = 1
    public private(set) var totalItems: Int = 0
    public private(set) var isLoadingMore: Bool = false
    public private(set) var isStale: Bool = false
    public private(set) var cachedAt: Date?

    public private(set) var readArticleIDs: Set<String> = []
    public private(set) var articleDetailsByID: [String: CacheEnvelope<NewsArticleDetail>] = [:]
    public private(set) var isLoadingDetail: Bool = false
    public private(set) var detailErrorMessage: String?

    public private(set) var scheduledReminders: [LocalStudyReminder] = []
    public private(set) var remindersEnabled: Bool = true
    public private(set) var reminderLeadMinutes: Int = 30
    public private(set) var isLoadingReminders: Bool = false

    private var searchDebounceTask: Task<Void, Never>?

    public init(
        repository: any StudentDataRepository,
        preferences: UserPreferencesStore? = nil,
        platformBridge: (any PlatformBridge)? = nil,
        pageSize: Int = 10
    ) {
        self.repository = repository
        self.preferences = preferences
        self.platformBridge = platformBridge
        self.pageSize = max(1, pageSize)
    }

    public var hasNextPage: Bool {
        currentPage < totalPages
    }

    public var unreadCount: Int {
        articles.reduce(into: 0) { count, article in
            if !readArticleIDs.contains(article.id) {
                count += 1
            }
        }
    }

    public func isRead(_ articleID: String) -> Bool {
        readArticleIDs.contains(articleID)
    }

    public func detailEnvelope(for articleID: String) -> CacheEnvelope<NewsArticleDetail>? {
        articleDetailsByID[articleID]
    }

    public func loadInitial(forceRefresh: Bool = false) async {
        if !forceRefresh, !articles.isEmpty {
            await syncPreferencesSnapshot()
            return
        }

        await syncPreferencesSnapshot()

        if let fetchedCategories = try? await repository.fetchNewsCategories(),
           !fetchedCategories.isEmpty
        {
            categories = fetchedCategories
        }

        await reloadFeed()
    }

    public func selectCategory(_ categoryID: String?) async {
        let normalized = categoryID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = (normalized?.isEmpty == false) ? normalized : nil
        guard selectedCategoryID != target || articles.isEmpty else { return }
        selectedCategoryID = target
        await reloadFeed()
    }

    public func updateSearchQuery(_ query: String, debounceNanoseconds: UInt64 = 280_000_000) {
        searchQuery = query
        searchDebounceTask?.cancel()
        searchDebounceTask = Task { [weak self] in
            if debounceNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: debounceNanoseconds)
            }
            guard !Task.isCancelled, let self else { return }
            await self.reloadFeed()
        }
    }

    public func submitSearchNow() async {
        searchDebounceTask?.cancel()
        await reloadFeed()
    }

    public func reloadFeed() async {
        if articles.isEmpty {
            loadState = .loading
        }

        let trimmedSearch = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let queryParam = trimmedSearch.isEmpty ? nil : trimmedSearch

        do {
            let envelope = try await repository.fetchNewsPage(
                pageNumber: 1,
                pageSize: pageSize,
                categoryID: selectedCategoryID,
                search: queryParam
            )
            articles = envelope.value.items
            currentPage = envelope.value.pageNumber
            totalPages = envelope.value.totalPages
            totalItems = envelope.value.totalItems
            isStale = envelope.isStale
            cachedAt = envelope.cachedAt
            loadState = .loaded
        } catch {
            Self.logger.error(
                "Failed to load news feed: \(error.localizedDescription, privacy: .public)"
            )
            if articles.isEmpty {
                loadState = .failed(error.localizedDescription)
            }
        }
    }

    public func loadNextPage() async {
        guard !isLoadingMore, hasNextPage else { return }

        isLoadingMore = true
        defer { isLoadingMore = false }

        let nextPage = currentPage + 1
        let trimmedSearch = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let queryParam = trimmedSearch.isEmpty ? nil : trimmedSearch

        do {
            let envelope = try await repository.fetchNewsPage(
                pageNumber: nextPage,
                pageSize: pageSize,
                categoryID: selectedCategoryID,
                search: queryParam
            )
            let existingIDs = Set(articles.map(\.id))
            let newItems = envelope.value.items.filter { !existingIDs.contains($0.id) }
            articles.append(contentsOf: newItems)
            currentPage = envelope.value.pageNumber
            totalPages = envelope.value.totalPages
            totalItems = envelope.value.totalItems
            isStale = envelope.isStale
            cachedAt = envelope.cachedAt
        } catch {
            Self.logger.warning(
                "Failed to load news page \(nextPage, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    @discardableResult
    public func loadDetail(articleID: String, forceRefresh: Bool = false) async -> NewsArticleDetail? {
        let trimmedID = articleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else { return nil }

        await markRead(trimmedID)

        if !forceRefresh, let cached = articleDetailsByID[trimmedID] {
            detailErrorMessage = nil
            return cached.value
        }

        isLoadingDetail = true
        detailErrorMessage = nil
        defer { isLoadingDetail = false }

        do {
            let envelope = try await repository.fetchNewsDetail(articleID: trimmedID)
            articleDetailsByID[trimmedID] = envelope
            return envelope.value
        } catch {
            Self.logger.error(
                "Failed to load news detail \(trimmedID, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
            detailErrorMessage = error.localizedDescription
            return articleDetailsByID[trimmedID]?.value
        }
    }

    public func markRead(_ articleID: String) async {
        let trimmed = articleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        readArticleIDs.insert(trimmed)
        await preferences?.markNewsAsRead(trimmed)
    }

    public func markAllLoadedAsRead() async {
        let ids = articles.map(\.id)
        guard !ids.isEmpty else { return }
        for id in ids {
            readArticleIDs.insert(id)
        }
        await preferences?.markAllNewsAsRead(ids)
    }

    public func loadReminders() async {
        isLoadingReminders = true
        defer { isLoadingReminders = false }

        await syncPreferencesSnapshot()

        if let platformBridge {
            let items = await platformBridge.listScheduledStudyReminders()
            scheduledReminders = items.sorted { $0.triggerDate < $1.triggerDate }
        } else {
            scheduledReminders = []
        }
    }

    public func toggleRemindersEnabled(_ enabled: Bool) async {
        remindersEnabled = enabled
        await preferences?.setStudyReminders(enabled: enabled, leadMinutes: reminderLeadMinutes)

        guard let platformBridge else {
            if !enabled {
                scheduledReminders = []
            }
            return
        }

        if !enabled {
            await platformBridge.cancelAllStudyReminders()
            scheduledReminders = []
        } else {
            let items = await platformBridge.listScheduledStudyReminders()
            scheduledReminders = items.sorted { $0.triggerDate < $1.triggerDate }
        }
    }

    public func updateReminderLeadMinutes(_ minutes: Int) async {
        let normalized = UserPreferencesSnapshot.normalizedLeadMinutes(minutes)
        reminderLeadMinutes = normalized
        await preferences?.setStudyReminders(enabled: remindersEnabled, leadMinutes: normalized)
    }

    private func syncPreferencesSnapshot() async {
        guard let preferences else { return }
        let snapshot = await preferences.loadSnapshot()
        readArticleIDs.formUnion(snapshot.readNewsIDs)
        remindersEnabled = snapshot.studyRemindersEnabled
        reminderLeadMinutes = snapshot.reminderLeadMinutes
    }
}
