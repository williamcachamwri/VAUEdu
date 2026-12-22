import Foundation
import os
import PDFKit
import SwiftUI
import UIKit
import VAUCore
import VAUFeatures

struct PDFKitReaderRepresentable: View {
    let context: LibraryPDFReaderContext
    @Binding var currentPage: Int
    let theme: ReaderTheme

    @State private var isLoadingDocument = true

    var body: some View {
        ZStack {
            // Keep a SINGLE structural PDFKitHostRepresentable identity across all themes so
            // switching light/paper/obsidian never destroys PDFView or re-parses 300+ pages.
            ZStack {
                PDFKitHostRepresentable(
                    readerContext: context,
                    currentPage: $currentPage,
                    canvasColor: uiCanvasColor,
                    onLoadingStateChanged: { loading in
                        if isLoadingDocument != loading {
                            isLoadingDocument = loading
                        }
                    }
                )
                .colorMultiply(theme == .paper ? Color(red: 0.969, green: 0.941, blue: 0.875) : .white)

                Color(red: 0.937, green: 0.929, blue: 0.914)
                    .opacity(theme == .obsidianDark ? 1 : 0)
                    .blendMode(.difference)
                    .allowsHitTesting(false)
            }
            .compositingGroup()

            if isLoadingDocument {
                ProgressView()
                    .controlSize(.regular)
                    .tint(theme == .obsidianDark ? .white : .secondary)
            }
        }
    }

    private var uiCanvasColor: UIColor {
        switch theme {
        case .light:
            UIColor(red: 0.965, green: 0.969, blue: 0.976, alpha: 1.0)
        case .paper:
            UIColor(red: 0.980, green: 0.965, blue: 0.922, alpha: 1.0)
        case .obsidianDark:
            // Under difference blend with (0.937, 0.929, 0.914), canvas renders matte #08090B while pages render #101216.
            UIColor(red: 0.969, green: 0.965, blue: 0.957, alpha: 1.0)
        }
    }
}

private nonisolated struct UncheckedPDFBox<Value>: @unchecked Sendable {
    let value: Value
}

