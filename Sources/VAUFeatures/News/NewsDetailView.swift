import Foundation
import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUStorage

public enum NewsHTMLFormatter: Sendable {
    /// Converts portal HTML into readable plain paragraphs without spawning a WebView.
    nonisolated public static func paragraphs(
        fromHTML html: String,
        fallbackPlainText: String
    ) -> [String] {
        let blockBreaks = html
            .replacingOccurrences(of: #"(?i)<\s*br\s*/?\s*>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(
                of: #"(?i)</\s*(p|div|li|h[1-6]|tr|section|article)\s*>"#,
                with: "\n\n",
                options: .regularExpression
            )
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)

        let decoded = decodeEntities(blockBreaks)
        let lines = decoded
            .components(separatedBy: .newlines)
            .map { line in
                line
                    .replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }

        if !lines.isEmpty {
            return lines
        }

        let fallback = fallbackPlainText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return fallback
    }

    nonisolated private static func decodeEntities(_ text: String) -> String {
        let replacements: [(String, String)] = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&ndash;", "-"),
            ("&mdash;", "-"),
        ]
        var output = text
        for (entity, replacement) in replacements {
            output = output.replacingOccurrences(of: entity, with: replacement)
        }
        return output
    }
}

public struct NewsDetailView: View {
    @Environment(\.vauPalette) private var palette

    private let articleID: String
    @State private var store: NewsStore
    private let language: AppLanguage
    private let platformBridge: (any PlatformBridge)?
    private let onOpenURL: ((URL) -> Void)?
    private let onSelectNewsID: ((String) -> Void)?

    @State private var hasAppeared = false

