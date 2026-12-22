import Foundation
import VAUCore

public struct NewsEndpoints: Sendable {
    private static let pathSegmentAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
    )

    public let environment: AppEnvironment
    public let client: AuthenticatedHTTPClient

    public init(
        environment: AppEnvironment = .production,
        client: AuthenticatedHTTPClient
    ) {
        self.environment = environment
        self.client = client
    }

    public func fetchCategories() async throws -> [NewsCategory] {
        let request = try HTTPRequest.make(
            baseURL: environment.bffBaseURL,
            path: "/api/news/category",
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)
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
            let slug = JSONExtract.string(dict, keys: ["slug", "code"]) ?? id
            let title = JSONExtract.string(dict, keys: ["name", "title", "categoryName"]) ?? slug
            let matchedStandard = NewsCategory.allStandard.first {
                $0.id == id || $0.slug == slug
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
        var queryItems = [
            URLQueryItem(name: "pageNumber", value: "\(max(1, pageNumber))"),
            URLQueryItem(name: "pageSize", value: "\(max(1, pageSize))"),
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
            baseURL: environment.bffBaseURL,
            path: "/api/news",
            queryItems: queryItems,
            headers: ["Accept": "application/json"]
        )
        let response = try await client.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)

        if let list = payload as? [[String: Any]] {
            let summaries = list.compactMap(parseSummary)
            return NewsPage(
                items: summaries,
                pageNumber: pageNumber,
                pageSize: pageSize,
                totalItems: summaries.count,
                totalPages: summaries.isEmpty ? 0 : 1
            )
        }

        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object or array for news list")
        }

        let itemObjects = JSONExtract.objectArray(dict, keys: ["items", "news", "records", "data"]) ?? []
        let summaries = itemObjects.compactMap(parseSummary)
        let totalItems = JSONExtract.int(dict, keys: ["totalItems", "totalCount", "total"]) ?? summaries.count
        let resolvedPageSize = JSONExtract.int(dict, keys: ["pageSize"]) ?? pageSize
        let computedPages = resolvedPageSize > 0 ? Int(ceil(Double(totalItems) / Double(resolvedPageSize))) : 1
        let totalPages = JSONExtract.int(dict, keys: ["totalPages"]) ?? computedPages

        return NewsPage(
            items: summaries,
            pageNumber: JSONExtract.int(dict, keys: ["pageNumber", "page"]) ?? pageNumber,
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
            baseURL: environment.bffBaseURL,
            path: "/api/news/\(encoded)",
            headers: ["Accept": "application/json"]
        )

        let response = try await client.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for news detail")
        }

        let id = JSONExtract.string(dict, keys: ["id", "newsId"]) ?? trimmed
        let title = JSONExtract.string(dict, keys: ["title", "tieuDe"]) ?? ""
        let html = JSONExtract.string(dict, keys: ["content", "htmlContent", "body"]) ?? ""
        let plain = JSONExtract.string(dict, keys: ["plainTextContent", "summary", "excerpt"])
            ?? stripHTMLTags(html)
        let shareURL = JSONExtract.string(dict, keys: ["shareUrl", "url"]).flatMap(URL.init(string:))
            ?? environment.portalBaseURL.appending(path: "news-share/\(id)")

        let attachments = (JSONExtract.objectArray(dict, keys: ["attachments", "files"]) ?? [])
            .enumerated()
            .compactMap { index, item -> NewsAttachment? in
                guard let urlString = JSONExtract.string(item, keys: ["fileUrl", "url", "downloadUrl"]),
                      let fileURL = resolveURL(urlString)
                else {
                    return nil
                }
                return NewsAttachment(
                    id: JSONExtract.string(item, keys: ["id"]) ?? "att-\(index + 1)",
                    fileName: JSONExtract.string(item, keys: ["fileName", "name"]) ?? fileURL.lastPathComponent,
                    fileURL: fileURL,
                    fileSizeBytes: JSONExtract.int(item, keys: ["fileSize", "fileSizeBytes", "size"]).map(Int64.init),
                    mimeType: JSONExtract.string(item, keys: ["mimeType", "contentType"])
                )
            }

        let related = (JSONExtract.objectArray(dict, keys: ["relatedNews", "relatedArticles"]) ?? [])
            .compactMap(parseSummary)

        return NewsArticleDetail(
            id: id,
            title: title,
            categoryID: JSONExtract.string(dict, keys: ["categoryId", "categoryID"]),
            categoryName: JSONExtract.string(dict, keys: ["categoryName"]),
            publishedAt: JSONExtract.date(dict, keys: ["publishedAt", "createdAt", "updatedAt"]) ?? Date(),
            htmlContent: html,
            plainTextContent: plain,
            shareURL: shareURL,
            attachments: attachments,
            relatedArticles: related
        )
    }

    private func parseSummary(from dict: [String: Any]) -> NewsArticleSummary? {
        guard let id = JSONExtract.string(dict, keys: ["id", "newsId"]),
              let title = JSONExtract.string(dict, keys: ["title", "tieuDe"])
        else {
            return nil
        }

        let thumbnail = JSONExtract.string(dict, keys: ["thumbnailUrl", "thumbnail", "imageUrl"])
            .flatMap(resolveURL)
        return NewsArticleSummary(
            id: id,
            title: title,
            excerpt: JSONExtract.string(dict, keys: ["excerpt", "summary", "shortDescription"]),
            categoryID: JSONExtract.string(dict, keys: ["categoryId", "categoryID"]),
            categoryName: JSONExtract.string(dict, keys: ["categoryName"]),
            publishedAt: JSONExtract.date(dict, keys: ["publishedAt", "createdAt", "date"]) ?? Date(),
            thumbnailURL: thumbnail,
            slug: JSONExtract.string(dict, keys: ["slug"]),
            isPinned: JSONExtract.bool(dict, keys: ["isPinned", "pinned"]) ?? false
        )
    }

    private func resolveURL(_ raw: String) -> URL? {
        if let absolute = URL(string: raw), absolute.scheme != nil {
            return absolute
        }
        let path = raw.hasPrefix("/") ? String(raw.dropFirst()) : raw
        return environment.portalBaseURL.appending(path: path)
    }

    private func stripHTMLTags(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
