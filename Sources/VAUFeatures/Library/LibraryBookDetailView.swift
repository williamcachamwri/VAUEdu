import SwiftUI
import VAUCore
import VAUDesignSystem

public struct LibraryBookCoverView: View {
    public enum Size {
        case compact
        case standard
        case hero

        var dimensions: CGSize {
            switch self {
            case .compact: CGSize(width: 58, height: 82)
            case .standard: CGSize(width: 74, height: 104)
            case .hero: CGSize(width: 152, height: 214)
            }
        }

        var cornerRadius: CGFloat {
            switch self {
            case .compact: VAURadius.compact
            case .standard: VAURadius.control
            case .hero: VAURadius.card
            }
        }
    }

    @Environment(\.vauPalette) private var palette
    private let book: LibraryBook
    private let size: Size

    public init(book: LibraryBook, size: Size = .standard) {
        self.book = book
        self.size = size
    }

    public var body: some View {
        let dims = size.dimensions
        let shape = RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)

        ZStack {
            if let coverURL = book.coverURL {
                AsyncImage(url: coverURL) { phase in
                    switch phase {
                    case let .success(image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        monographPlaceholder
                    }
                }
            } else {
                monographPlaceholder
            }
        }
        .frame(width: dims.width, height: dims.height)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline)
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

            VAUCrestMark()
                .fill(accentColor.opacity(palette.isDark ? 0.14 : 0.10))
                .frame(width: size == .hero ? 56 : 26, height: size == .hero ? 56 : 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(size == .hero ? 14 : 6)

            VStack(alignment: .leading, spacing: size == .hero ? 8 : 3) {
                if let year = book.publicationYear {
                    Text("\(year)")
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
    private let pdfContent: (Data, Binding<Int>, ReaderTheme) -> PDFContent

    @State private var bookmarkHapticTick = 0
    @State private var copyHapticTick = 0
    @State private var copiedNotice: String?

    public init(
        store: LibraryStore,
        book: LibraryBook,
        language: AppLanguage = .vi,
        onCopyText: ((String) async -> Void)? = nil,
        @ViewBuilder pdfContent: @escaping (Data, Binding<Int>, ReaderTheme) -> PDFContent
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
        let ctaTitle: String = if let progress, progress.currentPage > 1 {
            L10n.string(
                "library.resume_book",
                language: language,
                arguments: ["page": "\(progress.currentPage)"]
            )
        } else {
            L10n.string("library.read_book", language: language)
        }

        return HStack(spacing: VAUSpacing.sm) {
            Button {
                Task {
                    await store.openReader(for: book)
                }
            } label: {
                HStack(spacing: VAUSpacing.xs) {
                    if store.isOpeningReader {
                        ProgressView()
                            .tint(Color.white)
                            .controlSize(.small)
                    } else {
                        Image(systemName: "book.pages")
                            .font(VAUType.subheadline.weight(.semibold))
                    }
                    Text(ctaTitle)
                        .vauTextStyle(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.80)
                        .allowsTightening(true)
                }
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(
                    book.hasPDF ? palette.accentBlue : palette.tertiaryInk,
                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                )
            }
            .buttonStyle(.obsidianPressable)
            .disabled(!book.hasPDF || store.isOpeningReader)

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

    private var metadataCard: some View {
        let rows: [(label: String, value: String, monospaced: Bool, copyable: Bool)] = [
            book.author.map { (L10n.string("library.author", language: language), $0, false, false) },
            book.publisher.map { (L10n.string("library.publisher", language: language), $0, false, false) },
            book.publicationYear.map { (L10n.string("library.year", language: language), "\($0)", true, false) },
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
        self.init(store: store, book: book, language: language, onCopyText: onCopyText) { data, pageBinding, theme in
            LibraryReaderFallbackView(
                pdfData: data,
                currentPage: pageBinding,
                totalPages: book.pageCount ?? 1,
                theme: theme,
                bookTitle: book.title
            )
        }
    }
}
