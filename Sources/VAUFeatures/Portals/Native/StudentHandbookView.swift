import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking
import VAUStorage

/// 100% Native Student Handbook reader powered by PDFKit + offline LRU disk cache (zero WebView).
public struct StudentHandbookView<PDFContent: View>: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let endpoints: NativePortalEndpoints
    private let language: AppLanguage
    private let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent

    @State private var fileURL: URL?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var currentPage = 1
    @State private var totalPages = 4
    @State private var theme: ReaderTheme = .obsidianDark
    @State private var searchController = LibraryPDFSearchController()
    @State private var showsSearchSheet = false
    @State private var hapticTick = 0

    public init(
        environment: AppEnvironment,
        language: AppLanguage = .vi,
        @ViewBuilder pdfContent: @escaping (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent
    ) {
        self.endpoints = NativePortalEndpoints(environment: environment)
        self.language = language
        self.pdfContent = pdfContent
    }

    public var body: some View {
        ZStack {
            palette.canvas.ignoresSafeArea()

            if let fileURL {
                let context = LibraryPDFReaderContext(
                    bookID: NativePortalEndpoints.handbookCacheKey,
                    fileURL: fileURL,
                    data: Data(),
                    searchController: searchController
                ) { pages, _ in
                    if pages > 0 {
                        totalPages = pages
                    }
                }

                pdfContent(context, $currentPage, theme)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isLoading {
                VStack(spacing: VAUSpacing.sm) {
                    ProgressView()
                    Text(language == .en ? "Loading Student Handbook..." : "Đang tải Sổ tay sinh viên...")
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }
            } else if let errorMessage {
                VAUErrorRetryView(
                    title: L10n.string("common.error", language: language),
                    message: errorMessage,
                    retryTitle: L10n.string("common.retry", language: language)
                ) {
                    Task { await loadHandbook() }
                }
                .padding(VAUSpacing.md)
            }
        }
        .overlay(alignment: .bottom) {
            if fileURL != nil {
                bottomPillBar
                    .padding(.horizontal, VAUSpacing.md)
                    .padding(.bottom, VAUSpacing.sm)
            }
        }
        .navigationTitle(language == .en ? "Student Handbook" : "Sổ tay sinh viên")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                if searchController.isAvailable {
                    Button {
                        showsSearchSheet = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                }

                Menu {
                    ForEach(ReaderTheme.allCases, id: \.self) { option in
                        Button {
                            hapticTick += 1
                            theme = option
                        } label: {
                            Label(themeLabel(option), systemImage: theme == option ? "checkmark" : themeSymbol(option))
                        }
                    }
                } label: {
                    Image(systemName: themeSymbol(theme))
                }
            }
        }
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
        .task {
            if fileURL == nil {
                await loadHandbook()
            }
        }
        .sheet(isPresented: $showsSearchSheet) {
            searchSheet
        }
    }

    private var bottomPillBar: some View {
        let fraction = totalPages > 1 ? Double(currentPage - 1) / Double(totalPages - 1) : 1.0
        return HStack(spacing: VAUSpacing.xs) {
            Button {
                guard currentPage > 1 else { return }
                hapticTick += 1
                currentPage -= 1
            } label: {
                Image(systemName: "chevron.left")
                    .font(VAUType.footnoteMedium)
                    .foregroundStyle(currentPage > 1 ? palette.primaryInk : palette.tertiaryInk)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.obsidianPressable)
            .disabled(currentPage <= 1)

            VStack(spacing: 4) {
                Text("\(language == .en ? "Page" : "Trang") \(currentPage) / \(totalPages)")
                    .vauTextStyle(.metricCompact)
                    .foregroundStyle(palette.primaryInk)
                    .contentTransition(.numericText(value: Double(currentPage)))

                GeometryReader { proxy in
                    let width = max(1, proxy.size.width)
                    ZStack(alignment: .leading) {
                        Capsule().fill(palette.hairline).frame(height: 3)
                        Capsule()
                            .fill(palette.accentBlue)
                            .frame(width: max(8, width * fraction), height: 3)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { value in
                                guard totalPages > 1 else { return }
                                let ratio = min(max(value.location.x / width, 0), 1)
                                currentPage = 1 + Int((ratio * Double(totalPages - 1)).rounded())
                            }
                    )
                }
                .frame(height: 12)
            }
            .frame(maxWidth: .infinity)

            Button {
                guard currentPage < totalPages else { return }
                hapticTick += 1
                currentPage += 1
            } label: {
                Image(systemName: "chevron.right")
                    .font(VAUType.footnoteMedium)
                    .foregroundStyle(currentPage < totalPages ? palette.primaryInk : palette.tertiaryInk)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.obsidianPressable)
            .disabled(currentPage >= totalPages)
        }
        .padding(.horizontal, VAUSpacing.sm)
        .frame(height: 46)
        .vauFloatingGlass(in: Capsule(), interactive: true)
    }

    private var searchSheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: VAUSpacing.xs) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(palette.secondaryInk)
                    TextField(
                        language == .en ? "Search in handbook..." : "Tìm trong Sổ tay sinh viên...",
                        text: Binding(
                            get: { searchController.query },
                            set: { searchController.performSearch($0) }
                        )
                    )
                    .vauTextStyle(.callout)
                    .foregroundStyle(palette.primaryInk)
                }
                .padding(.horizontal, VAUSpacing.sm)
                .padding(.vertical, VAUSpacing.xs)
                .background(palette.elevatedSurface, in: RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                .padding(VAUSpacing.md)

                ScrollView {
                    LazyVStack(spacing: VAUSpacing.xs) {
                        ForEach(searchController.matches) { match in
                            Button {
                                hapticTick += 1
                                currentPage = min(max(1, match.pageNumber), totalPages)
                                searchController.selectMatch(match)
                                showsSearchSheet = false
                            } label: {
                                ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control) {
                                    HStack(alignment: .top, spacing: VAUSpacing.sm) {
                                        Text(match.snippet)
                                            .vauTextStyle(.callout)
                                            .foregroundStyle(palette.primaryInk)
                                            .multilineTextAlignment(.leading)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text("\(match.pageNumber)")
                                            .vauTextStyle(.code)
                                            .foregroundStyle(palette.accentBlue)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, VAUSpacing.md)
                }
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle(language == .en ? "Search Handbook" : "Tìm trong sổ tay")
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
    }

    private func loadHandbook() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            fileURL = try await endpoints.fetchStudentHandbookPDFFile()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func themeLabel(_ t: ReaderTheme) -> String {
        switch t {
        case .light: L10n.string("library.theme_light", language: language)
        case .paper: L10n.string("library.theme_paper", language: language)
        case .obsidianDark: L10n.string("library.theme_obsidian", language: language)
        }
    }

    private func themeSymbol(_ t: ReaderTheme) -> String {
        switch t {
        case .light: "sun.max"
        case .paper: "doc.plaintext"
        case .obsidianDark: "moon"
        }
    }
}
