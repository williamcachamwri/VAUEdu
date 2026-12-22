import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUStorage

public struct NewsFeedView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: NewsStore
    private let language: AppLanguage
    private let platformBridge: (any PlatformBridge)?
    private let onOpenURL: ((URL) -> Void)?
    private let onSelectNewsID: ((String) -> Void)?

    @State private var hasAppeared = false
    @State private var categoryPulse = 0

    public init(
        repository: any StudentDataRepository,
        language: AppLanguage = .vi,
        preferences: UserPreferencesStore? = nil,
        platformBridge: (any PlatformBridge)? = nil,
        onOpenURL: ((URL) -> Void)? = nil,
        onSelectNewsID: ((String) -> Void)? = nil
    ) {
        self._store = State(
            initialValue: NewsStore(
                repository: repository,
                preferences: preferences,
                platformBridge: platformBridge
            )
        )
        self.language = language
        self.platformBridge = platformBridge
        self.onOpenURL = onOpenURL
        self.onSelectNewsID = onSelectNewsID
    }

    public init(
        store: NewsStore,
        language: AppLanguage = .vi,
        platformBridge: (any PlatformBridge)? = nil,
        onOpenURL: ((URL) -> Void)? = nil,
        onSelectNewsID: ((String) -> Void)? = nil
    ) {
        self._store = State(initialValue: store)
        self.language = language
        self.platformBridge = platformBridge
        self.onOpenURL = onOpenURL
        self.onSelectNewsID = onSelectNewsID
    }

    public var body: some View {
        let searchBinding = Binding<String>(
            get: { store.searchQuery },
            set: { store.updateSearchQuery($0) }
        )

        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                categoryFilterBar

                if store.isStale, let cachedAt = store.cachedAt {
                    StaleDataBanner(
                        cachedAt: cachedAt,
                        message: L10n.string("common.stale_data_title", language: language),
                        refreshTitle: L10n.string("common.refresh", language: language)
                    ) {
                        Task { await store.reloadFeed() }
                    }
                }

                feedContent
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L10n.string("news.title", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .searchable(
            text: searchBinding,
            prompt: L10n.string("news.search_hint", language: language)
        )
        .onSubmit(of: .search) {
            Task { await store.submitSearchNow() }
        }
        .refreshable {
            await store.reloadFeed()
        }
        .vauSensoryFeedback(trigger: categoryPulse, style: .selection)
        .task {
            await store.loadInitial()
            hasAppeared = true
        }
    }

    private var categoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: VAUSpacing.xs) {
                categoryChip(
                    title: L10n.string("common.all", language: language),
                    isSelected: store.selectedCategoryID == nil
                ) {
                    selectCategory(nil)
                }

                ForEach(store.categories) { category in
                    let localized = L10n.string(category.localizationKey, language: language)
                    let title = localized == category.localizationKey
                        ? category.fallbackTitle
                        : localized
                    categoryChip(
                        title: title,
                        isSelected: store.selectedCategoryID == category.id
                    ) {
                        selectCategory(category.id)
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .animation(
            VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion),
            value: store.selectedCategoryID
        )
    }

    private func categoryChip(
        title: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .vauTextStyle(.footnoteMedium)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .allowsTightening(true)
                .foregroundStyle(isSelected ? palette.accentBlue : palette.secondaryInk)
                .padding(.horizontal, VAUSpacing.sm)
                .padding(.vertical, VAUSpacing.xs)
                .background(
                    isSelected ? palette.subtleBlueFill : palette.surface,
                    in: Capsule()
                )
                .overlay {
                    Capsule()
                        .strokeBorder(
                            isSelected
                                ? palette.accentBlue.opacity(palette.isDark ? 0.38 : 0.30)
                                : palette.hairline,
                            lineWidth: VAURadius.hairline
                        )
                }
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.obsidianPressable)
    }

    @ViewBuilder
    private var feedContent: some View {
        if !store.articles.isEmpty {
            ForEach(Array(store.articles.enumerated()), id: \.element.id) { index, article in
                articleRowLink(article)
                    .vauEntrance(visible: hasAppeared, index: min(index, 6))
            }

            if store.hasNextPage {
                loadMoreFooter
                    .onAppear {
                        Task { await store.loadNextPage() }
                    }
            }
        } else if case .loading = store.loadState {
            loadingSkeleton
        } else if case let .failed(message) = store.loadState {
            VAUErrorRetryView(
                title: L10n.string("common.error", language: language),
                message: message,
                retryTitle: L10n.string("common.retry", language: language)
            ) {
                Task { await store.reloadFeed() }
            }
        } else {
            VAUEmptyStateView(
                systemImage: "newspaper",
                title: L10n.string("common.no_data", language: language),
                actionTitle: store.selectedCategoryID != nil || !store.searchQuery.isEmpty
                    ? L10n.string("common.all", language: language)
                    : nil
            ) {
                store.searchQuery = ""
                Task { await store.selectCategory(nil) }
            }
        }
    }

    @ViewBuilder
    private func articleRowLink(_ article: NewsArticleSummary) -> some View {
        let isUnread = !store.isRead(article.id)
        if let onSelectNewsID {
            Button {
                Task { await store.markRead(article.id) }
                onSelectNewsID(article.id)
            } label: {
                NewsArticleRowCard(
                    article: article,
                    isUnread: isUnread,
                    language: language
                )
            }
            .buttonStyle(.obsidianPressable)
        } else {
            NavigationLink {
                NewsDetailView(
                    articleID: article.id,
                    store: store,
                    language: language,
                    platformBridge: platformBridge,
                    onOpenURL: onOpenURL,
                    onSelectNewsID: onSelectNewsID
                )
            } label: {
                NewsArticleRowCard(
                    article: article,
                    isUnread: isUnread,
                    language: language
                )
            }
            .buttonStyle(.obsidianPressable)
        }
    }

    private var loadMoreFooter: some View {
        HStack {
            Spacer()
            if store.isLoadingMore {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button {
                    Task { await store.loadNextPage() }
                } label: {
                    Text(language == .en ? "Load More" : "Tải thêm")
                        .vauTextStyle(.footnoteMedium)
                        .lineLimit(1)
                        .foregroundStyle(palette.accentBlue)
                        .padding(.horizontal, VAUSpacing.md)
                        .padding(.vertical, VAUSpacing.xs)
                        .background(palette.subtleBlueFill, in: Capsule())
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.obsidianPressable)
            }
            Spacer()
        }
        .padding(.vertical, VAUSpacing.xs)
    }

    private var loadingSkeleton: some View {
        VStack(spacing: VAUSpacing.sm) {
            ForEach(0..<4, id: \.self) { _ in
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        VAUSkeletonBlock(width: 100, height: 18, cornerRadius: VAURadius.pill)
                        VAUSkeletonBlock(height: 18)
                        VAUSkeletonBlock(width: 200, height: 14)
                    }
                }
            }
        }
    }

    private func selectCategory(_ categoryID: String?) {
        categoryPulse += 1
        Task {
            await store.selectCategory(categoryID)
        }
    }
}

struct NewsArticleRowCard: View {
    @Environment(\.vauPalette) private var palette

    let article: NewsArticleSummary
    let isUnread: Bool
    let language: AppLanguage

    var body: some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                HStack(spacing: VAUSpacing.xs) {
                    if isUnread {
                        Circle()
                            .fill(palette.accentBlue)
                            .frame(width: 7, height: 7)
                            .accessibilityLabel(language == .en ? "Unread" : "Chưa đọc")
                    }

                    if article.isPinned {
                        StatusPill(
                            language == .en ? "Pinned" : "Ghim",
                            tone: .copper,
                            systemImage: "pin.fill",
                            compact: true
                        )
                    }

                    if let category = article.categoryName, !category.isEmpty {
                        StatusPill(category, tone: .blue, compact: true)
                    }

                    Spacer(minLength: VAUSpacing.xs)

                    Text(article.publishedAt.formatted(date: .abbreviated, time: .omitted))
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(palette.tertiaryInk)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Text(article.title)
                    .vauTextStyle(isUnread ? .headline : .bodyMedium)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                if let excerpt = article.excerpt, !excerpt.isEmpty {
                    Text(excerpt)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
