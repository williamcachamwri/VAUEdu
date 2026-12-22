import SwiftUI
import VAUCore
import VAUDesignSystem

public struct LibraryBookCoverView: View {
    public enum Size {
        case compact
        case standard
        case hero
        case shelf

        var dimensions: CGSize {
            switch self {
            case .compact: CGSize(width: 58, height: 82)
            case .standard: CGSize(width: 74, height: 104)
            case .shelf: CGSize(width: 120, height: 170)
            case .hero: CGSize(width: 152, height: 214)
            }
        }

        var cornerRadius: CGFloat { dimensions.width * 0.035 }

        var maxPixelSize: Int {
            switch self {
            case .compact: 220
            case .standard: 280
            case .shelf: 360
            case .hero: 560
            }
        }
    }

    @Environment(\.vauPalette) private var palette
    private let book: LibraryBook
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var lean: CGFloat = 0
    private let size: Size

    @State private var loadedImage: VAUPlatformCoverImage?

    public init(book: LibraryBook, size: Size = .standard) {
        self.book = book
        self.size = size
        if let coverURL = book.coverURL {
            self._loadedImage = State(
                initialValue: BookCoverImageCache.shared.cachedImage(
                    for: coverURL,
                    maxPixelSize: size.maxPixelSize
                )
            )
        } else {
            self._loadedImage = State(initialValue: nil)
        }
    }

