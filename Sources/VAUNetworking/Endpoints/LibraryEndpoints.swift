import Foundation
import VAUCore

public enum LibraryEndpointError: Error, Equatable, Sendable {
    case invalidBookID
    case invalidMobilePath(String)
    case invalidReadSession
    case invalidReadEndResponse
    case invalidDuration(Int)
    case invalidPDFPayload
    case pdfTooLarge(Int)
}

public struct LibraryEndpoints: Sendable {
    public static let defaultPageSize = 12
    public static let pdfChunkSize = 262_144
    public static let maxPDFSizeBytes = 150 * 1024 * 1024

    private static let pdfMagic = Data([0x25, 0x50, 0x44, 0x46, 0x2D]) // "%PDF-"
    private static let pathSegmentAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
    )

    private struct StartReadBody: Encodable {
        let viewMode: String
    }

    private struct EndReadBody: Encodable {
        let sessionId: String
        let durationSeconds: Int
        let viewMode: String
    }

    public let environment: AppEnvironment
    public let publicClient: HTTPClient
    public let mobileClient: AuthenticatedHTTPClient

    public init(
        environment: AppEnvironment = .production,
        publicClient: HTTPClient,
        mobileClient: AuthenticatedHTTPClient
    ) {
        self.environment = environment
        self.publicClient = publicClient
        self.mobileClient = mobileClient
    }

    /// Public unauthenticated catalog request matching BookApi.getPage (pageSize=12, onlyPublished=true).
    public func fetchBooks(
        page: Int = 1,
        pageSize: Int = defaultPageSize,
        search: String? = nil
    ) async throws -> LibraryPage {
        var queryItems = [
            URLQueryItem(name: "page", value: "\(max(1, page))"),
            URLQueryItem(name: "pageSize", value: "\(max(1, pageSize))"),
            URLQueryItem(name: "onlyPublished", value: "true"),
        ]
        if let trimmedSearch = search?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedSearch.isEmpty
        {
            queryItems.append(URLQueryItem(name: "search", value: trimmedSearch))
        }

        let request = try HTTPRequest.make(
            baseURL: environment.libraryBaseURL,
            path: "/api/books",
            queryItems: queryItems,
            headers: ["Accept": "application/json"]
        )
        let response = try await publicClient.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object for library page")
        }

        let itemObjects = JSONExtract.objectArray(dict, keys: ["items", "books", "data"]) ?? []
        let books = itemObjects.compactMap(parseBook)

        return LibraryPage(
            items: books,
            page: JSONExtract.int(dict, keys: ["page"]) ?? max(1, page),
            pageSize: JSONExtract.int(dict, keys: ["pageSize"]) ?? max(1, pageSize),
            totalCount: JSONExtract.int(dict, keys: ["totalCount", "totalItems"]) ?? books.count,
            totalPages: JSONExtract.int(dict, keys: ["totalPages"]) ?? (books.isEmpty ? 0 : 1)
        )
    }

    public func startReadSession(
        bookID: String,
        now: Date = Date()
    ) async throws -> LibraryReadSession {
        let encodedID = try encodeBookID(bookID)
        let path = "/api/mobile/books/\(encodedID)/read"
        let body = try HTTPRequest.jsonBody(StartReadBody(viewMode: "native"))
        let request = try makeMobileRequest(
            relativePath: path,
            method: .post,
            headers: [
                "Content-Type": "application/json",
                "Accept": "application/json",
            ],
            body: body
        )

        let response = try await mobileClient.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            throw LibraryEndpointError.invalidReadSession
        }

        // Enforce all 4 invariants observed in LibraryReaderApi.start.
        let success = JSONExtract.bool(dict, keys: ["success"]) ?? false
        let viewMode = JSONExtract.string(dict, keys: ["viewMode"]) ?? ""
        let sessionID = JSONExtract.string(dict, keys: ["sessionId"]) ?? ""
        let fileURL = JSONExtract.string(dict, keys: ["fileUrl"]) ?? ""

        let session = LibraryReadSession(
            bookID: bookID.trimmingCharacters(in: .whitespacesAndNewlines),
            sessionID: sessionID,
            viewMode: viewMode,
            filePath: fileURL,
            startedAt: now
        )
        guard success, session.isValidNativeSession else {
            throw LibraryEndpointError.invalidReadSession
        }
        return session
    }

    /// Probes bytes=0-4 for %PDF- magic and streams PDF content in 256 KB Range chunks without redirects.
    public func fetchPDFData(
        bookID: String,
        session: LibraryReadSession
    ) async throws -> Data {
        guard session.isValidNativeSession else {
            throw LibraryEndpointError.invalidReadSession
        }

        let probeRequest = try makeMobileRequest(
            relativePath: session.filePath,
            method: .get,
            headers: [
                "Accept": "application/pdf",
                "Accept-Encoding": "identity",
                "Range": "bytes=0-4",
            ]
        )

        let probeResponse = try await mobileClient.executeRaw(probeRequest)
        guard probeResponse.statusCode == 206 || probeResponse.statusCode == 200 else {
            throw HTTPError.httpStatus(code: probeResponse.statusCode, message: nil, body: probeResponse.body)
        }

        if let contentType = probeResponse.headerValue("Content-Type")?.lowercased(),
           !contentType.hasPrefix("application/pdf")
        {
            throw LibraryEndpointError.invalidPDFPayload
        }
        guard probeResponse.body.starts(with: Self.pdfMagic) else {
            throw LibraryEndpointError.invalidPDFPayload
        }

        if probeResponse.statusCode == 200 {
            guard probeResponse.body.count <= Self.maxPDFSizeBytes else {
                throw LibraryEndpointError.pdfTooLarge(probeResponse.body.count)
            }
            return probeResponse.body
        }

        guard let contentRange = probeResponse.headerValue("Content-Range"),
              let totalLength = parseTotalBytes(fromContentRange: contentRange)
        else {
            throw LibraryEndpointError.invalidPDFPayload
        }

        guard totalLength <= Self.maxPDFSizeBytes else {
            throw LibraryEndpointError.pdfTooLarge(totalLength)
        }

        var buffer = Data()
        buffer.reserveCapacity(totalLength)
        buffer.append(probeResponse.body)

        var offset = buffer.count
        while offset < totalLength {
            let chunkEnd = min(offset + Self.pdfChunkSize - 1, totalLength - 1)
            let chunkRequest = try makeMobileRequest(
                relativePath: session.filePath,
                method: .get,
                headers: [
                    "Accept": "application/pdf",
                    "Accept-Encoding": "identity",
                    "Range": "bytes=\(offset)-\(chunkEnd)",
                ]
            )
            let chunkResponse = try await mobileClient.executeRaw(chunkRequest)
            guard chunkResponse.statusCode == 206 || chunkResponse.statusCode == 200,
                  !chunkResponse.body.isEmpty
            else {
                throw LibraryEndpointError.invalidPDFPayload
            }
            buffer.append(chunkResponse.body)
            offset = buffer.count
        }

        return buffer
    }

    public func fetchTableOfContents(
        bookID: String
    ) async throws -> (source: LibraryTOCSource, items: [LibraryTOCItem]) {
        let encodedID = try encodeBookID(bookID)
        let request = try makeMobileRequest(
            relativePath: "/api/mobile/books/\(encodedID)/table-of-contents",
            method: .get,
            headers: ["Accept": "application/json"]
        )
        let response = try await mobileClient.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any] else {
            return (.none, [])
        }

        let source = JSONExtract.string(dict, keys: ["source"])
            .flatMap(LibraryTOCSource.init(rawValue:)) ?? .none
        let rawItems = JSONExtract.objectArray(dict, keys: ["items"])
            ?? JSONExtract.objectArray(dict, keys: ["flatItems"])
            ?? []
        let items = rawItems.enumerated().map { index, item in
            parseTOCItem(from: item, fallbackID: "toc-\(index + 1)", defaultLevel: 0)
        }
        return (source, items)
    }

    public func endReadSession(
        bookID: String,
        sessionID: String,
        durationSeconds: Int
    ) async throws -> Bool {
        guard (0...LibraryReadSession.maxDurationSeconds).contains(durationSeconds) else {
            throw LibraryEndpointError.invalidDuration(durationSeconds)
        }
        let trimmedSession = sessionID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSession.isEmpty else {
            throw LibraryEndpointError.invalidReadSession
        }

        let encodedID = try encodeBookID(bookID)
        let body = try HTTPRequest.jsonBody(
            EndReadBody(sessionId: trimmedSession, durationSeconds: durationSeconds, viewMode: "native")
        )
        let request = try makeMobileRequest(
            relativePath: "/api/mobile/books/\(encodedID)/read/end",
            method: .post,
            headers: [
                "Content-Type": "application/json",
                "Accept": "application/json",
            ],
            body: body
        )

        let response = try await mobileClient.execute(request)
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any],
              JSONExtract.bool(dict, keys: ["success"]) == true,
              let isUnique = dict["isUnique"] as? Bool
        else {
            throw LibraryEndpointError.invalidReadEndResponse
        }
        return isUnique
    }

    private func makeMobileRequest(
        relativePath: String,
        method: HTTPMethod,
        headers: [String: String],
        body: Data? = nil
    ) throws -> HTTPRequest {
        // Matches LibraryMobileAuthInterceptor: relative /api/mobile/ path only, no scheme, no redirects.
        guard relativePath.hasPrefix("/api/mobile/"),
              URLComponents(string: relativePath)?.scheme == nil
        else {
            throw LibraryEndpointError.invalidMobilePath(relativePath)
        }

        return try HTTPRequest.make(
            baseURL: environment.libraryBaseURL,
            path: relativePath,
            method: method,
            headers: headers,
            body: body,
            followRedirects: false
        )
    }

    private func encodeBookID(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LibraryEndpointError.invalidBookID
        }
        return trimmed.addingPercentEncoding(withAllowedCharacters: Self.pathSegmentAllowed) ?? trimmed
    }

    private func parseBook(from dict: [String: Any]) -> LibraryBook? {
        guard let id = JSONExtract.string(dict, keys: ["id", "bookId"]),
              let title = JSONExtract.string(dict, keys: ["title"])
        else {
            return nil
        }

        let coverURL = JSONExtract.string(dict, keys: ["coverUrl", "coverURL"]).flatMap { raw -> URL? in
            if let direct = URL(string: raw), direct.scheme != nil {
                return direct
            }
            let path = raw.hasPrefix("/") ? String(raw.dropFirst()) : raw
            return environment.libraryBaseURL.appending(path: path)
        }

        return LibraryBook(
            id: id,
            title: title,
            author: JSONExtract.string(dict, keys: ["author"]),
            publisher: JSONExtract.string(dict, keys: ["publisher"]),
            publicationYear: JSONExtract.int(dict, keys: ["publicationYear"]),
            isbn: JSONExtract.string(dict, keys: ["isbn"]),
            location: JSONExtract.string(dict, keys: ["location"]),
            description: JSONExtract.string(dict, keys: ["description"]),
            coverURL: coverURL,
            pageCount: JSONExtract.int(dict, keys: ["pageCount"]),
            hasPDF: JSONExtract.bool(dict, keys: ["hasPdf", "hasPDF"]) ?? true
        )
    }

    private func parseTOCItem(
        from dict: [String: Any],
        fallbackID: String,
        defaultLevel: Int
    ) -> LibraryTOCItem {
        let level = JSONExtract.int(dict, keys: ["level", "depth"]) ?? defaultLevel
        let children = (JSONExtract.objectArray(dict, keys: ["children", "items"]) ?? [])
            .enumerated()
            .map { idx, child in
                parseTOCItem(from: child, fallbackID: "\(fallbackID)-\(idx + 1)", defaultLevel: level + 1)
            }
        return LibraryTOCItem(
            id: JSONExtract.string(dict, keys: ["id"]) ?? fallbackID,
            title: JSONExtract.string(dict, keys: ["title", "label"]) ?? "",
            pageNumber: JSONExtract.int(dict, keys: ["pageNumber", "page"]) ?? 1,
            level: level,
            children: children
        )
    }

    private func parseTotalBytes(fromContentRange header: String) -> Int? {
        let pattern = #/^bytes\s+(\d+)-(\d+)/(\d+)$/#
        guard let match = header.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: pattern) else {
            return nil
        }
        return Int(match.output.3)
    }
}
