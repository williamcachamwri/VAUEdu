import SwiftUI
import VAUCore
import VAUDesignSystem

public struct LibraryReaderFallbackView: View {
    private let pdfData: Data
    @Binding private var currentPage: Int
    private let totalPages: Int
    private let theme: ReaderTheme
    private let bookTitle: String

    public init(
        pdfData: Data,
        currentPage: Binding<Int>,
        totalPages: Int,
        theme: ReaderTheme,
        bookTitle: String
    ) {
        self.pdfData = pdfData
        self._currentPage = currentPage
        self.totalPages = max(1, totalPages)
        self.theme = theme
        self.bookTitle = bookTitle
    }

    public var body: some View {
        let style = ReaderThemeAppearance(theme: theme)
        VStack(spacing: VAUSpacing.md) {
            Spacer()

            VStack(spacing: VAUSpacing.sm) {
                Image(systemName: "doc.richtext")
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(style.secondaryInk)
                    .accessibilityHidden(true)

                Text(bookTitle)
                    .vauTextStyle(.headline)
                    .foregroundStyle(style.primaryInk)
                    .multilineTextAlignment(.center)

                Text("\(currentPage) / \(totalPages)")
                    .vauTextStyle(.metricCompact)
                    .foregroundStyle(style.secondaryInk)

                Text(ByteCountFormatter.string(fromByteCount: Int64(pdfData.count), countStyle: .file))
                    .vauTextStyle(.code)
                    .foregroundStyle(style.secondaryInk)
            }
            .padding(VAUSpacing.xl)
            .frame(maxWidth: 340)
            .background(style.pageSurface, in: RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous)
                    .strokeBorder(style.border, lineWidth: VAURadius.hairline)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(style.canvas)
    }
}

public struct LibraryReaderChromeView<PDFContent: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Bindable private var store: LibraryStore
    private let reader: ActiveLibraryReader
    private let language: AppLanguage
    private let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent

    @State private var currentPage: Int
    @State private var resolvedTotalPages: Int
    @State private var scrubbingPage: Int?
    @State private var searchController = LibraryPDFSearchController()
    @State private var isFocusMode = false
    @State private var showsTOCSheet = false
    @State private var showsJumpSheet = false
    @State private var showsSearchSheet = false
    @State private var jumpPageInput = ""
    @State private var jumpValidationError: String?
    @AppStorage("VAU.library.turnPages") private var turnPages = true
    @State private var themeHapticTick = 0
    @State private var pageHapticTick = 0