    public init(
        articleID: String,
        repository: any StudentDataRepository,
        language: AppLanguage = .vi,
        preferences: UserPreferencesStore? = nil,
        platformBridge: (any PlatformBridge)? = nil,
        onOpenURL: ((URL) -> Void)? = nil,
        onSelectNewsID: ((String) -> Void)? = nil
    ) {
        self.articleID = articleID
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
        articleID: String,
        store: NewsStore,
        language: AppLanguage = .vi,
        platformBridge: (any PlatformBridge)? = nil,
        onOpenURL: ((URL) -> Void)? = nil,
        onSelectNewsID: ((String) -> Void)? = nil
    ) {
        self.articleID = articleID
        self._store = State(initialValue: store)
        self.language = language
        self.platformBridge = platformBridge
        self.onOpenURL = onOpenURL
        self.onSelectNewsID = onSelectNewsID
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                if let envelope = store.detailEnvelope(for: articleID) {
                    if envelope.isStale {
                        StaleDataBanner(
                            cachedAt: envelope.cachedAt,
                            message: L10n.string("common.stale_data_title", language: language),
                            refreshTitle: L10n.string("common.refresh", language: language)
                        ) {
                            Task { _ = await store.loadDetail(articleID: articleID, forceRefresh: true) }
                        }
                    }

                    articleBody(envelope.value)
                        .vauEntrance(visible: hasAppeared, index: 0)
                } else if store.isLoadingDetail {
                    loadingSkeleton
                } else if let errorMessage = store.detailErrorMessage {
                    VAUErrorRetryView(
                        title: L10n.string("common.error", language: language),
                        message: errorMessage,
                        retryTitle: L10n.string("common.retry", language: language)
                    ) {
                        Task { _ = await store.loadDetail(articleID: articleID, forceRefresh: true) }
                    }
                } else {
                    VAUEmptyStateView(
                        systemImage: "newspaper",
                        title: L10n.string("common.no_data", language: language)
                    )
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle(L10n.string("news.title", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .automatic) {
                if let detail = store.detailEnvelope(for: articleID)?.value,
                   let shareURL = detail.shareURL
                {
                    ShareLink(item: shareURL, subject: Text(detail.title)) {
                        Label(
                            L10n.string("news.share", language: language),
                            systemImage: "square.and.arrow.up"
                        )
                    }
                }
            }
        }
        .task(id: articleID) {
            _ = await store.loadDetail(articleID: articleID)
            hasAppeared = true
        }
    }

    @ViewBuilder
    private func articleBody(_ detail: NewsArticleDetail) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(spacing: VAUSpacing.xs) {
                    if let categoryName = detail.categoryName, !categoryName.isEmpty {
                        StatusPill(categoryName, tone: .blue, compact: true)
                    }

                    Text(detail.publishedAt.formatted(date: .abbreviated, time: .shortened))
                        .vauTextStyle(.timestamp)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Text(detail.title)
                    .vauTextStyle(.title)
                    .foregroundStyle(palette.primaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ObsidianDivider()

            let paragraphs = NewsHTMLFormatter.paragraphs(
                fromHTML: detail.htmlContent,
                fallbackPlainText: detail.plainTextContent
            )

            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    ForEach(Array(paragraphs.enumerated()), id: \.offset) { index, paragraph in
                        if index == 0, paragraph == detail.title, paragraphs.count > 1 {
                            EmptyView()
                        } else {
                            Text(paragraph)
                                .vauTextStyle(.body)
                                .foregroundStyle(palette.primaryInk)
                                .lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let shareURL = detail.shareURL {
                        ObsidianDivider()
                            .padding(.top, VAUSpacing.xs)

                        Button {
                            openExternalURL(shareURL)
                        } label: {
                            HStack(spacing: VAUSpacing.xs) {
                                Image(systemName: "safari")
                                    .font(VAUType.footnoteMedium)
                                Text(language == .en ? "Open in Browser" : "Mở trên trình duyệt")
                                    .vauTextStyle(.footnoteMedium)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.right")
                                    .font(VAUType.footnote)
                            }
                            .foregroundStyle(palette.accentBlue)
                        }
                        .buttonStyle(.obsidianPressable)
                    }
                }
            }

            if !detail.attachments.isEmpty {
                attachmentsSection(detail.attachments)
            }

            if !detail.relatedArticles.isEmpty {
                relatedSection(detail.relatedArticles)
            }
        }
    }

    private func attachmentsSection(_ attachments: [NewsAttachment]) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(L10n.string("news.attachments", language: language))

            ForEach(attachments) { attachment in
                ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.control) {
                    HStack(spacing: VAUSpacing.sm) {
                        Image(systemName: attachmentIcon(for: attachment))
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(palette.accentBlue)
                            .frame(width: 24, alignment: .center)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(attachment.fileName)
                                .vauTextStyle(.subheadline)
                                .foregroundStyle(palette.primaryInk)
                                .lineLimit(2)
                                .truncationMode(.tail)
                                .fixedSize(horizontal: false, vertical: true)

                            if let sizeBytes = attachment.fileSizeBytes {
                                Text(formattedFileSize(sizeBytes))
                                    .vauTextStyle(.timestamp)
                                    .foregroundStyle(palette.secondaryInk)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Spacer(minLength: VAUSpacing.xs)

                        Button {
                            openExternalURL(attachment.fileURL)
                        } label: {
                            Image(systemName: "arrow.down.circle")
                                .font(VAUType.headline)
                                .foregroundStyle(palette.accentBlue)
                        }
                        .buttonStyle(.obsidianPressable)
                        .accessibilityLabel(language == .en ? "Open attachment" : "Mở tệp đính kèm")

                        ShareLink(item: attachment.fileURL) {
                            Image(systemName: "square.and.arrow.up")
                                .font(VAUType.subheadline)
                                .foregroundStyle(palette.secondaryInk)
                        }
                    }
                }
            }
        }
    }

    private func relatedSection(_ related: [NewsArticleSummary]) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(L10n.string("news.related", language: language))

            ObsidianCard(padding: VAUSpacing.sm, cornerRadius: VAURadius.card) {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    ForEach(Array(related.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            ObsidianDivider()
                        }

                        if let onSelectNewsID {
                            Button {
                                onSelectNewsID(item.id)
                            } label: {
                                relatedArticleRow(item)
                            }
                            .buttonStyle(.obsidianPressable(scale: 0.99))
                        } else {
                            NavigationLink {
                                NewsDetailView(
                                    articleID: item.id,
                                    store: store,
                                    language: language,
                                    platformBridge: platformBridge,
                                    onOpenURL: onOpenURL,
                                    onSelectNewsID: onSelectNewsID
                                )
                            } label: {
                                relatedArticleRow(item)
                            }
                            .buttonStyle(.obsidianPressable(scale: 0.99))
                        }
                    }
                }
            }
        }
    }

    private func relatedArticleRow(_ item: NewsArticleSummary) -> some View {
        HStack(alignment: .center, spacing: VAUSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .vauTextStyle(.subheadline)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Text(item.publishedAt.formatted(date: .abbreviated, time: .omitted))
                    .vauTextStyle(.timestamp)
                    .foregroundStyle(palette.tertiaryInk)
            }

            Spacer(minLength: VAUSpacing.xs)

            Image(systemName: "chevron.right")
                .font(VAUType.footnoteMedium)
                .foregroundStyle(palette.tertiaryInk)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    private var loadingSkeleton: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.md) {
            VAUSkeletonBlock(width: 110, height: 22, cornerRadius: VAURadius.pill)
            VAUSkeletonBlock(height: 28)
            VAUSkeletonBlock(width: 240, height: 28)
            ObsidianCard {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    VAUSkeletonBlock(height: 15)
                    VAUSkeletonBlock(height: 15)
                    VAUSkeletonBlock(width: 220, height: 15)
                }
            }
        }
    }

    private func openExternalURL(_ url: URL) {
        if let onOpenURL {
            onOpenURL(url)
            return
        }
        if let platformBridge {
            Task { _ = await platformBridge.openExternalURL(url) }
        }
    }

    private func attachmentIcon(for attachment: NewsAttachment) -> String {
        let isPDF = attachment.mimeType?.localizedCaseInsensitiveContains("pdf") == true
            || attachment.fileName.lowercased().hasSuffix(".pdf")
        return isPDF ? "doc.richtext" : "paperclip"
    }

    private func formattedFileSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
