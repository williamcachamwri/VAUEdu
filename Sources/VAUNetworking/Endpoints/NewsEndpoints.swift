import Foundation
import VAUCore

public struct NewsEndpoints: Sendable {
    private static let pathSegmentAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
    )

    private static let namedHTMLEntities: [String: String] = [
        "nbsp": " ",
        "amp": "&",
        "lt": "<",
        "gt": ">",
        "quot": "\"",
        "apos": "'",
        "ndash": "–",
        "mdash": "-",
        "lsquo": "'",
        "rsquo": "'",
        "ldquo": "\"",
        "rdquo": "\"",
        "hellip": "...",
        "agrave": "à", "Agrave": "À",
        "aacute": "á", "Aacute": "Á",
        "acirc": "â", "Acirc": "Â",
        "atilde": "ã", "Atilde": "Ã",
        "egrave": "è", "Egrave": "È",
        "eacute": "é", "Eacute": "É",
        "ecirc": "ê", "Ecirc": "Ê",
        "igrave": "ì", "Igrave": "Ì",
        "iacute": "í", "Iacute": "Í",
        "ograve": "ò", "Ograve": "Ò",
        "oacute": "ó", "Oacute": "Ó",
        "ocirc": "ô", "Ocirc": "Ô",
        "otilde": "õ", "Otilde": "Õ",
        "ugrave": "ù", "Ugrave": "Ù",
        "uacute": "ú", "Uacute": "Ú",
        "yacute": "ý", "Yacute": "Ý",
    ]

    public let environment: AppEnvironment
    public let client: AuthenticatedHTTPClient
    public let publicClient: HTTPClient

    public init(
        environment: AppEnvironment = .production,
        client: AuthenticatedHTTPClient,
        publicClient: HTTPClient? = nil
    ) {
        self.environment = environment
        self.client = client
        self.publicClient = publicClient ?? client.client
    }

    public func fetchCategories() async throws -> [NewsCategory] {
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/news/category",
            headers: ["Accept": "application/json"]
        )
        let response = try await executeRequest(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)

        let objects: [[String: Any]]
        if let list = payload as? [[String: Any]] {
            objects = list
        } else if let dict = payload as? [String: Any],
                  let nested = JSONExtract.objectArray(dict, keys: ["items", "categories", "data"])
        {
            objects = nested
        } else {
            return NewsCategory.allStandard
        }

        return objects.compactMap { dict in
            guard let id = JSONExtract.string(dict, keys: ["id", "categoryId"]) else { return nil }
            let slug = JSONExtract.string(dict, keys: ["slug", "code", "alias"]) ?? id
            let title = JSONExtract.string(dict, keys: ["name", "title", "categoryName"]) ?? slug
            let foldedTitle = RoomCodeNormalizer.foldVietnameseDiacritics(title).lowercased()
            let matchedStandard = NewsCategory.allStandard.first { standard in
                standard.id == id
                    || standard.slug == slug
                    || RoomCodeNormalizer.foldVietnameseDiacritics(standard.fallbackTitle).lowercased() == foldedTitle
            }
            return NewsCategory(
                id: id,
                slug: slug,
                localizationKey: matchedStandard?.localizationKey ?? "news.cat_\(slug)",
                fallbackTitle: title
            )
        }
    }

    public func fetchNewsPage(
        pageNumber: Int,
        pageSize: Int,
        categoryID: String? = nil,
        search: String? = nil
    ) async throws -> NewsPage {
        let safePage = max(1, pageNumber)
        let safePageSize = max(1, pageSize)
        var queryItems = [
            URLQueryItem(name: "pageNumber", value: "\(safePage)"),
            URLQueryItem(name: "pageSize", value: "\(safePageSize)"),
        ]
        if let trimmedCategory = categoryID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedCategory.isEmpty
        {
            queryItems.append(URLQueryItem(name: "categoryId", value: trimmedCategory))
        }
        if let trimmedFilter = search?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedFilter.isEmpty
        {
            queryItems.append(URLQueryItem(name: "filter", value: trimmedFilter))
        }

        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/news",
            queryItems: queryItems,
            headers: ["Accept": "application/json"]
        )
        let response = try await executeRequest(request)

        let payload: Any
        do {
            (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        } catch BFFDecodeError.missingDataField {
            return NewsPage(items: [], pageNumber: safePage, pageSize: safePageSize, totalItems: 0, totalPages: 0)
        }

        if let list = payload as? [[String: Any]] {
            let summaries = list.compactMap(parseSummary)
            let firstItemTotal = list.first.flatMap { JSONExtract.int($0, keys: ["totalCount", "totalItems", "total"]) }
            let totalItems = max(firstItemTotal ?? summaries.count, summaries.count)
            let totalPages = totalItems == 0 ? 0 : Int(ceil(Double(totalItems) / Double(safePageSize)))
            return NewsPage(
                items: summaries,
                pageNumber: safePage,
                pageSize: safePageSize,
                totalItems: totalItems,
                totalPages: totalPages
            )
        }

        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object or array for news list")
        }

        let itemObjects = JSONExtract.objectArray(dict, keys: ["items", "news", "records", "data"]) ?? []
        let summaries = itemObjects.compactMap(parseSummary)
        let firstItemTotal = itemObjects.first.flatMap { JSONExtract.int($0, keys: ["totalCount", "totalItems", "total"]) }
        let totalItems = JSONExtract.int(dict, keys: ["totalItems", "totalCount", "total"])
            ?? max(firstItemTotal ?? summaries.count, summaries.count)
        let resolvedPageSize = max(1, JSONExtract.int(dict, keys: ["pageSize"]) ?? safePageSize)
        let computedPages = totalItems == 0 ? 0 : Int(ceil(Double(totalItems) / Double(resolvedPageSize)))
        let totalPages = JSONExtract.int(dict, keys: ["totalPages"]) ?? computedPages

        return NewsPage(
            items: summaries,
            pageNumber: JSONExtract.int(dict, keys: ["pageNumber", "page"]) ?? safePage,
            pageSize: resolvedPageSize,
            totalItems: totalItems,
            totalPages: totalPages
        )
    }

    public func fetchNewsDetail(articleID: String) async throws -> NewsArticleDetail {
        let trimmed = articleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw HTTPError.invalidURL("Empty news article ID")
        }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: Self.pathSegmentAllowed) ?? trimmed
        let request = try HTTPRequest.make(
            baseURL: environment.portalBaseURL,
            path: "/api/news/\(encoded)",
            headers: ["Accept": "application/json"]
        )

        let response = try await executeRequest(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for news detail")
        }

        let id = JSONExtract.string(dict, keys: ["id", "newsId"]) ?? trimmed
        let title = JSONExtract.string(dict, keys: ["title", "tieuDe"]) ?? ""
        let html = JSONExtract.string(dict, keys: ["content", "htmlContent", "body"]) ?? ""
        let plain: String
        if let explicitPlain = JSONExtract.string(dict, keys: ["plainTextContent", "summary", "excerpt"]) {
            plain = stripHTMLTags(explicitPlain)
        } else if !html.isEmpty {
            plain = stripHTMLTags(html)
        } else if let description = JSONExtract.string(dict, keys: ["description"]) {
            plain = stripHTMLTags(description)
        } else {
            plain = ""
        }
        let shareURL = JSONExtract.string(dict, keys: ["shareUrl", "url"]).flatMap(URL.init(string:))
            ?? environment.portalBaseURL.appending(path: "news-share/\(id)")

        let attachments = (JSONExtract.objectArray(dict, keys: ["attachments", "files"]) ?? [])
            .enumerated()
            .compactMap { index, item -> NewsAttachment? in
                guard let urlString = JSONExtract.string(item, keys: ["fileUrl", "url", "downloadUrl", "newFileName"]),
                      let fileURL = resolveURL(urlString)
                else {
                    return nil
                }
                return NewsAttachment(
                    id: JSONExtract.string(item, keys: ["id"]) ?? "att-\(index + 1)",
                    fileName: JSONExtract.string(item, keys: ["fileName", "name"]) ?? fileURL.lastPathComponent,
                    fileURL: fileURL,
                    fileSizeBytes: JSONExtract.int(item, keys: ["fileSize", "fileSizeBytes", "size"]).map(Int64.init),
                    mimeType: JSONExtract.string(item, keys: ["mimeType", "contentType", "fileType"])
                )
            }

        let related = (JSONExtract.objectArray(dict, keys: ["relatedNews", "relatedArticles"]) ?? [])
            .compactMap(parseSummary)

        return NewsArticleDetail(
            id: id,
            title: title,
            categoryID: JSONExtract.string(dict, keys: ["categoryId", "categoryID"]),
            categoryName: JSONExtract.string(dict, keys: ["categoryName"]),
            publishedAt: JSONExtract.date(
                dict,
                keys: ["publishedAt", "displayDate", "createdAt", "createdDate", "updatedAt"]
            ) ?? Date(),
            htmlContent: html,
            plainTextContent: plain,
            shareURL: shareURL,
            attachments: attachments,
            relatedArticles: related
        )
    }

    private func executeRequest(_ request: HTTPRequest) async throws -> HTTPResponse {
        // News endpoints on portal.vau.edu.vn are public, so send Bearer auth only when logged in.
        if let token = try? await client.refreshCoordinator.currentAccessToken(),
           !token.isEmpty
        {
            return try await client.execute(request)
        }
        return try await publicClient.execute(request)
    }

    private func parseSummary(from dict: [String: Any]) -> NewsArticleSummary? {
        guard let id = JSONExtract.string(dict, keys: ["id", "newsId"]),
              let title = JSONExtract.string(dict, keys: ["title", "tieuDe"])
        else {
            return nil
        }

        let rawExcerpt = JSONExtract.string(dict, keys: ["excerpt", "summary", "shortDescription", "description"])
            ?? JSONExtract.string(dict, keys: ["content"])
        let cleanedExcerpt = rawExcerpt.map(stripHTMLTags).flatMap { $0.isEmpty ? nil : $0 }

        let thumbnail = JSONExtract.string(dict, keys: ["thumbnailUrl", "thumbnail", "imageUrl"])
            .flatMap(resolveURL)
        return NewsArticleSummary(
            id: id,
            title: title,
            excerpt: cleanedExcerpt,
            categoryID: JSONExtract.string(dict, keys: ["categoryId", "categoryID"]),
            categoryName: JSONExtract.string(dict, keys: ["categoryName"]),
            publishedAt: JSONExtract.date(
                dict,
                keys: ["publishedAt", "displayDate", "createdAt", "createdDate", "date"]
            ) ?? Date(),
            thumbnailURL: thumbnail,
            slug: JSONExtract.string(dict, keys: ["slug", "alias"]),
            isPinned: JSONExtract.bool(dict, keys: ["isPinned", "pinned", "isFeatured"]) ?? false
        )
    }

    private func resolveURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let absolute = URL(string: trimmed), absolute.scheme != nil {
            return absolute
        }
        let path = trimmed.hasPrefix("/") ? String(trimmed.dropFirst()) : trimmed
        if path.lowercased().hasPrefix("media/") {
            return environment.mediaBaseURL.appending(path: path)
        }
        return environment.portalBaseURL.appending(path: path)
    }

    private func stripHTMLTags(_ html: String) -> String {
        let withoutTags = html
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        return decodeHTMLEntities(withoutTags)
            .replacingOccurrences(of: "[\\s\\u00A0]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func decodeHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let pattern = #/&(#x[0-9A-Fa-f]+|#[0-9]+|[A-Za-z][A-Za-z0-9]+);/#
        var result = ""
        result.reserveCapacity(text.count)
        var cursor = text.startIndex

        for match in text.matches(of: pattern) {
            result.append(contentsOf: text[cursor..<match.range.lowerBound])
            let token = String(match.output.1)
            if let decoded = decodeSingleHTMLEntity(token) {
                result.append(decoded)
            } else {
                result.append(contentsOf: text[match.range])
            }
            cursor = match.range.upperBound
        }

        result.append(contentsOf: text[cursor..<text.endIndex])
        return result
    }

    private func decodeSingleHTMLEntity(_ token: String) -> String? {
        if token.hasPrefix("#x") || token.hasPrefix("#X") {
            guard let codePoint = UInt32(token.dropFirst(2), radix: 16),
                  let scalar = UnicodeScalar(codePoint)
            else {
                return nil
            }
            return String(scalar)
        }
        if token.hasPrefix("#") {
            guard let codePoint = UInt32(token.dropFirst(), radix: 10),
                  let scalar = UnicodeScalar(codePoint)
            else {
                return nil
            }
            return String(scalar)
        }
        return Self.namedHTMLEntities[token]
    }
}