    public init(
        store: LibraryStore,
        reader: ActiveLibraryReader,
        language: AppLanguage = .vi,
        @ViewBuilder pdfContent: @escaping (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent
    ) {
        self.store = store
        self.reader = reader
        self.language = language
        self.pdfContent = pdfContent
        self._currentPage = State(initialValue: reader.currentPage)
        self._resolvedTotalPages = State(initialValue: max(1, reader.totalPages))
    }

    public var body: some View {
        let appearance = ReaderThemeAppearance(theme: store.readerTheme)
        let totalPages = max(1, resolvedTotalPages, store.activeReader?.totalPages ?? reader.totalPages)
        let displayedPage = scrubbingPage ?? currentPage

        let readerContext = LibraryPDFReaderContext(
            bookID: reader.book.id,
            fileURL: reader.pdfFileURL,
            data: reader.pdfData,
            searchController: searchController
        ) { actualPages, outlineTOC in
            if actualPages > 0 {
                resolvedTotalPages = actualPages
            }
            store.applyDocumentMetadata(
                bookID: reader.book.id,
                pageCount: actualPages,
                outlineTOC: outlineTOC
            )
        }

        ZStack {
            appearance.canvas
                .ignoresSafeArea()

            pdfContent(readerContext, $currentPage, store.readerTheme)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                        isFocusMode.toggle()
                    }
                }

            VStack(spacing: 0) {
                if !isFocusMode {
                    topChromeBar
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                Spacer(minLength: 0)

                if let scrubbingPage {
                    Text(
                        L10n.string(
                            "library.reading_position",
                            language: language,
                            arguments: ["page": "\(scrubbingPage)", "total": "\(totalPages)"]
                        )
                    )
                    .vauTextStyle(.metricCompact)
                    .foregroundStyle(palette.primaryInk)
                    .padding(.horizontal, VAUSpacing.md)
                    .padding(.vertical, VAUSpacing.xs)
                    .vauFloatingGlass(in: Capsule())
                    .padding(.bottom, VAUSpacing.xs)
                    .transition(.opacity)
                }

                if !isFocusMode {
                    bottomChromeBar(displayedPage: displayedPage, totalPages: totalPages)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.vertical, VAUSpacing.sm)
        }
        .vauSensoryFeedback(trigger: themeHapticTick, style: .selection)
        .vauSensoryFeedback(trigger: pageHapticTick, style: .selection)
        .onChange(of: currentPage) { _, newPage in
            store.recordScrollPage(newPage, totalPages: totalPages)
        }
        .onDisappear {
            searchController.clear()
            Task {
                await store.closeReader()
            }
        }
        .sheet(isPresented: $showsTOCSheet) {
            tocSheetView(totalPages: totalPages)
        }
        .sheet(isPresented: $showsJumpSheet) {
            jumpToPageSheet(totalPages: totalPages)
        }
        .sheet(isPresented: $showsSearchSheet) {
            inBookSearchSheet(totalPages: totalPages)
        }
    }

    private var topChromeBar: some View {
        VAUFloatingGlassGroup(spacing: VAUSpacing.xs) {
            HStack(spacing: VAUSpacing.xs) {
                Button {
                    Task {
                        await store.closeReader()
                        dismiss()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(VAUType.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryInk)
                        .frame(width: 40, height: 40)
                        .vauFloatingGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(L10n.string("common.close", language: language))

                Text(reader.book.title)
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .padding(.horizontal, VAUSpacing.sm)
                    .frame(height: 40)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .vauFloatingGlass(in: Capsule())

                if searchController.isAvailable {
                    Button {
                        showsSearchSheet = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(VAUType.subheadline)
                            .foregroundStyle(palette.primaryInk)
                            .frame(width: 40, height: 40)
                            .vauFloatingGlass(in: Circle(), interactive: true)
                    }
                    .buttonStyle(.obsidianPressable)
                    .accessibilityLabel(language == .en ? "Search in book" : "Tìm trong sách")
                }

                themeSwitcherMenu

                Button {
                    withAnimation(VAUAnimation.reduced(VAUAnimation.snappy, reduceMotion: reduceMotion)) {
                        isFocusMode = true
                    }
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(VAUType.footnoteMedium)
                        .foregroundStyle(palette.primaryInk)
                        .frame(width: 40, height: 40)
                        .vauFloatingGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(L10n.string("library.focus_mode", language: language))
            }
        }
    }

    private var themeSwitcherMenu: some View {
        Menu {
            #if os(iOS)
            if !reduceMotion {
                Picker(language == .vi ? "Cách đọc" : "Reading mode", selection: $turnPages) {
                    Label(language == .vi ? "Lật trang" : "Page curl", systemImage: "book").tag(true)
                    Label(language == .vi ? "Cuộn dọc" : "Vertical scroll", systemImage: "arrow.up.and.down").tag(false)
                }
                Divider()
            }
            #endif
            ForEach(ReaderTheme.allCases, id: \.self) { theme in
                Button {
                    themeHapticTick += 1
                    Task {
                        await store.setReaderTheme(theme)
                    }
                } label: {
                    Label(themeTitle(theme), systemImage: store.readerTheme == theme ? "checkmark" : themeSymbol(theme))
                }
            }
        } label: {
            Image(systemName: themeSymbol(store.readerTheme))
                .font(VAUType.subheadline)
                .foregroundStyle(palette.primaryInk)
                .frame(width: 40, height: 40)
                .vauFloatingGlass(in: Circle(), interactive: true)
        }
        .accessibilityLabel(themeTitle(store.readerTheme))
    }

    private func bottomChromeBar(displayedPage: Int, totalPages: Int) -> some View {
        let fraction = totalPages > 1
            ? Double(displayedPage - 1) / Double(totalPages - 1)
            : (totalPages > 0 ? Double(displayedPage) / Double(totalPages) : 0)
        let positionLabel = L10n.string(
            "library.reading_position",
            language: language,
            arguments: ["page": "\(displayedPage)", "total": "\(totalPages)"]
        )

        return VAUFloatingGlassGroup(spacing: VAUSpacing.xs) {
            HStack(spacing: VAUSpacing.xs) {
                Button {
                    showsTOCSheet = true
                } label: {
                    Image(systemName: "list.bullet.indent")
                        .font(VAUType.subheadline)
                        .foregroundStyle(palette.primaryInk)
                        .frame(width: 42, height: 42)
                        .vauFloatingGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.obsidianPressable)
                .accessibilityLabel(L10n.string("library.toc", language: language))

                HStack(spacing: VAUSpacing.xs) {
                    Button {
                        guard currentPage > 1 else { return }
                        pageHapticTick += 1
                        currentPage -= 1
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(VAUType.footnoteMedium)
                            .foregroundStyle(currentPage > 1 ? palette.primaryInk : palette.tertiaryInk)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(currentPage <= 1)

                    VStack(spacing: 4) {
                        Button {
                            jumpPageInput = "\(currentPage)"
                            jumpValidationError = nil
                            showsJumpSheet = true
                        } label: {
                            Text(positionLabel)
                                .vauTextStyle(.metricCompact)
                                .foregroundStyle(palette.primaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .allowsTightening(true)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)

                        GeometryReader { proxy in
                            let width = max(1, proxy.size.width)
                            let clampedFraction = min(max(fraction, 0), 1)
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(palette.hairline)
                                    .frame(height: scrubbingPage == nil ? 3 : 5)
                                Capsule()
                                    .fill(palette.accentBlue)
                                    .frame(
                                        width: max(8, width * clampedFraction),
                                        height: scrubbingPage == nil ? 3 : 5
                                    )
                            }
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 2)
                                    .onChanged { value in
                                        guard totalPages > 1 else { return }
                                        let ratio = min(max(value.location.x / width, 0), 1)
                                        let next = 1 + Int((ratio * Double(totalPages - 1)).rounded())
                                        if scrubbingPage != next {
                                            scrubbingPage = next
                                        }
                                    }
                                    .onEnded { _ in
                                        if let target = scrubbingPage {
                                            pageHapticTick += 1
                                            currentPage = target
                                        }
                                        scrubbingPage = nil
                                    }
                            )
                        }
                        .frame(height: 14)
                    }
                    .frame(maxWidth: .infinity)

                    Button {
                        guard currentPage < totalPages else { return }
                        pageHapticTick += 1
                        currentPage += 1
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(VAUType.footnoteMedium)
                            .foregroundStyle(currentPage < totalPages ? palette.primaryInk : palette.tertiaryInk)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.obsidianPressable)
                    .disabled(currentPage >= totalPages)
                }
                .padding(.horizontal, VAUSpacing.sm)
                .frame(height: 44)
                .vauFloatingGlass(in: Capsule(), interactive: true)
            }
        }
    }

    private func tocSheetView(totalPages: Int) -> some View {
        let activeTOC = store.activeReader?.tocItems ?? reader.tocItems
        let flatItems = flattenTOC(activeTOC)
        return NavigationStack {
            ScrollView {
                if flatItems.isEmpty {
                    VAUEmptyStateView(
                        systemImage: "list.bullet.rectangle",
                        title: L10n.string("library.no_toc", language: language)
                    )
                } else {
                    ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                        VStack(spacing: 0) {
                            ForEach(Array(flatItems.enumerated()), id: \.element.id) { index, item in
                                if index > 0 {
                                    ObsidianDivider(inset: VAUSpacing.md)
                                }
                                Button {
                                    let clamped = min(max(1, item.pageNumber), totalPages)
                                    pageHapticTick += 1
                                    currentPage = clamped
                                    showsTOCSheet = false
                                } label: {
                                    HStack(spacing: VAUSpacing.sm) {
                                        Text(item.title)
                                            .vauTextStyle(item.level == 0 ? .bodyMedium : .callout)
                                            .foregroundStyle(palette.primaryInk)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .padding(.leading, CGFloat(min(item.level, 3)) * VAUSpacing.md)

                                        Spacer(minLength: VAUSpacing.xs)

                                        Text("\(item.pageNumber)")
                                            .vauTextStyle(.code)
                                            .foregroundStyle(
                                                item.pageNumber == currentPage
                                                    ? palette.accentBlue
                                                    : palette.secondaryInk
                                            )
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                    .padding(.horizontal, VAUSpacing.md)
                                    .padding(.vertical, VAUSpacing.sm)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(VAUSpacing.md)
                }
            }
            .background(palette.canvas)
            .navigationTitle(L10n.string("library.toc", language: language))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) {
                        showsTOCSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func jumpToPageSheet(totalPages: Int) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: VAUSpacing.md) {
                ObsidianCard {
                    VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                        Text(L10n.string("library.go_to_page", language: language))
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)

                        Text("1 - \(totalPages)")
                            .vauTextStyle(.code)
                            .foregroundStyle(palette.secondaryInk)

                        TextField("1 - \(totalPages)", text: $jumpPageInput)
                            .vauTextStyle(.metricLarge)
                            .foregroundStyle(palette.primaryInk)
                            .padding(.horizontal, VAUSpacing.sm)
                            .padding(.vertical, VAUSpacing.sm)
                            .background(
                                palette.elevatedSurface,
                                in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                                    .strokeBorder(
                                        jumpValidationError == nil ? palette.hairline : palette.danger,
                                        lineWidth: VAURadius.hairline
                                    )
                            }
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                            .onSubmit {
                                commitJump(totalPages: totalPages)
                            }

                        if let jumpValidationError {
                            Text(jumpValidationError)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.danger)
                        }
                    }
                }

                Button {
                    commitJump(totalPages: totalPages)
                } label: {
                    Text(L10n.string("common.confirm", language: language))
                        .vauTextStyle(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, VAUSpacing.sm)
                        .background(
                            palette.accentBlue,
                            in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                        )
                }
                .buttonStyle(.obsidianPressable)

                Spacer(minLength: 0)
            }
            .padding(VAUSpacing.md)
            .background(palette.canvas)
            .navigationTitle(L10n.string("library.go_to_page", language: language))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.cancel", language: language)) {
                        showsJumpSheet = false
                    }
                }
            }
        }
        .presentationDetents([.height(290)])
        .presentationDragIndicator(.visible)
    }