private struct PDFKitHostRepresentable: UIViewRepresentable {
    let readerContext: LibraryPDFReaderContext
    @Binding var currentPage: Int
    let canvasColor: UIColor
    let onLoadingStateChanged: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            currentPage: $currentPage,
            onLoadingStateChanged: onLoadingStateChanged
        )
    }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysAsBook = false
        pdfView.displaysPageBreaks = true
        pdfView.pageBreakMargins = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        pdfView.pageShadowsEnabled = false
        pdfView.interpolationQuality = .high
        pdfView.backgroundColor = canvasColor

        configureScrollPerformance(in: pdfView)
        context.coordinator.attach(pdfView: pdfView, searchController: readerContext.searchController)
        context.coordinator.loadDocumentIfNeeded(
            readerContext: readerContext,
            into: pdfView,
            targetPage: currentPage
        )
        return pdfView
    }

    func updateUIView(_ pdfView: PDFView, context: Context) {
        context.coordinator.currentPageBinding = $currentPage
        context.coordinator.onLoadingStateChanged = onLoadingStateChanged
        if pdfView.backgroundColor != canvasColor {
            pdfView.backgroundColor = canvasColor
        }
        context.coordinator.loadDocumentIfNeeded(
            readerContext: readerContext,
            into: pdfView,
            targetPage: currentPage
        )
        context.coordinator.syncPageIfNeeded(targetPage: currentPage, in: pdfView)
    }

    static func dismantleUIView(_ pdfView: PDFView, coordinator: Coordinator) {
        coordinator.detach()
    }

    private func configureScrollPerformance(in pdfView: PDFView) {
        for subview in pdfView.subviews {
            if let scrollView = subview as? UIScrollView {
                scrollView.showsVerticalScrollIndicator = true
                scrollView.showsHorizontalScrollIndicator = false
                scrollView.decelerationRate = .normal
                scrollView.contentInsetAdjustmentBehavior = .never
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        private static let logger = Logger(
            subsystem: "com.vinhkhang.vau.edu",
            category: "PDFKitReaderRepresentable"
        )

        var currentPageBinding: Binding<Int>
        var onLoadingStateChanged: (Bool) -> Void

        private weak var pdfView: PDFView?
        private weak var searchController: LibraryPDFSearchController?
        private var pageObserver: NSObjectProtocol?
        private var loadedSourceKey: SourceKey?
        private var loadTask: Task<Void, Never>?
        private var isApplyingBindingPage = false
        private var lastReportedPDFPage: Int?
        private var searchSelectionsByID: [String: PDFSelection] = [:]

        private struct SourceKey: Equatable {
            let bookID: String
            let fileURL: URL?
            let dataCount: Int
        }

        init(
            currentPage: Binding<Int>,
            onLoadingStateChanged: @escaping (Bool) -> Void
        ) {
            self.currentPageBinding = currentPage
            self.onLoadingStateChanged = onLoadingStateChanged
        }

        func attach(pdfView: PDFView, searchController: LibraryPDFSearchController) {
            self.pdfView = pdfView
            self.searchController = searchController

            pageObserver = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged,
                object: pdfView,
                queue: .main
            ) { [weak self, weak pdfView] _ in
                MainActor.assumeIsolated {
                    guard let self, let pdfView, !self.isApplyingBindingPage else { return }
                    guard let document = pdfView.document,
                          let activePage = pdfView.currentPage
                    else {
                        return
                    }
                    let oneBased = document.index(for: activePage) + 1
                    guard oneBased > 0 else { return }
                    self.lastReportedPDFPage = oneBased
                    if self.currentPageBinding.wrappedValue != oneBased {
                        self.currentPageBinding.wrappedValue = oneBased
                    }
                }
            }

            searchController.register(
                search: { [weak self] query in
                    await self?.searchDocument(query: query) ?? []
                },
                jumpToMatch: { [weak self] match in
                    self?.jumpToSearchMatch(match)
                },
                clearHighlight: { [weak self] in
                    self?.pdfView?.highlightedSelections = nil
                    self?.pdfView?.currentSelection = nil
                }
            )
        }

        func loadDocumentIfNeeded(
            readerContext: LibraryPDFReaderContext,
            into pdfView: PDFView,
            targetPage: Int
        ) {
            let sourceKey = SourceKey(
                bookID: readerContext.bookID,
                fileURL: readerContext.fileURL,
                dataCount: readerContext.data.count
            )
            guard loadedSourceKey != sourceKey else { return }
            loadedSourceKey = sourceKey
            loadTask?.cancel()
            searchSelectionsByID.removeAll()

            onLoadingStateChanged(true)

            let fileURL = readerContext.fileURL
            let fallbackData = readerContext.data
            let onDocumentMetadata = readerContext.onDocumentMetadata

            // Parse PDFDocument(url:) (memory-mapped by CoreGraphics) and extract PDF outline
            // off the main thread so opening a 300-500 page textbook never stalls UI animation.
            loadTask = Task { @MainActor [weak self, weak pdfView] in
                let parsed = await Task.detached(priority: .userInitiated) { () -> (UncheckedPDFBox<PDFDocument?>, Int, [LibraryTOCItem]) in
                    let document: PDFDocument? = if let fileURL {
                        PDFDocument(url: fileURL)
                    } else if !fallbackData.isEmpty {
                        PDFDocument(data: fallbackData)
                    } else {
                        nil
                    }
                    guard let document else {
                        return (UncheckedPDFBox(value: nil), 0, [])
                    }
                    let count = document.pageCount
                    let outline = Self.extractOutlineTOC(from: document)
                    return (UncheckedPDFBox(value: document), count, outline)
                }.value

                guard !Task.isCancelled, let self, let pdfView else { return }
                let (documentBox, pageCount, outlineTOC) = parsed

                guard let document = documentBox.value else {
                    Self.logger.error("Failed to open PDFDocument for \(sourceKey.bookID, privacy: .public)")
                    pdfView.document = nil
                    self.onLoadingStateChanged(false)
                    return
                }

                self.isApplyingBindingPage = true
                pdfView.interpolationQuality = pageCount >= 200 ? .low : .high
                pdfView.document = document
                pdfView.autoScales = true
                let fitScale = pdfView.scaleFactorForSizeToFit
                if fitScale > 0 {
                    pdfView.minScaleFactor = fitScale * 0.85
                    pdfView.maxScaleFactor = max(4.0, fitScale * 4.5)
                    pdfView.scaleFactor = fitScale
                }
                let startTarget = max(1, self.currentPageBinding.wrappedValue)
                self.goToOneBasedPage(startTarget, in: pdfView, document: document)
                self.lastReportedPDFPage = min(startTarget, max(1, pageCount))
                self.isApplyingBindingPage = false

                self.onLoadingStateChanged(false)
                onDocumentMetadata(pageCount, outlineTOC)
            }
        }

        func syncPageIfNeeded(targetPage: Int, in pdfView: PDFView) {
            // Skip redundant go(to:) when this update originated from PDFViewPageChanged itself.
            if lastReportedPDFPage == targetPage {
                return
            }
            guard let document = pdfView.document, document.pageCount > 0 else { return }
            let clamped = min(max(1, targetPage), document.pageCount)
            if let current = pdfView.currentPage, document.index(for: current) + 1 == clamped {
                lastReportedPDFPage = clamped
                return
            }
            isApplyingBindingPage = true
            goToOneBasedPage(clamped, in: pdfView, document: document)
            lastReportedPDFPage = clamped
            isApplyingBindingPage = false
        }

        func detach() {
            loadTask?.cancel()
            loadTask = nil
            searchController?.unregister()
            searchSelectionsByID.removeAll()
            if let pageObserver {
                NotificationCenter.default.removeObserver(pageObserver)
                self.pageObserver = nil
            }
        }

        private func searchDocument(query: String) async -> [LibraryPDFSearchMatch] {
            guard let document = pdfView?.document else { return [] }
            let docBox = UncheckedPDFBox(value: document)
            let foundBox = await Task.detached(priority: .userInitiated) {
                let raw = docBox.value.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
                return UncheckedPDFBox(value: Array(raw.prefix(80)))
            }.value
            let foundSelections = foundBox.value

            guard !Task.isCancelled else { return [] }
            searchSelectionsByID.removeAll(keepingCapacity: true)
            var results: [LibraryPDFSearchMatch] = []
            results.reserveCapacity(foundSelections.count)

            for (index, selection) in foundSelections.enumerated() {
                guard let page = selection.pages.first else { continue }
                let pageNum = document.index(for: page) + 1
                let matchID = "m-\(pageNum)-\(index)"
                searchSelectionsByID[matchID] = selection

                let snippet = Self.buildSnippet(for: selection, on: page, fallback: query)
                results.append(LibraryPDFSearchMatch(id: matchID, pageNumber: pageNum, snippet: snippet))
            }
            return results
        }

        private func jumpToSearchMatch(_ match: LibraryPDFSearchMatch) {
            guard let pdfView, let selection = searchSelectionsByID[match.id] else { return }
            isApplyingBindingPage = true
            pdfView.highlightedSelections = [selection]
            pdfView.setCurrentSelection(selection, animate: true)
            pdfView.go(to: selection)
            lastReportedPDFPage = match.pageNumber
            isApplyingBindingPage = false
        }

        private func goToOneBasedPage(
            _ oneBased: Int,
            in pdfView: PDFView,
            document: PDFDocument
        ) {
            guard document.pageCount > 0 else { return }
            let index = min(max(0, oneBased - 1), document.pageCount - 1)
            if let page = document.page(at: index) {
                pdfView.go(to: page)
            }
        }

        private nonisolated static func buildSnippet(
            for selection: PDFSelection,
            on page: PDFPage,
            fallback: String
        ) -> String {
            let extended = selection.copy() as? PDFSelection
            extended?.extendForLineBoundaries()
            let text = (extended?.string ?? selection.string ?? fallback)
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                return fallback
            }
            return text.count > 120 ? String(text.prefix(120)) + "…" : text
        }

        private nonisolated static func extractOutlineTOC(from document: PDFDocument) -> [LibraryTOCItem] {
            guard let root = document.outlineRoot, root.numberOfChildren > 0 else {
                return []
            }
            func walk(_ node: PDFOutline, level: Int, prefix: String) -> [LibraryTOCItem] {
                var items: [LibraryTOCItem] = []
                for idx in 0..<node.numberOfChildren {
                    guard let child = node.child(at: idx) else { continue }
                    let label = (child.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let pageIndex: Int = if let page = child.destination?.page {
                        document.index(for: page)
                    } else if let action = child.action as? PDFActionGoTo,
                              let page = action.destination.page
                    {
                        document.index(for: page)
                    } else {
                        0
                    }
                    let id = "\(prefix)-\(idx + 1)"
                    let nested = level < 3 ? walk(child, level: level + 1, prefix: id) : []
                    if !label.isEmpty {
                        items.append(
                            LibraryTOCItem(
                                id: id,
                                title: label,
                                pageNumber: max(1, pageIndex + 1),
                                level: level,
                                children: nested
                            )
                        )
                    } else if !nested.isEmpty {
                        items.append(contentsOf: nested)
                    }
                }
                return items
            }
            return walk(root, level: 0, prefix: "pdf-outline")
        }
    }
}