    public var body: some View {
        let dims = size.dimensions
        let shape = RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
        let activeImage = loadedImage ?? book.coverURL.flatMap {
            BookCoverImageCache.shared.cachedImage(for: $0, maxPixelSize: size.maxPixelSize)
        }

        ZStack {
            if let activeImage {
                Image(vauPlatformCoverImage: activeImage)
                    .resizable()
                    .scaledToFill()
            } else {
                monographPlaceholder
            }
        }
        .frame(width: dims.width, height: dims.height)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
        }
        .overlay(alignment: .leading) {
            LinearGradient(stops: [
                .init(color: .black.opacity(0.42), location: 0),
                .init(color: .white.opacity(0.27), location: 0.22),
                .init(color: .black.opacity(0.26), location: 0.56),
                .init(color: .white.opacity(0.12), location: 0.69),
                .init(color: .clear, location: 1)
            ], startPoint: .leading, endPoint: .trailing)
            .frame(width: dims.width * 0.105)
        }
        .clipShape(shape)
        .background {
            let depth = dims.width * 0.052
            ZStack {
                shape.fill(spineAccentColor(for: book.id)).offset(x: depth + 1, y: depth * 0.6 + 1)
                ForEach(1...5, id: \.self) { layer in
                    let shift = CGFloat(6 - layer) * depth / 5
                    shape.fill(Color(white: layer.isMultiple(of: 2) ? 0.78 : 0.96))
                        .offset(x: shift, y: shift * 0.6)
                }
            }.padding(.vertical, 1)
        }
        .compositingGroup()
        .rotation3DEffect(.degrees(reduceMotion ? 0 : -13 + lean), axis: (0, 1, 0), perspective: 0.42)
        .shadow(color: .black.opacity(0.21), radius: dims.width * 0.055, x: 3, y: 5)
        .offset(x: -dims.width * 0.025)
        .padding(.bottom, dims.width * 0.035)
        .simultaneousGesture(DragGesture(minimumDistance: 8).updating($lean) { value, angle, transaction in
            transaction.animation = .interactiveSpring()
            angle = min(20, max(-22, value.translation.width * 0.28))
        }, including: size == .hero && !reduceMotion ? .all : .subviews)
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: lean)
        .task(id: book.coverURL) {
            guard let coverURL = book.coverURL else {
                loadedImage = nil
                return
            }
            if let hit = BookCoverImageCache.shared.cachedImage(for: coverURL, maxPixelSize: size.maxPixelSize) {
                loadedImage = hit
                return
            }
            let fetched = await BookCoverImageCache.shared.image(for: coverURL, maxPixelSize: size.maxPixelSize)
            if !Task.isCancelled {
                loadedImage = fetched
            }
        }
    }

    private var monographPlaceholder: some View {
        let spineWidth: CGFloat = size == .hero ? 10 : 6
        let accentColor = spineAccentColor(for: book.id)

        return ZStack(alignment: .leading) {
            palette.elevatedSurface

            Rectangle()
                .fill(accentColor.opacity(palette.isDark ? 0.34 : 0.24))
                .frame(width: spineWidth)

            VAUSchoolLogo(height: size == .hero ? 22 : 12)
                .opacity(palette.isDark ? 0.22 : 0.18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(size == .hero ? 14 : 6)

            VStack(alignment: .leading, spacing: size == .hero ? 8 : 3) {
                if let year = book.publicationYear {
                    Text(String(year))
                        .font(.system(size: size == .hero ? 13 : 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(accentColor)
                }

                Text(book.title)
                    .font(.system(size: size == .hero ? 15 : 10, weight: .semibold))
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(size == .hero ? 5 : 3)
                    .multilineTextAlignment(.leading)

                if size == .hero, let author = book.author, !author.isEmpty {
                    Spacer(minLength: 4)
                    Text(author)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(2)
                }
            }
            .padding(.leading, spineWidth + (size == .hero ? 12 : 6))
            .padding(.trailing, size == .hero ? 12 : 6)
            .padding(.vertical, size == .hero ? 14 : 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func spineAccentColor(for bookID: String) -> Color {
        let hash = bookID.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        return abs(hash) % 2 == 0 ? palette.accentCopper : palette.accentBlue
    }
}

public struct LibraryBookDetailView<PDFContent: View>: View {
    @Environment(\.vauPalette) private var palette

    @Bindable private var store: LibraryStore
    private let book: LibraryBook
    private let language: AppLanguage
    private let onCopyText: ((String) async -> Void)?
    private let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent

    @State private var bookmarkHapticTick = 0
    @State private var copyHapticTick = 0
    @State private var copiedNotice: String?

    public init(
        store: LibraryStore,
        book: LibraryBook,
        language: AppLanguage = .vi,
        onCopyText: ((String) async -> Void)? = nil,
        @ViewBuilder pdfContent: @escaping (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent
    ) {
        self.store = store
        self.book = book
        self.language = language
        self.onCopyText = onCopyText
        self.pdfContent = pdfContent
    }

    public var body: some View {
        let progress = store.progress(for: book.id)
        let isSaved = store.isBookSaved(book.id)

        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.lg) {
                heroSection(progress: progress, isSaved: isSaved)
                actionRow(progress: progress, isSaved: isSaved)

                if let errorMessage = store.readerErrorMessage {
                    errorBanner(errorMessage)
                }

                if !book.hasPDF {
                    ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control, elevated: true) {
                        HStack(spacing: VAUSpacing.xs) {
                            Image(systemName: "books.vertical")
                                .font(VAUType.subheadline)
                                .foregroundStyle(palette.warning)
                            Text(L10n.string("library.no_pdf", language: language))
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                        }
                    }
                }

                metadataCard

                if let description = book.description, !description.isEmpty {
                    ObsidianCard {
                        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                            Text(language == .en ? "Overview" : "Giới thiệu ấn phẩm")
                                .vauTextStyle(.headline)
                                .foregroundStyle(palette.primaryInk)

                            Text(description)
                                .vauTextStyle(.callout)
                                .foregroundStyle(palette.secondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(language == .en ? "Book Detail" : "Chi tiết sách")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .vauSensoryFeedback(trigger: bookmarkHapticTick, style: .selection)
        .vauSensoryFeedback(trigger: copyHapticTick, style: .lightImpact)
        .task(id: book.id) {
            store.warmLibrarySession()
            await store.checkCachedStatus(for: book.id)
        }
        .overlay(alignment: .bottom) {
            if let copiedNotice {
                StatusPill(copiedNotice, tone: .success, systemImage: "checkmark")
                    .padding(.bottom, VAUSpacing.lg)
                    .transition(.opacity)
            }
        }
        #if os(iOS)
        .fullScreenCover(item: $store.activeReader) { activeReader in
            LibraryReaderChromeView(
                store: store,
                reader: activeReader,
                language: language,
                pdfContent: pdfContent
            )
        }
        #else
        .sheet(item: $store.activeReader) { activeReader in
            LibraryReaderChromeView(
                store: store,
                reader: activeReader,
                language: language,
                pdfContent: pdfContent
            )
            .frame(minWidth: 720, minHeight: 560)
        }
        #endif
    }

    private func heroSection(progress: ReadingProgress?, isSaved: Bool) -> some View {
        ObsidianCard(padding: VAUSpacing.lg) {
            VStack(spacing: VAUSpacing.md) {
                LibraryBookCoverView(book: book, size: .hero)

                VStack(spacing: VAUSpacing.xs) {
                    Text(book.title)
                        .vauTextStyle(.title)
                        .foregroundStyle(palette.primaryInk)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    if let author = book.author, !author.isEmpty {
                        Text(author)
                            .vauTextStyle(.subheadline)
                            .foregroundStyle(palette.secondaryInk)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: VAUSpacing.xs) {
                    if book.hasPDF {
                        StatusPill("PDF", tone: .blue, systemImage: "doc.text", compact: true)
                    } else {
                        StatusPill(
                            language == .en ? "Print only" : "Bản in",
                            tone: .neutral,
                            systemImage: "book.closed",
                            compact: true
                        )
                    }

                    if let pages = book.pageCount, pages > 0 {
                        StatusPill(
                            language == .en ? "\(pages) pages" : "\(pages) trang",
                            tone: .neutral,
                            compact: true
                        )
                    }

                    if isSaved {
                        StatusPill(
                            language == .en ? "Saved" : "Đã lưu",
                            tone: .copper,
                            systemImage: "bookmark.fill",
                            compact: true
                        )
                    }

                    if store.isBookCachedOffline(book.id) {
                        StatusPill(
                            language == .en ? "Ready" : "Mở nhanh",
                            tone: .success,
                            systemImage: "bolt.fill",
                            compact: true
                        )
                    }
                }

                if let progress, progress.totalPages > 0 {
                    VStack(spacing: VAUSpacing.xxs) {
                        HStack {
                            Text(
                                L10n.string(
                                    "library.reading_position",
                                    language: language,
                                    arguments: [
                                        "page": "\(progress.currentPage)",
                                        "total": "\(progress.totalPages)",
                                    ]
                                )
                            )
                            .vauTextStyle(.timestamp)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)

                            Spacer(minLength: VAUSpacing.xs)

                            Text("\(Int((progress.progressFraction * 100).rounded()))%")
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.accentBlue)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(palette.elevatedSurface)
                                Capsule()
                                    .fill(palette.accentBlue)
                                    .frame(width: max(6, proxy.size.width * progress.progressFraction))
                            }
                        }
                        .frame(height: 4)
                    }
                    .padding(.top, VAUSpacing.xxs)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func actionRow(progress: ReadingProgress?, isSaved: Bool) -> some View {
        let isOpeningThisBook = store.isOpeningReader && store.openingBookID == book.id
        let downloadProgress = isOpeningThisBook ? store.downloadProgress : nil

        let ctaTitle: String = if isOpeningThisBook {
            downloadStatusText(downloadProgress)
        } else if let progress, progress.currentPage > 1 {
            L10n.string(
                "library.resume_book",
                language: language,
                arguments: ["page": "\(progress.currentPage)"]
            )
        } else {
            L10n.string("library.read_book", language: language)
        }

        let buttonShape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)

        return HStack(spacing: VAUSpacing.sm) {
            Button {
                Task {
                    await store.openReader(for: book)
                }
            } label: {
                HStack(spacing: VAUSpacing.xs) {
                    if isOpeningThisBook {
                        ProgressView()
                            .tint(palette.onAccent)
                            .controlSize(.small)
                    } else {
                        Image(systemName: store.isBookCachedOffline(book.id) ? "bolt.fill" : "book.pages")
                            .font(VAUType.subheadline.weight(.semibold))
                    }
                    Text(ctaTitle)
                        .vauTextStyle(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                        .allowsTightening(true)
                }
                .foregroundStyle(palette.onAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .padding(.horizontal, VAUSpacing.xs)
                .background {
                    ZStack(alignment: .leading) {
                        buttonShape.fill(
                            book.hasPDF ? palette.accentBlue : palette.tertiaryInk
                        )
                        if let fraction = downloadProgress?.fraction, fraction > 0 {
                            GeometryReader { proxy in
                                Rectangle()
                                    .fill(Color.white.opacity(0.18))
                                    .frame(width: proxy.size.width * fraction)
                                    .animation(.linear(duration: 0.12), value: fraction)
                            }
                            .clipShape(buttonShape)
                        }
                    }
                }
            }
            .buttonStyle(.obsidianPressable)
            .disabled(!book.hasPDF || store.isOpeningReader)

            if isOpeningThisBook {
                Button {
                    store.cancelOpeningReader()
                } label: {
                    let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                    Image(systemName: "xmark")
                        .font(VAUType.headline)
                        .foregroundStyle(palette.primaryInk)
                        .frame(width: 50, height: 48)
                        .background(palette.surface, in: shape)
                        .overlay {
                            shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
                        }
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(L10n.string("common.cancel", language: language))
            } else {
                Button {
                    bookmarkHapticTick += 1
                    Task {
                        await store.toggleSave(book)
                    }
                } label: {
                    let shape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                    Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                        .font(VAUType.headline)
                        .foregroundStyle(isSaved ? palette.accentCopper : palette.primaryInk)
                        .frame(width: 50, height: 48)
                        .background(isSaved ? palette.subtleCopperFill : palette.surface, in: shape)
                        .overlay {
                            shape.strokeBorder(
                                isSaved ? palette.accentCopper.opacity(0.32) : palette.hairline,
                                lineWidth: VAURadius.hairline
                            )
                        }
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(
                    L10n.string(isSaved ? "library.remove_saved" : "library.save_book", language: language)
                )
            }
        }
    }

    private func downloadStatusText(_ progress: LibraryDownloadProgress?) -> String {
        guard let progress, progress.bytesReceived > 0 else {
            return language == .en ? "Connecting..." : "Đang kết nối..."
        }
        let receivedText = ByteCountFormatter.string(fromByteCount: progress.bytesReceived, countStyle: .file)
        if let fraction = progress.fraction, let expected = progress.expectedBytes {
            let pct = Int((fraction * 100).rounded())
            let totalText = ByteCountFormatter.string(fromByteCount: expected, countStyle: .file)
            return language == .en
                ? "\(pct)% · \(receivedText) / \(totalText)"
                : "Đang tải \(pct)% · \(receivedText) / \(totalText)"
        }
        return language == .en
            ? "Loading \(receivedText)"
            : "Đang tải \(receivedText)"
    }

    private var metadataCard: some View {
        let rows: [(label: String, value: String, monospaced: Bool, copyable: Bool)] = [
            book.author.map { (L10n.string("library.author", language: language), $0, false, false) },
            book.publisher.map { (L10n.string("library.publisher", language: language), $0, false, false) },
            book.publicationYear.map { (L10n.string("library.year", language: language), String($0), true, false) },
            book.isbn.map { (L10n.string("library.isbn", language: language), $0, true, true) },
            book.location.map { (L10n.string("library.location", language: language), $0, false, false) },
        ].compactMap { $0 }

        return ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 {
                        ObsidianDivider(inset: VAUSpacing.md)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.sm) {
                        Text(row.label)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .fixedSize(horizontal: true, vertical: false)

                        Spacer(minLength: VAUSpacing.sm)

                        if row.copyable, let onCopyText {
                            Button {
                                copyHapticTick += 1
                                Task {
                                    await onCopyText(row.value)
                                    copiedNotice = L10n.string("common.copied", language: language)
                                    try? await Task.sleep(for: .seconds(1.6))
                                    copiedNotice = nil
                                }
                            } label: {
                                HStack(spacing: VAUSpacing.xxs) {
                                    Text(row.value)
                                        .vauTextStyle(row.monospaced ? .code : .subheadline)
                                        .foregroundStyle(palette.primaryInk)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.accentBlue)
                                }
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(row.value)
                                .vauTextStyle(row.monospaced ? .code : .subheadline)
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.trailing)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, VAUSpacing.md)
                    .padding(.vertical, VAUSpacing.sm)
                }
            }
        }
    }

    private func errorBanner(_ rawMessage: String) -> some View {
        let resolved = rawMessage == "library.no_pdf"
            ? L10n.string("library.no_pdf", language: language)
            : rawMessage
        return ObsidianCard(
            padding: VAUSpacing.sm,
            cornerRadius: VAURadius.control,
            elevated: true,
            borderColor: palette.danger.opacity(0.32)
        ) {
            HStack(spacing: VAUSpacing.xs) {
                Image(systemName: "exclamationmark.triangle")
                    .font(VAUType.subheadline)
                    .foregroundStyle(palette.danger)
                Text(resolved)
                    .vauTextStyle(.footnote)
                    .foregroundStyle(palette.primaryInk)
            }
        }
    }
}

extension LibraryBookDetailView where PDFContent == LibraryReaderFallbackView {
    public init(
        store: LibraryStore,
        book: LibraryBook,
        language: AppLanguage = .vi,
        onCopyText: ((String) async -> Void)? = nil
    ) {
        self.init(store: store, book: book, language: language, onCopyText: onCopyText) { context, pageBinding, theme in
            LibraryReaderFallbackView(
                pdfData: context.data,
                currentPage: pageBinding,
                totalPages: book.pageCount ?? 1,
                theme: theme,
                bookTitle: book.title
            )
        }
    }
}