    private func inBookSearchSheet(totalPages: Int) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: VAUSpacing.xs) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(palette.secondaryInk)
                    TextField(
                        language == .en ? "Search text in \(totalPages) pages..." : "Tìm nội dung trong \(totalPages) trang...",
                        text: Binding(
                            get: { searchController.query },
                            set: { searchController.performSearch($0) }
                        )
                    )
                    .vauTextStyle(.callout)
                    .foregroundStyle(palette.primaryInk)
                    .autocorrectionDisabled()

                    if searchController.isSearching {
                        ProgressView()
                            .controlSize(.small)
                    } else if !searchController.query.isEmpty {
                        Button {
                            searchController.clear()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(palette.tertiaryInk)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, VAUSpacing.sm)
                .padding(.vertical, VAUSpacing.xs)
                .background(
                    palette.elevatedSurface,
                    in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)
                )
                .padding(.horizontal, VAUSpacing.md)
                .padding(.vertical, VAUSpacing.sm)

                ScrollView {
                    if searchController.query.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 {
                        VAUEmptyStateView(
                            systemImage: "text.magnifyingglass",
                            title: language == .en ? "Search inside book" : "Tìm kiếm trong sách",
                            message: language == .en
                                ? "Enter at least 2 characters to jump straight to matching pages."
                                : "Nhập ít nhất 2 ký tự để nhảy thẳng tới trang chứa nội dung."
                        )
                    } else if !searchController.isSearching && searchController.matches.isEmpty {
                        VAUEmptyStateView(
                            systemImage: "doc.text.magnifyingglass",
                            title: L10n.string("common.no_data", language: language)
                        )
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(searchController.matches.enumerated()), id: \.element.id) { index, match in
                                if index > 0 {
                                    ObsidianDivider(inset: VAUSpacing.md)
                                }
                                Button {
                                    pageHapticTick += 1
                                    currentPage = min(max(1, match.pageNumber), totalPages)
                                    searchController.selectMatch(match)
                                    showsSearchSheet = false
                                } label: {
                                    HStack(alignment: .top, spacing: VAUSpacing.sm) {
                                        Text(match.snippet)
                                            .vauTextStyle(.callout)
                                            .foregroundStyle(palette.primaryInk)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                            .frame(maxWidth: .infinity, alignment: .leading)

                                        Text("\(match.pageNumber)")
                                            .vauTextStyle(.code)
                                            .foregroundStyle(palette.accentBlue)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                    .padding(.horizontal, VAUSpacing.md)
                                    .padding(.vertical, VAUSpacing.sm)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .background(
                            palette.surface,
                            in: RoundedRectangle(cornerRadius: VAURadius.card, style: .continuous)
                        )
                        .padding(.horizontal, VAUSpacing.md)
                        .padding(.bottom, VAUSpacing.md)
                    }
                }
            }
            .background(palette.canvas)
            .navigationTitle(language == .en ? "Search in Book" : "Tìm trong sách")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close", language: language)) {
                        showsSearchSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func commitJump(totalPages: Int) {
        let trimmed = jumpPageInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let target = Int(trimmed), (1...totalPages).contains(target) else {
            jumpValidationError = language == .en
                ? "Enter a page between 1 and \(totalPages)."
                : "Nhập số trang từ 1 đến \(totalPages)."
            return
        }
        jumpValidationError = nil
        pageHapticTick += 1
        currentPage = target
        showsJumpSheet = false
    }

    private func flattenTOC(_ items: [LibraryTOCItem]) -> [LibraryTOCItem] {
        var result: [LibraryTOCItem] = []
        for item in items {
            result.append(item)
            if !item.children.isEmpty {
                result.append(contentsOf: flattenTOC(item.children))
            }
        }
        return result
    }

    private func themeTitle(_ theme: ReaderTheme) -> String {
        switch theme {
        case .light: L10n.string("library.theme_light", language: language)
        case .paper: L10n.string("library.theme_paper", language: language)
        case .obsidianDark: L10n.string("library.theme_obsidian", language: language)
        }
    }

    private func themeSymbol(_ theme: ReaderTheme) -> String {
        switch theme {
        case .light: "sun.max"
        case .paper: "doc.plaintext"
        case .obsidianDark: "moon"
        }
    }
}

