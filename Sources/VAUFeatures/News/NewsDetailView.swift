import Foundation
import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUStorage

public enum NewsContentBlock: Equatable, Sendable {
    case heading(AttributedString)
    case paragraph(AttributedString)
    case bullet(AttributedString)
    case image(URL)
}

public enum NewsHTMLFormatter: Sendable {
    /// Converts portal HTML into readable plain paragraphs without spawning a WebView.
    nonisolated public static func paragraphs(
        fromHTML html: String,
        fallbackPlainText: String
    ) -> [String] {
        let blockBreaks = html
            .replacingOccurrences(of: #"(?is)<(script|style)[^>]*>[\s\S]*?</\1>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<\s*br\s*/?\s*>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(
                of: #"(?i)</\s*(p|div|li|h[1-6]|tr|section|article)\s*>"#,
                with: "\n\n",
                options: .regularExpression
            )
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)

        let decoded = HTMLEntityDecoder.decode(blockBreaks)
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

        let fallback = HTMLEntityDecoder.decode(fallbackPlainText)
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return fallback
    }

    /// Parses portal HTML into rich native SwiftUI blocks (headings, bold/italic/links, bullets, inline images).
    nonisolated public static func blocks(
        fromHTML html: String,
        fallbackPlainText: String,
        baseURL: URL = AppEnvironment.production.portalBaseURL
    ) -> [NewsContentBlock] {
        let sanitized = html
            .replacingOccurrences(of: #"(?is)<(script|style)[^>]*>[\s\S]*?</\1>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<\s*br\s*/?\s*>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<\s*li[^>]*>"#, with: "\n[[BULLET]]", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<\s*h([1-4])[^>]*>"#, with: "\n[[HEADING]]", options: .regularExpression)
            .replacingOccurrences(
                of: #"(?i)</\s*(p|div|li|h[1-6]|tr|section|article)\s*>"#,
                with: "\n\n",
                options: .regularExpression
            )

        // Isolate inline <img> tags as standalone block markers so images render cleanly between paragraphs.
        let imgPattern = #/<img[^>]*src=["']([^"']+)["'][^>]*>/#.ignoresCase()
        var withImageTokens = ""
        var cursor = sanitized.startIndex
        for match in sanitized.matches(of: imgPattern) {
            withImageTokens.append(contentsOf: sanitized[cursor..<match.range.lowerBound])
            let rawSrc = HTMLEntityDecoder.decode(String(match.output.1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !rawSrc.isEmpty, !rawSrc.lowercased().hasPrefix("data:") {
                withImageTokens.append("\n[[IMG]]\(rawSrc)\n")
            }
            cursor = match.range.upperBound
        }
        withImageTokens.append(contentsOf: sanitized[cursor..<sanitized.endIndex])

        var result: [NewsContentBlock] = []
        for rawChunk in withImageTokens.components(separatedBy: .newlines) {
            let trimmedChunk = rawChunk.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedChunk.isEmpty else { continue }

            if trimmedChunk.hasPrefix("[[IMG]]") {
                let rawSrc = String(trimmedChunk.dropFirst("[[IMG]]".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if let resolved = resolveURL(rawSrc, baseURL: baseURL) {
                    result.append(.image(resolved))
                }
                continue
            }

            let isHeading = trimmedChunk.hasPrefix("[[HEADING]]")
            let isBullet = trimmedChunk.hasPrefix("[[BULLET]]")
            var bodyHTML = trimmedChunk
            if isHeading { bodyHTML = String(bodyHTML.dropFirst("[[HEADING]]".count)) }
            if isBullet { bodyHTML = String(bodyHTML.dropFirst("[[BULLET]]".count)) }

            let styled = buildInlineAttributedString(from: bodyHTML, baseURL: baseURL)
            let plainCheck = String(styled.characters).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !plainCheck.isEmpty else { continue }

            if isHeading {
                result.append(.heading(styled))
            } else if isBullet {
                result.append(.bullet(styled))
            } else {
                result.append(.paragraph(styled))
            }
        }

        if !result.isEmpty {
            return result
        }

        return paragraphs(fromHTML: "", fallbackPlainText: fallbackPlainText).map {
            .paragraph(AttributedString($0))
        }
    }

    nonisolated private static func buildInlineAttributedString(from html: String, baseURL: URL) -> AttributedString {
        let tokenPattern = #/<(\/?)(strong|b|em|i|u|a)\b([^>]*)>|<[^>]+>/#.ignoresCase()
        var output = AttributedString()
        var boldDepth = 0
        var italicDepth = 0
        var linkStack: [URL?] = []
        var cursor = html.startIndex

        func appendText(_ rawSlice: Substring) {
            let decoded = HTMLEntityDecoder.decode(String(rawSlice))
                .replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
            guard !decoded.isEmpty else { return }
            var segment = AttributedString(decoded)
            if boldDepth > 0 && italicDepth > 0 {
                segment.inlinePresentationIntent = [.stronglyEmphasized, .emphasized]
            } else if boldDepth > 0 {
                segment.inlinePresentationIntent = .stronglyEmphasized
            } else if italicDepth > 0 {
                segment.inlinePresentationIntent = .emphasized
            }
            if let activeLink = linkStack.last.flatMap({ $0 }) {
                segment.link = activeLink
            }
            output.append(segment)
        }

        for match in html.matches(of: tokenPattern) {
            appendText(html[cursor..<match.range.lowerBound])
            let isClosing = match.output.1.map { !$0.isEmpty } ?? false
            if let tagName = match.output.2?.lowercased() {
                let attrs = match.output.3.map(String.init) ?? ""
                switch tagName {
                case "strong", "b":
                    boldDepth = isClosing ? max(0, boldDepth - 1) : boldDepth + 1
                case "em", "i":
                    italicDepth = isClosing ? max(0, italicDepth - 1) : italicDepth + 1
                case "a":
                    if isClosing {
                        if !linkStack.isEmpty { linkStack.removeLast() }
                    } else {
                        let hrefMatch = attrs.firstMatch(of: #/href=["']([^"']+)["']/#.ignoresCase())
                        let href = hrefMatch.map { HTMLEntityDecoder.decode(String($0.output.1)) }
                        let resolved = href.flatMap { resolveURL($0, baseURL: baseURL) }
                        linkStack.append(resolved)
                    }
                default:
                    break
                }
            }
            cursor = match.range.upperBound
        }
        appendText(html[cursor..<html.endIndex])

        // Trim leading/trailing whitespace cleanly.
        let fullStr = String(output.characters)
        let trimmed = fullStr.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return AttributedString() }
        if trimmed == fullStr { return output }
        if let start = output.characters.firstIndex(where: { !$0.isWhitespace }),
           let end = output.characters.lastIndex(where: { !$0.isWhitespace })
        {
            return AttributedString(output[start...end])
        }
        return output
    }

    nonisolated private static func resolveURL(_ raw: String, baseURL: URL) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let absolute = URL(string: trimmed), let scheme = absolute.scheme?.lowercased(),
           ["http", "https", "mailto", "tel"].contains(scheme)
        {
            return absolute
        }
        if trimmed.hasPrefix("//"), let url = URL(string: "https:\(trimmed)") {
            return url
        }
        let path = trimmed.hasPrefix("/") ? String(trimmed.dropFirst()) : trimmed
        if path.lowercased().hasPrefix("media/") {
            return AppEnvironment.production.mediaBaseURL.appending(path: path)
        }
        return URL(string: trimmed, relativeTo: baseURL)?.absoluteURL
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

            let blocks = NewsHTMLFormatter.blocks(
                fromHTML: detail.htmlContent,
                fallbackPlainText: detail.plainTextContent
            )

            ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
                VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                        switch block {
                        case let .heading(text):
                            if index == 0, String(text.characters) == detail.title, blocks.count > 1 {
                                EmptyView()
                            } else {
                                Text(text)
                                    .vauTextStyle(.headline)
                                    .foregroundStyle(palette.primaryInk)
                                    .tint(palette.accentBlue)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, index > 0 ? 4 : 0)
                            }
                        case let .paragraph(text):
                            if index == 0, String(text.characters) == detail.title, blocks.count > 1 {
                                EmptyView()
                            } else {
                                Text(text)
                                    .vauTextStyle(.body)
                                    .foregroundStyle(palette.primaryInk)
                                    .tint(palette.accentBlue)
                                    .lineSpacing(5)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        case let .bullet(text):
                            HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.xs) {
                                Text("•")
                                    .vauTextStyle(.body)
                                    .foregroundStyle(palette.accentBlue)
                                Text(text)
                                    .vauTextStyle(.body)
                                    .foregroundStyle(palette.primaryInk)
                                    .tint(palette.accentBlue)
                                    .lineSpacing(4)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        case let .image(url):
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case let .success(image):
                                    image
                                        .resizable()
                                        .scaledToFit()
                                        .clipShape(RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous))
                                case .failure:
                                    EmptyView()
                                default:
                                    VAUSkeletonBlock(height: 160)
                                }
                            }
                            .frame(maxWidth: .infinity)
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
