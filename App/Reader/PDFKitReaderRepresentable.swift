import Foundation
import os
import PDFKit
import SwiftUI
import UIKit
import VAUCore

struct PDFKitReaderRepresentable: View {
    let pdfData: Data
    @Binding var currentPage: Int
    let theme: ReaderTheme

    var body: some View {
        let host = PDFKitHostRepresentable(
            pdfData: pdfData,
            currentPage: $currentPage,
            canvasColor: uiCanvasColor
        )

        switch theme {
        case .light:
            host
        case .paper:
            host
                .colorMultiply(Color(red: 0.969, green: 0.941, blue: 0.875))
        case .obsidianDark:
            host
                .colorInvert()
                .contrast(0.92)
        }
    }

    private var uiCanvasColor: UIColor {
        switch theme {
        case .light:
            UIColor(red: 0.965, green: 0.969, blue: 0.976, alpha: 1.0)
        case .paper:
            UIColor(red: 0.980, green: 0.965, blue: 0.922, alpha: 1.0)
        case .obsidianDark:
            // Light source canvas inverts cleanly to matte Obsidian #0B0D10 under colorInvert().
            UIColor(red: 0.957, green: 0.949, blue: 0.937, alpha: 1.0)
        }
    }
}

private struct PDFKitHostRepresentable: UIViewRepresentable {
    let pdfData: Data
    @Binding var currentPage: Int
    let canvasColor: UIColor

    func makeCoordinator() -> Coordinator {
        Coordinator(currentPage: $currentPage)
    }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.pageBreakMargins = UIEdgeInsets(top: 12, left: 10, bottom: 12, right: 10)
        pdfView.pageShadowsEnabled = false
        pdfView.backgroundColor = canvasColor

        context.coordinator.attach(pdfView: pdfView)
        context.coordinator.loadDocumentIfNeeded(data: pdfData, into: pdfView, targetPage: currentPage)
        return pdfView
    }

    func updateUIView(_ pdfView: PDFView, context: Context) {
        context.coordinator.currentPageBinding = $currentPage
        if pdfView.backgroundColor != canvasColor {
            pdfView.backgroundColor = canvasColor
        }
        context.coordinator.loadDocumentIfNeeded(data: pdfData, into: pdfView, targetPage: currentPage)
        context.coordinator.syncPageIfNeeded(targetPage: currentPage, in: pdfView)
    }

    static func dismantleUIView(_ pdfView: PDFView, coordinator: Coordinator) {
        coordinator.detach()
    }

    @MainActor
    final class Coordinator: NSObject {
        private static let logger = Logger(
            subsystem: "com.vinhkhang.vau.edu",
            category: "PDFKitReaderRepresentable"
        )

        var currentPageBinding: Binding<Int>

        private var pageObserver: NSObjectProtocol?
        private var loadedDataSignature: DataSignature?
        private var isApplyingBindingPage = false

        private struct DataSignature: Equatable {
            let count: Int
            let prefix: Data
            let suffix: Data

            init(data: Data) {
                self.count = data.count
                self.prefix = data.prefix(64)
                self.suffix = data.suffix(64)
            }
        }

        init(currentPage: Binding<Int>) {
            self.currentPageBinding = currentPage
        }

        func attach(pdfView: PDFView) {
            pageObserver = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged,
                object: pdfView,
                queue: .main
            ) { [weak self, weak pdfView] _ in
                MainActor.assumeIsolated {
                    guard let self, let pdfView, !self.isApplyingBindingPage else { return }
                    guard
                        let document = pdfView.document,
                        let activePage = pdfView.currentPage
                    else {
                        return
                    }
                    let oneBased = document.index(for: activePage) + 1
                    if oneBased > 0 && self.currentPageBinding.wrappedValue != oneBased {
                        self.currentPageBinding.wrappedValue = oneBased
                    }
                }
            }
        }

        func loadDocumentIfNeeded(data: Data, into pdfView: PDFView, targetPage: Int) {
            let signature = DataSignature(data: data)
            guard loadedDataSignature != signature else { return }
            loadedDataSignature = signature

            guard let document = PDFDocument(data: data) else {
                Self.logger.error("Failed to parse PDFDocument from \(data.count, privacy: .public) bytes")
                pdfView.document = nil
                return
            }

            isApplyingBindingPage = true
            pdfView.document = document
            pdfView.autoScales = true
            pdfView.minScaleFactor = pdfView.scaleFactorForSizeToFit * 0.8
            pdfView.maxScaleFactor = max(4.0, pdfView.scaleFactorForSizeToFit * 4.0)
            goToOneBasedPage(targetPage, in: pdfView, document: document)
            isApplyingBindingPage = false
        }

        func syncPageIfNeeded(targetPage: Int, in pdfView: PDFView) {
            guard let document = pdfView.document, document.pageCount > 0 else { return }
            let clamped = min(max(1, targetPage), document.pageCount)
            if let current = pdfView.currentPage, document.index(for: current) + 1 == clamped {
                return
            }
            isApplyingBindingPage = true
            goToOneBasedPage(clamped, in: pdfView, document: document)
            isApplyingBindingPage = false
        }

        func detach() {
            if let pageObserver {
                NotificationCenter.default.removeObserver(pageObserver)
                self.pageObserver = nil
            }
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
    }
}