extension LibraryReaderChromeView where PDFContent == LibraryReaderFallbackView {
    public init(
        store: LibraryStore,
        reader: ActiveLibraryReader,
        language: AppLanguage = .vi
    ) {
        self.init(store: store, reader: reader, language: language) { context, pageBinding, theme in
            LibraryReaderFallbackView(
                pdfData: context.data,
                currentPage: pageBinding,
                totalPages: reader.totalPages,
                theme: theme,
                bookTitle: reader.book.title
            )
        }
    }
}

private struct ReaderThemeAppearance {
    let canvas: Color
    let pageSurface: Color
    let primaryInk: Color
    let secondaryInk: Color
    let border: Color

    init(theme: ReaderTheme) {
        switch theme {
        case .light:
            self.canvas = VAUSRGB(hex: 0xF6F7F9).color
            self.pageSurface = VAUSRGB(hex: 0xFFFFFF).color
            self.primaryInk = VAUSRGB(hex: 0x102544).color
            self.secondaryInk = VAUSRGB(hex: 0x5B677A).color
            self.border = VAUSRGB(hex: 0x102544, alpha: 0.09).color
        case .paper:
            self.canvas = VAUSRGB(hex: 0xF5EFE1).color
            self.pageSurface = VAUSRGB(hex: 0xFAF6EB).color
            self.primaryInk = VAUSRGB(hex: 0x2B241A).color
            self.secondaryInk = VAUSRGB(hex: 0x6E6250).color
            self.border = VAUSRGB(hex: 0x2B241A, alpha: 0.12).color
        case .obsidianDark:
            self.canvas = VAUSRGB(hex: 0x0B0D10).color
            self.pageSurface = VAUSRGB(hex: 0x13161B).color
            self.primaryInk = VAUSRGB(hex: 0xF3F5F8).color
            self.secondaryInk = VAUSRGB(hex: 0x8F98A6).color
            self.border = VAUSRGB(hex: 0xFFFFFF, alpha: 0.08).color
        }
    }
}
