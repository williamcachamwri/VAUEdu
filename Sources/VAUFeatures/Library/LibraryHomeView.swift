import SwiftUI
import VAUCore
import VAUDesignSystem

public struct LibraryHomeView<PDFContent: View>: View {
    @Environment(\.vauPalette) private var palette

    @Bindable private var store: LibraryStore
    private let language: AppLanguage
    private let onSelectBook: ((LibraryBook) -> Void)?
    private let onCopyText: ((String) async -> Void)?
    private let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent

    @State private var searchDebounceTask: Task<Void, Never>?
    @State private var tabHapticTick = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("VAU.library.coverGrid") private var coverGrid = true

    public init(
        store: LibraryStore,
        language: AppLanguage = .vi,
        onSelectBook: ((LibraryBook) -> Void)? = nil,
        onCopyText: ((String) async -> Void)? = nil,
        @ViewBuilder pdfContent: @escaping (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent
    ) {
        self.store = store
        self.language = language
        self.onSelectBook = onSelectBook
        self.onCopyText = onCopyText
        self.pdfContent = pdfContent
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.lg) {
                FlightHeading(L10n.string("library.title", language: language), symbol: "books.vertical")
                Picker(L10n.string("library.title", language: language), selection: $store.selectedTab) {
                    ForEach(LibraryShelfTab.allCases, id: \.self) { tab in
                        Text(L10n.string(tab == .discover ? "library.discover" : "library.my_shelf", language: language))
                            .tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: store.selectedTab) { _, _ in
                    tabHapticTick += 1
                }

                if store.isStale, let cachedAt = store.cachedAt {
                    StaleDataBanner(
                        cachedAt: cachedAt,
                        message: L10n.string("common.stale_data_title", language: language),
                        refreshTitle: L10n.string("common.refresh", language: language)
                    ) {
                        Task { await store.refresh() }
                    }
                }

                if !store.continueReading.isEmpty && store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    continueReadingRail
                }

                switch store.selectedTab {
                case .discover:
                    discoverContent
                case .myShelf:
                    myShelfContent
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .searchable(
            text: $store.searchQuery,
            prompt: Text(L10n.string("library.search_hint", language: language))
        )
        .onSubmit(of: .search) {
            searchDebounceTask?.cancel()
            Task { await store.search(store.searchQuery) }
        }
        .onChange(of: store.searchQuery) { _, nextQuery in
            searchDebounceTask?.cancel()
            let trimmed = nextQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            store.applyInstantLocalFilter(for: trimmed)
            if trimmed.isEmpty {
                Task { await store.search("") }
                return
            }
            searchDebounceTask = Task {
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled else { return }
                await store.search(trimmed)
            }
        }
        .refreshable {
            await store.refresh()
        }
        .task {
            store.warmLibrarySession()
            await store.loadInitial()
        }
        .vauSensoryFeedback(trigger: tabHapticTick, style: .selection)
        .navigationDestination(for: LibraryBook.self) { book in
            LibraryBookDetailView(
                store: store,
                book: book,
                language: language,
                onCopyText: onCopyText,
                pdfContent: pdfContent
            )
        }
    }

    private var continueReadingRail: some View {
        let reduceMotion = self.reduceMotion
        return VStack(alignment: .leading, spacing: VAUSpacing.sm) {
            SectionHeader(L10n.string("library.continue_reading", language: language))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: VAUSpacing.sm) {
                    ForEach(store.continueReading.prefix(6)) { progress in
                        bookLink(for: progress.book) {
                            continueReadingCard(progress)
                        }
                        .scrollTransition(.interactive, axis: .horizontal) { view, phase in
                            view.scaleEffect(reduceMotion ? 1 : 1 - abs(phase.value) * 0.05)
                                .rotation3DEffect(.degrees(reduceMotion ? 0 : phase.value * -10), axis: (0, 1, 0))
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, 6)
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private func continueReadingCard(_ progress: ReadingProgress) -> some View {
        ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.card) {
            HStack(spacing: VAUSpacing.sm) {
                LibraryBookCoverView(book: progress.book, size: .standard)

                VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                    Text(progress.book.title)
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    if let author = progress.book.author, !author.isEmpty {
                        Text(author)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    Spacer(minLength: 4)

                    Text(
                        L10n.string(
                            "library.reading_position",
                            language: language,
                            arguments: [
                                "page": "\(progress.currentPage)",
                                "total": "\(max(1, progress.totalPages))",
                            ]
                        )
                    )
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(palette.accentBlue)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                    ProgressView(value: progress.progressFraction).tint(palette.accentBlue)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(width: 278)
    }

    @ViewBuilder
    private var discoverContent: some View {
        switch store.catalogState {
        case .idle where store.books.isEmpty, .loading where store.books.isEmpty:
            VStack(spacing: VAUSpacing.sm) {
                ForEach(0..<4, id: \.self) { _ in
                    ObsidianCard {
                        HStack(spacing: VAUSpacing.sm) {
                            VAUSkeletonBlock(width: 74, height: 104, cornerRadius: VAURadius.control)
                            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                VAUSkeletonBlock(height: 18)
                                VAUSkeletonBlock(width: 140, height: 14)
                                VAUSkeletonBlock(width: 96, height: 13)
                            }
                        }
                    }
                }
            }

        case let .failed(message) where store.books.isEmpty:
            VAUErrorRetryView(
                title: L10n.string("common.error", language: language),
                message: message,
                retryTitle: L10n.string("common.retry", language: language)
            ) {
                Task { await store.refresh() }
            }

        default:
            if store.books.isEmpty {
                VAUEmptyStateView(
                    systemImage: "books.vertical",
                    title: L10n.string("common.no_data", language: language),
                    message: store.searchQuery.isEmpty
                        ? nil
                        : L10n.string("library.search_hint", language: language)
                )
            } else {
                LazyVStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    HStack(spacing: VAUSpacing.xs) {
                        SectionHeader(
                            L10n.string("library.discover", language: language),
                            subtitle: store.totalCount > 0 ? "\(store.totalCount)" : nil
                        )
                        if !textSize.isAccessibilitySize {
                            Button {
                                withAnimation(reduceMotion ? nil : .snappy) { coverGrid.toggle() }
                                tabHapticTick += 1
                            } label: {
                                Image(systemName: coverGrid ? "list.bullet" : "square.grid.2x2")
                                    .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                                    .frame(width: 28, height: 32)
                            }
                            .buttonStyle(.glass)
                            .accessibilityLabel(coverGrid ? (language == .vi ? "Danh sách" : "List") :
                                                            (language == .vi ? "Kệ sách" : "Bookshelf"))
                        }
                        if store.isSearching {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }

                    let grid = coverGrid && !textSize.isAccessibilitySize
                    LazyVGrid(columns: grid ? [GridItem(.adaptive(minimum: 126), spacing: 16)] : [GridItem(.flexible())],
                              alignment: .center, spacing: grid ? 24 : 10) {
                        ForEach(Array(store.books.enumerated()), id: \.element.id) { index, book in
                            bookLink(for: book) {
                                if grid { shelfBook(book) } else { catalogRow(for: book) }
                            }
                            .onAppear {
                                prefetchUpcomingCovers(from: index)
                                if index >= store.books.count - 5 {
                                    Task { await store.loadNextPage() }
                                }
                            }
                        }
                    }
                    .padding(.top, 6)

                    if store.isLoadingMore {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .padding(.vertical, VAUSpacing.sm)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var myShelfContent: some View {
        let saved = store.filteredSavedBooks
        if saved.isEmpty {
            VAUEmptyStateView(
                systemImage: "bookmark",
                title: L10n.string("library.saved_books", language: language),
                message: language == .en
                    ? "Save books from Discover to build your personal study shelf."
                    : "Lưu giáo trình từ mục Khám phá để truy cập nhanh trong tủ sách cá nhân.",
                actionTitle: L10n.string("library.discover", language: language)
            ) {
                store.selectedTab = .discover
            }
        } else {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.sm) {
                SectionHeader(
                    L10n.string("library.saved_books", language: language),
                    subtitle: "\(saved.count)"
                )

                ForEach(saved) { book in
                    bookLink(for: book) {
                        catalogRow(for: book)
                    }
                }
            }
        }
    }

    private func prefetchUpcomingCovers(from index: Int) {
        let start = index + 1
        let end = min(store.books.count, index + 9)
        guard start < end else { return }
        let urls = store.books[start..<end].compactMap(\.coverURL)
        guard !urls.isEmpty else { return }
        BookCoverImageCache.shared.prefetch(urls: urls, maxPixelSize: 280)
    }

    private func shelfBook(_ book: LibraryBook) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            LibraryBookCoverView(book: book, size: .shelf)
                .shadow(color: .black.opacity(0.16), radius: 6, x: 2, y: 5)
                .overlay(alignment: .topTrailing) {
                    if store.isBookSaved(book.id) {
                        Image(systemName: "bookmark.fill").font(.title2)
                            .foregroundStyle(.orange).shadow(radius: 2).offset(x: -8, y: -3)
                    }
                }
                .padding(.bottom, 5)
            Text(book.title).font(.subheadline.weight(.semibold)).foregroundStyle(palette.primaryInk)
                .multilineTextAlignment(.leading).lineLimit(2, reservesSpace: true)
            if let progress = store.progress(for: book.id), progress.totalPages > 0 {
                ProgressView(value: progress.progressFraction).tint(palette.accentBlue)
                    .frame(height: 16)
            } else {
                Text(book.author ?? book.publicationYear.map(String.init) ?? "")
                    .font(.caption).foregroundStyle(palette.secondaryInk).lineLimit(1).frame(minHeight: 16)
            }
        }
        .frame(width: 122, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func catalogRow(for book: LibraryBook) -> some View {
        let progress = store.progress(for: book.id)
        let saved = store.isBookSaved(book.id)

        return ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.card) {
            HStack(alignment: .top, spacing: VAUSpacing.sm) {
                LibraryBookCoverView(book: book, size: .standard)

                VStack(alignment: .leading, spacing: VAUSpacing.xxs) {
                    HStack(alignment: .top, spacing: VAUSpacing.xs) {
                        Text(book.title)
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(2)
                            .truncationMode(.tail)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if saved {
                            Image(systemName: "bookmark.fill")
                                .font(VAUType.footnote)
                                .foregroundStyle(palette.accentCopper)
                                .accessibilityHidden(true)
                        }
                    }

                    if let author = book.author, !author.isEmpty {
                        Text(author)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    HStack(spacing: VAUSpacing.xs) {
                        if let year = book.publicationYear {
                            Text(String(year))
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.tertiaryInk)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        if let isbn = book.isbn, !isbn.isEmpty {
                            Text(isbn)
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.tertiaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .truncationMode(.tail)
                        }
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: VAUSpacing.xs) {
                        if book.hasPDF {
                            StatusPill("PDF", tone: .blue, compact: true)
                        }
                        if let progress, progress.totalPages > 0 {
                            StatusPill(
                                "\(progress.currentPage)/\(progress.totalPages)",
                                tone: .copper,
                                compact: true
                            )
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func bookLink<Label: View>(
        for book: LibraryBook,
        @ViewBuilder label: () -> Label
    ) -> some View {
        if let onSelectBook {
            Button {
                onSelectBook(book)
            } label: {
                label()
            }
            .buttonStyle(.obsidianPressable)
        } else {
            NavigationLink(value: book) {
                label()
            }
            .buttonStyle(.obsidianPressable)
        }
    }
}

extension LibraryHomeView where PDFContent == LibraryReaderFallbackView {
    public init(
        store: LibraryStore,
        language: AppLanguage = .vi,
        onSelectBook: ((LibraryBook) -> Void)? = nil,
        onCopyText: ((String) async -> Void)? = nil
    ) {
        self.init(
            store: store,
            language: language,
            onSelectBook: onSelectBook,
            onCopyText: onCopyText
        ) { context, pageBinding, theme in
            LibraryReaderFallbackView(
                pdfData: context.data,
                currentPage: pageBinding,
                totalPages: store.activeReader?.totalPages ?? 1,
                theme: theme,
                bookTitle: store.activeReader?.book.title ?? ""
            )
        }
    }
}
