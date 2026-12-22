import Foundation
import VAUCore

public enum LibraryEndpointError: Error, LocalizedError, Equatable, Sendable {
    case invalidBookID
    case invalidMobilePath(String)
    case invalidReadSession
    case invalidReadEndResponse
    case invalidDuration(Int)
    case invalidPDFPayload
    case pdfTooLarge(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidBookID: "Mã tài liệu không hợp lệ."
        case let .invalidMobilePath(path): "Đường dẫn đọc tài liệu không hợp lệ (\(path))."
        case .invalidReadSession: "Không thể khởi tạo phiên đọc tài liệu."
        case .invalidReadEndResponse: "Không thể ghi nhận kết thúc phiên đọc."
        case let .invalidDuration(seconds): "Thời lượng phiên đọc không hợp lệ (\(seconds)s)."
        case .invalidPDFPayload: "Tệp PDF trả về không hợp lệ."
        case let .pdfTooLarge(bytes):
            "Tệp PDF vượt quá dung lượng cho phép (\(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)))."
        }
    }
}

public struct LibraryEndpoints: Sendable {
    public static let defaultPageSize = 12
    public static let pdfChunkSize = 2 * 1024 * 1024
    public static let maxPDFSizeBytes = 600 * 1024 * 1024
    private static let maxParallelRangeWorkers = 4

    private static let pdfMagic = Data([0x25, 0x50, 0x44, 0x46, 0x2D]) // "%PDF-"
    private static let pathSegmentAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
    )

    private actor WebSessionLatch {
        private var preferProductionWeb = false

        func prefersProductionWeb() -> Bool {
            preferProductionWeb
        }

        func markProductionWebPreferred() {
            preferProductionWeb = true
        }
    }

    private final class StreamNoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private static let streamingSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 900
        config.httpMaximumConnectionsPerHost = 6
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    private static let streamNoRedirectDelegate = StreamNoRedirectDelegate()

    private struct StartReadBody: Encodable {
        let viewMode: String
    }

    private struct EndReadBody: Encodable {
        let sessionId: String
        let durationSeconds: Int
        let viewMode: String
    }

    public typealias LibraryCookieProvider = @Sendable (_ forceRefresh: Bool) async throws -> String?

    public let environment: AppEnvironment
    public let publicClient: HTTPClient
    public let mobileClient: AuthenticatedHTTPClient
    public let libraryCookieProvider: LibraryCookieProvider?
    private let webSessionLatch: WebSessionLatch

    public init(
        environment: AppEnvironment = .production,
        publicClient: HTTPClient,
        mobileClient: AuthenticatedHTTPClient,
        libraryCookieProvider: LibraryCookieProvider? = nil
    ) {
        self.environment = environment
        self.publicClient = publicClient
        self.mobileClient = mobileClient
        self.libraryCookieProvider = libraryCookieProvider
        self.webSessionLatch = WebSessionLatch()
    }

    /// Pre-warms the production library.vau.edu.vn SSO cookie without throwing on transient errors.
    public func warmProductionWebSession() async {
        guard let provider = libraryCookieProvider else { return }
        _ = try? await provider(false)
    }

    /// Public unauthenticated catalog request matching BookApi.getPage (pageSize=12, onlyPublished=true).
    public func fetchBooks(
        page: Int = 1,
        pageSize: Int = defaultPageSize,
        search: String? = nil
    ) async throws -> LibraryPage {
        let safePage = max(1, page)
        let safePageSize = max(1, pageSize)
        var queryItems = [
            URLQueryItem(name: "page", value: "\(safePage)"),
            URLQueryItem(name: "pageSize", value: "\(safePageSize)"),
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

        let payload: Any
        do {
            (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        } catch BFFDecodeError.missingDataField {
            return LibraryPage(items: [], page: safePage, pageSize: safePageSize, totalCount: 0, totalPages: 0)
        }

        if let list = payload as? [[String: Any]] {
            let books = list.compactMap(parseBook)
            let firstItemTotal = list.first.flatMap { JSONExtract.int($0, keys: ["totalCount", "totalItems"]) }
            let totalCount = max(firstItemTotal ?? books.count, books.count)
            let totalPages = totalCount == 0 ? 0 : Int(ceil(Double(totalCount) / Double(safePageSize)))
            return LibraryPage(
                items: books,
                page: safePage,
                pageSize: safePageSize,
                totalCount: totalCount,
                totalPages: totalPages
            )
        }

        guard let dict = payload as? [String: Any] else {
            throw BFFDecodeError.decodingFailed("Expected object or array for library page")
        }

        let itemObjects = JSONExtract.objectArray(dict, keys: ["items", "books", "data"]) ?? []
        let books = itemObjects.compactMap(parseBook)
        let resolvedPageSize = max(1, JSONExtract.int(dict, keys: ["pageSize"]) ?? safePageSize)
        let totalCount = JSONExtract.int(dict, keys: ["totalCount", "totalItems"]) ?? books.count
        let computedPages = totalCount == 0 ? 0 : Int(ceil(Double(totalCount) / Double(resolvedPageSize)))

        return LibraryPage(
            items: books,
            page: JSONExtract.int(dict, keys: ["page"]) ?? safePage,
            pageSize: resolvedPageSize,
            totalCount: totalCount,
            totalPages: JSONExtract.int(dict, keys: ["totalPages"]) ?? computedPages
        )
    }

    public func startReadSession(
        bookID: String,
        now: Date = Date()
    ) async throws -> LibraryReadSession {
        let encodedID = try encodeBookID(bookID)
        if libraryCookieProvider != nil, await webSessionLatch.prefersProductionWeb() {
            return try await startProductionWebReadSession(bookID: bookID, encodedID: encodedID, now: now)
        }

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

        let response: HTTPResponse
        do {
            response = try await mobileClient.execute(request)
        } catch let httpError as HTTPError {
            if case let .httpStatus(code, _, _) = httpError, code == 401, libraryCookieProvider != nil {
                await webSessionLatch.markProductionWebPreferred()
                return try await startProductionWebReadSession(bookID: bookID, encodedID: encodedID, now: now)
            }
            throw httpError
        }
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
        guard session.isValidSession else {
            throw LibraryEndpointError.invalidReadSession
        }

        if session.isWebSession {
            return try await fetchProductionWebPDFData(session: session)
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
            let message = HTTPClient.extractServerMessage(from: probeResponse.body)
            throw HTTPError.httpStatus(code: probeResponse.statusCode, message: message, body: probeResponse.body)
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

    /// Streams a PDF directly to a local file on disk with live byte progress and minimal peak RAM.
    public func fetchPDFFile(
        bookID: String,
        session: LibraryReadSession,
        destinationURL: URL,
        onProgress: (@Sendable (LibraryDownloadProgress) -> Void)? = nil
    ) async throws {
        guard session.isValidSession else {
            throw LibraryEndpointError.invalidReadSession
        }

        if session.isWebSession, publicClient.transport is URLSessionHTTPTransport {
            try await streamProductionWebPDFToFile(
                session: session,
                destinationURL: destinationURL,
                onProgress: onProgress
            )
            return
        }

        let data = try await fetchPDFData(bookID: bookID, session: session)
        onProgress?(LibraryDownloadProgress(bytesReceived: Int64(data.count), expectedBytes: Int64(data.count)))
        try data.write(to: destinationURL, options: .atomic)
    }

    public func fetchTableOfContents(
        bookID: String
    ) async throws -> (source: LibraryTOCSource, items: [LibraryTOCItem]) {
        let encodedID = try encodeBookID(bookID)
        if libraryCookieProvider != nil, await webSessionLatch.prefersProductionWeb() {
            return try await fetchProductionWebTOC(encodedID: encodedID)
        }

        let request = try makeMobileRequest(
            relativePath: "/api/mobile/books/\(encodedID)/table-of-contents",
            method: .get,
            headers: ["Accept": "application/json"]
        )
        let response: HTTPResponse
        do {
            response = try await mobileClient.execute(request)
        } catch let httpError as HTTPError {
            if case let .httpStatus(code, _, _) = httpError, code == 401, libraryCookieProvider != nil {
                await webSessionLatch.markProductionWebPreferred()
                return try await fetchProductionWebTOC(encodedID: encodedID)
            }
            throw httpError
        }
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
        let preferWeb = await webSessionLatch.prefersProductionWeb()
        if (trimmedSession.hasPrefix("web-") || preferWeb),
           libraryCookieProvider != nil
        {
            return try await endProductionWebReadSession(
                encodedID: encodedID,
                sessionID: trimmedSession,
                durationSeconds: durationSeconds
            )
        }

        let request = try makeMobileRequest(
            relativePath: "/api/mobile/books/\(encodedID)/read/end",
            method: .post,
            headers: [
                "Content-Type": "application/json",
                "Accept": "application/json",
            ],
            body: body
        )

        let response: HTTPResponse
        do {
            response = try await mobileClient.execute(request)
        } catch let httpError as HTTPError {
            if case let .httpStatus(code, _, _) = httpError, code == 401, libraryCookieProvider != nil {
                return try await endProductionWebReadSession(
                    encodedID: encodedID,
                    sessionID: trimmedSession,
                    durationSeconds: durationSeconds
                )
            }
            throw httpError
        }
        let (payload, _) = try BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body)
        guard let dict = payload as? [String: Any],
              JSONExtract.bool(dict, keys: ["success"]) == true,
              let isUnique = dict["isUnique"] as? Bool
        else {
            throw LibraryEndpointError.invalidReadEndResponse
        }
        return isUnique
    }

    // MARK: - Production library.vau.edu.vn SSO Cookie Fallback

    private func startProductionWebReadSession(
        bookID: String,
        encodedID: String,
        now: Date
    ) async throws -> LibraryReadSession {
        let body = try HTTPRequest.jsonBody(StartReadBody(viewMode: "web"))
        let response = try await executeProductionWebRequest(
            relativePath: "/api/books/\(encodedID)/read",
            method: .post,
            headers: [
                "Content-Type": "application/json",
                "Accept": "application/json",
            ],
            body: body
        )
        guard response.isSuccess else {
            let message = HTTPClient.extractServerMessage(from: response.body)
            throw HTTPError.httpStatus(code: response.statusCode, message: message, body: response.body)
        }

        var sessionID = "web-\(encodedID)-\(Int(now.timeIntervalSince1970))"
        if !response.body.isEmpty,
           let (payload, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body),
           let dict = payload as? [String: Any],
           let serverSession = JSONExtract.string(dict, keys: ["sessionId", "session_id", "id"])
        {
            sessionID = serverSession
        }

        return LibraryReadSession(
            bookID: bookID.trimmingCharacters(in: .whitespacesAndNewlines),
            sessionID: sessionID,
            viewMode: "web",
            filePath: "/api/books/\(encodedID)/file",
            startedAt: now
        )
    }

    private func fetchProductionWebPDFData(session: LibraryReadSession) async throws -> Data {
        let probeResponse = try await executeProductionWebRequest(
            relativePath: session.filePath,
            method: .get,
            headers: [
                "Accept": "application/pdf",
                "Accept-Encoding": "identity",
                "Range": "bytes=0-4",
            ]
        )

        if probeResponse.statusCode == 416 || probeResponse.statusCode == 400 {
            let fullResponse = try await executeProductionWebRequest(
                relativePath: session.filePath,
                method: .get,
                headers: [
                    "Accept": "application/pdf",
                    "Accept-Encoding": "identity",
                ]
            )
            return try validateFullPDFResponse(fullResponse)
        }

        guard probeResponse.statusCode == 206 || probeResponse.statusCode == 200 else {
            let message = HTTPClient.extractServerMessage(from: probeResponse.body)
            throw HTTPError.httpStatus(code: probeResponse.statusCode, message: message, body: probeResponse.body)
        }

        if let contentType = probeResponse.headerValue("Content-Type")?.lowercased(),
           !contentType.hasPrefix("application/pdf"),
           !contentType.hasPrefix("application/octet-stream")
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
            let fullResponse = try await executeProductionWebRequest(
                relativePath: session.filePath,
                method: .get,
                headers: [
                    "Accept": "application/pdf",
                    "Accept-Encoding": "identity",
                ]
            )
            return try validateFullPDFResponse(fullResponse)
        }

        guard totalLength <= Self.maxPDFSizeBytes else {
            throw LibraryEndpointError.pdfTooLarge(totalLength)
        }

        let remainingStart = probeResponse.body.count
        if remainingStart >= totalLength {
            return probeResponse.body
        }

        var ranges: [(index: Int, start: Int, end: Int)] = []
        var offset = remainingStart
        var index = 0
        while offset < totalLength {
            let chunkEnd = min(offset + Self.pdfChunkSize - 1, totalLength - 1)
            ranges.append((index: index, start: offset, end: chunkEnd))
            offset = chunkEnd + 1
            index += 1
        }

        var chunks = Array(repeating: Data(), count: ranges.count)
        try await withThrowingTaskGroup(of: (Int, Data).self) { group in
            var nextIndex = 0
            let initialCount = min(Self.maxParallelRangeWorkers, ranges.count)
            for _ in 0..<initialCount {
                let item = ranges[nextIndex]
                nextIndex += 1
                group.addTask {
                    let chunkResponse = try await executeProductionWebRequest(
                        relativePath: session.filePath,
                        method: .get,
                        headers: [
                            "Accept": "application/pdf",
                            "Accept-Encoding": "identity",
                            "Range": "bytes=\(item.start)-\(item.end)",
                        ]
                    )
                    guard chunkResponse.statusCode == 206 || chunkResponse.statusCode == 200,
                          !chunkResponse.body.isEmpty
                    else {
                        throw LibraryEndpointError.invalidPDFPayload
                    }
                    return (item.index, chunkResponse.body)
                }
            }

            while let (chunkIdx, chunkData) = try await group.next() {
                chunks[chunkIdx] = chunkData
                if nextIndex < ranges.count {
                    let item = ranges[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        let chunkResponse = try await executeProductionWebRequest(
                            relativePath: session.filePath,
                            method: .get,
                            headers: [
                                "Accept": "application/pdf",
                                "Accept-Encoding": "identity",
                                "Range": "bytes=\(item.start)-\(item.end)",
                            ]
                        )
                        guard chunkResponse.statusCode == 206 || chunkResponse.statusCode == 200,
                              !chunkResponse.body.isEmpty
                        else {
                            throw LibraryEndpointError.invalidPDFPayload
                        }
                        return (item.index, chunkResponse.body)
                    }
                }
            }
        }

        var buffer = Data()
        buffer.reserveCapacity(totalLength)
        buffer.append(probeResponse.body)
        for chunk in chunks {
            buffer.append(chunk)
        }
        return buffer
    }

    private final class PDFStreamToFileTask: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let destinationURL: URL
        private let maxBytes: Int64
        private let onProgress: (@Sendable (LibraryDownloadProgress) -> Void)?
        private let lock = NSLock()

        private var continuation: CheckedContinuation<Int, Error>?
        private var fileHandle: FileHandle?
        private var statusCode: Int = 0
        private var contentType: String?
        private var redirectLocation: String?
        private var expectedBytes: Int64?
        private var receivedBytes: Int64 = 0
        private var lastReportedBytes: Int64 = 0
        private var lastReportTime = ContinuousClock.now
        private var headerProbe = Data()
        private var errorBody = Data()
        private var isStreamingPDF = false
        private var didFinish = false

        init(
            destinationURL: URL,
            maxBytes: Int64,
            onProgress: (@Sendable (LibraryDownloadProgress) -> Void)?
        ) {
            self.destinationURL = destinationURL
            self.maxBytes = maxBytes
            self.onProgress = onProgress
        }

        func run(request: URLRequest, session: URLSession) async throws -> (statusCode: Int, redirectLocation: String?, errorBody: Data) {
            let task = session.dataTask(with: request)
            task.delegate = self

            let status = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Int, Error>) in
                    lock.withLock {
                        self.continuation = cont
                    }
                    task.resume()
                }
            } onCancel: {
                task.cancel()
            }

            let (location, errData) = lock.withLock {
                (redirectLocation, errorBody)
            }
            return (status, location, errData)
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            lock.lock()
            statusCode = response.statusCode
            redirectLocation = response.value(forHTTPHeaderField: "Location")
            lock.unlock()
            completionHandler(nil)
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
        ) {
            guard let http = response as? HTTPURLResponse else {
                complete(with: .failure(HTTPError.nonHTTPResponse), cleanupFile: true)
                completionHandler(.cancel)
                return
            }

            lock.lock()
            statusCode = http.statusCode
            contentType = http.value(forHTTPHeaderField: "Content-Type")?.lowercased()
            expectedBytes = http.expectedContentLength > 0 ? http.expectedContentLength : nil
            let expected = expectedBytes
            let ctype = contentType
            lock.unlock()

            if (300..<400).contains(http.statusCode) {
                completionHandler(.allow)
                return
            }

            if !(200..<300).contains(http.statusCode) {
                completionHandler(.allow)
                return
            }

            if let ctype,
               !ctype.hasPrefix("application/pdf"),
               !ctype.hasPrefix("application/octet-stream")
            {
                complete(with: .failure(LibraryEndpointError.invalidPDFPayload), cleanupFile: true)
                completionHandler(.cancel)
                return
            }

            if let expected, expected > maxBytes {
                complete(with: .failure(LibraryEndpointError.pdfTooLarge(Int(expected))), cleanupFile: true)
                completionHandler(.cancel)
                return
            }

            let fileManager = FileManager.default
            if fileManager.fileExists(atPath: destinationURL.path) {
                try? fileManager.removeItem(at: destinationURL)
            }
            guard fileManager.createFile(atPath: destinationURL.path, contents: nil),
                  let handle = try? FileHandle(forWritingTo: destinationURL)
            else {
                complete(with: .failure(HTTPError.transportError("Cannot create PDF staging file")), cleanupFile: true)
                completionHandler(.cancel)
                return
            }

            lock.lock()
            fileHandle = handle
            isStreamingPDF = true
            lock.unlock()

            onProgress?(LibraryDownloadProgress(bytesReceived: 0, expectedBytes: expected))
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            lock.lock()
            if didFinish {
                lock.unlock()
                return
            }
            guard isStreamingPDF, let handle = fileHandle else {
                if errorBody.count < 4096 {
                    errorBody.append(data.prefix(4096 - errorBody.count))
                }
                lock.unlock()
                return
            }

            if headerProbe.count < LibraryEndpoints.pdfMagic.count {
                let needed = LibraryEndpoints.pdfMagic.count - headerProbe.count
                headerProbe.append(data.prefix(needed))
                if headerProbe.count == LibraryEndpoints.pdfMagic.count && headerProbe != LibraryEndpoints.pdfMagic {
                    lock.unlock()
                    dataTask.cancel()
                    complete(with: .failure(LibraryEndpointError.invalidPDFPayload), cleanupFile: true)
                    return
                }
            }

            receivedBytes += Int64(data.count)
            let total = receivedBytes
            let expected = expectedBytes
            let shouldReport: Bool
            let now = ContinuousClock.now
            if total - lastReportedBytes >= 131_072 || (now - lastReportTime) >= .milliseconds(75) {
                lastReportedBytes = total
                lastReportTime = now
                shouldReport = true
            } else {
                shouldReport = false
            }
            lock.unlock()

            if total > maxBytes {
                dataTask.cancel()
                complete(with: .failure(LibraryEndpointError.pdfTooLarge(Int(total))), cleanupFile: true)
                return
            }

            do {
                try handle.write(contentsOf: data)
            } catch {
                dataTask.cancel()
                complete(with: .failure(HTTPError.transportError(error.localizedDescription)), cleanupFile: true)
                return
            }

            if shouldReport {
                onProgress?(LibraryDownloadProgress(bytesReceived: total, expectedBytes: expected))
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let error {
                let nsError = error as NSError
                if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                    complete(with: .failure(CancellationError()), cleanupFile: true)
                } else {
                    complete(with: .failure(HTTPError.transportError(error.localizedDescription)), cleanupFile: true)
                }
                return
            }

            lock.lock()
            let code = statusCode
            let streaming = isStreamingPDF
            let probe = headerProbe
            let total = receivedBytes
            let expected = expectedBytes
            lock.unlock()

            if streaming {
                guard probe == LibraryEndpoints.pdfMagic else {
                    complete(with: .failure(LibraryEndpointError.invalidPDFPayload), cleanupFile: true)
                    return
                }
                onProgress?(LibraryDownloadProgress(bytesReceived: total, expectedBytes: expected ?? total))
                complete(with: .success(code), cleanupFile: false)
            } else {
                complete(with: .success(code), cleanupFile: true)
            }
        }

        private func complete(with result: Result<Int, Error>, cleanupFile: Bool) {
            lock.lock()
            if didFinish {
                lock.unlock()
                return
            }
            didFinish = true
            let handle = fileHandle
            fileHandle = nil
            let cont = continuation
            continuation = nil
            lock.unlock()

            try? handle?.close()
            if cleanupFile {
                try? FileManager.default.removeItem(at: destinationURL)
            }
            cont?.resume(with: result)
        }
    }

    /// Streams a production library PDF directly to disk in native CFNetwork chunks over a single HTTP/2
    /// connection so 300+ page books run at full wire speed with minimal CPU and zero 50+ MB RAM copy.
    private func streamProductionWebPDFToFile(
        session: LibraryReadSession,
        destinationURL: URL,
        onProgress: (@Sendable (LibraryDownloadProgress) -> Void)?
    ) async throws {
        guard let provider = libraryCookieProvider else {
            throw HTTPError.httpStatus(code: 401, message: "Unauthorized", body: Data())
        }
        guard session.filePath.hasPrefix("/api/books/"),
              URLComponents(string: session.filePath)?.scheme == nil
        else {
            throw LibraryEndpointError.invalidMobilePath(session.filePath)
        }

        let origin = environment.libraryWebBaseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let baseRequest = try HTTPRequest.make(
            baseURL: environment.libraryWebBaseURL,
            path: session.filePath,
            method: .get,
            headers: [
                "Accept": "application/pdf",
                "Origin": origin,
                "Referer": "\(origin)/",
            ],
            timeoutInterval: 30,
            followRedirects: false
        )

        func download(cookieHeader: String) async throws -> (statusCode: Int, redirectLocation: String?, errorBody: Data) {
            var urlRequest = URLRequest(url: baseRequest.url)
            urlRequest.httpMethod = "GET"
            urlRequest.timeoutInterval = 30
            urlRequest.httpShouldHandleCookies = false
            for (name, value) in baseRequest.headers {
                urlRequest.setValue(value, forHTTPHeaderField: name)
            }
            urlRequest.setValue(cookieHeader, forHTTPHeaderField: "Cookie")

            let streamTask = PDFStreamToFileTask(
                destinationURL: destinationURL,
                maxBytes: Int64(Self.maxPDFSizeBytes),
                onProgress: onProgress
            )
            return try await streamTask.run(request: urlRequest, session: Self.streamingSession)
        }

        guard let initialCookie = try await provider(false),
              !initialCookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw HTTPError.httpStatus(code: 401, message: "Unauthorized", body: Data())
        }

        var outcome = try await download(cookieHeader: initialCookie)
        if outcome.statusCode == 401 {
            guard let refreshedCookie = try await provider(true),
                  !refreshedCookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                throw HTTPError.httpStatus(code: 401, message: "Unauthorized", body: Data())
            }
            outcome = try await download(cookieHeader: refreshedCookie)
        }

        if (300..<400).contains(outcome.statusCode) {
            throw HTTPError.redirectBlocked(
                statusCode: outcome.statusCode,
                location: outcome.redirectLocation
            )
        }
        guard (200..<300).contains(outcome.statusCode) else {
            let message = HTTPClient.extractServerMessage(from: outcome.errorBody)
            throw HTTPError.httpStatus(code: outcome.statusCode, message: message, body: outcome.errorBody)
        }
    }

    private func validateFullPDFResponse(_ response: HTTPResponse) throws -> Data {
        guard response.isSuccess else {
            let message = HTTPClient.extractServerMessage(from: response.body)
            throw HTTPError.httpStatus(code: response.statusCode, message: message, body: response.body)
        }
        guard response.body.starts(with: Self.pdfMagic) else {
            throw LibraryEndpointError.invalidPDFPayload
        }
        guard response.body.count <= Self.maxPDFSizeBytes else {
            throw LibraryEndpointError.pdfTooLarge(response.body.count)
        }
        return response.body
    }

    private func fetchProductionWebTOC(
        encodedID: String
    ) async throws -> (source: LibraryTOCSource, items: [LibraryTOCItem]) {
        let response = try await executeProductionWebRequest(
            relativePath: "/api/books/\(encodedID)/table-of-contents",
            method: .get,
            headers: ["Accept": "application/json"]
        )
        guard response.isSuccess else {
            let message = HTTPClient.extractServerMessage(from: response.body)
            throw HTTPError.httpStatus(code: response.statusCode, message: message, body: response.body)
        }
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

    private func endProductionWebReadSession(
        encodedID: String,
        sessionID: String,
        durationSeconds: Int
    ) async throws -> Bool {
        let body = try HTTPRequest.jsonBody(
            EndReadBody(sessionId: sessionID, durationSeconds: durationSeconds, viewMode: "web")
        )
        let response = try await executeProductionWebRequest(
            relativePath: "/api/books/\(encodedID)/read/end",
            method: .post,
            headers: [
                "Content-Type": "application/json",
                "Accept": "application/json",
            ],
            body: body
        )
        guard response.isSuccess else {
            let message = HTTPClient.extractServerMessage(from: response.body)
            throw HTTPError.httpStatus(code: response.statusCode, message: message, body: response.body)
        }
        if let (payload, _) = try? BFFEnvelopeDecoder.unwrapPayloadObject(from: response.body),
           let dict = payload as? [String: Any],
           let isUnique = dict["isUnique"] as? Bool
        {
            return isUnique
        }
        return true
    }

    private func executeProductionWebRequest(
        relativePath: String,
        method: HTTPMethod,
        headers: [String: String],
        body: Data? = nil
    ) async throws -> HTTPResponse {
        guard let provider = libraryCookieProvider else {
            throw HTTPError.httpStatus(code: 401, message: "Unauthorized", body: Data())
        }
        guard relativePath.hasPrefix("/api/books/"),
              URLComponents(string: relativePath)?.scheme == nil
        else {
            throw LibraryEndpointError.invalidMobilePath(relativePath)
        }

        let origin = environment.libraryWebBaseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        func send(cookieHeader: String) async throws -> HTTPResponse {
            var merged = headers
            merged["Cookie"] = cookieHeader
            merged["Origin"] = origin
            merged["Referer"] = "\(origin)/"
            let request = try HTTPRequest.make(
                baseURL: environment.libraryWebBaseURL,
                path: relativePath,
                method: method,
                headers: merged,
                body: body,
                followRedirects: false
            )
            return try await publicClient.executeRaw(request)
        }

        guard let initialCookie = try await provider(false),
              !initialCookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw HTTPError.httpStatus(code: 401, message: "Unauthorized", body: Data())
        }

        let firstResponse = try await send(cookieHeader: initialCookie)
        guard firstResponse.statusCode == 401 else {
            return firstResponse
        }

        guard let refreshedCookie = try await provider(true),
              !refreshedCookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return firstResponse
        }
        return try await send(cookieHeader: refreshedCookie)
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

        let coverList = (dict["coverUrls"] as? [String])?
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty } ?? []
        let primaryIndex = JSONExtract.int(dict, keys: ["primaryCoverIndex"])
        let indexedCover = primaryIndex.flatMap { idx in
            coverList.indices.contains(idx) ? coverList[idx] : nil
        }
        let coverRaw = JSONExtract.string(dict, keys: ["coverUrl", "coverURL"])
            ?? indexedCover
            ?? coverList.first
        let coverURL = coverRaw.flatMap { raw -> URL? in
            if let direct = URL(string: raw), direct.scheme != nil {
                return resolveLiveCoverURL(direct)
            }
            let path = raw.hasPrefix("/") ? String(raw.dropFirst()) : raw
            return environment.libraryWebBaseURL.appending(path: path)
        }

        let physicalDescription = JSONExtract.string(dict, keys: ["physicalDescription"])
        let pageCount = JSONExtract.int(dict, keys: ["pageCount", "totalPages", "pages"])
            ?? physicalDescription.flatMap(parsePageCount(fromPhysicalDescription:))

        return LibraryBook(
            id: id,
            title: title,
            author: JSONExtract.string(dict, keys: ["author"]),
            publisher: JSONExtract.string(dict, keys: ["publisher"]),
            publicationYear: JSONExtract.int(dict, keys: ["publicationYear"]),
            isbn: JSONExtract.string(dict, keys: ["isbn"]),
            location: JSONExtract.string(dict, keys: ["location"]),
            description: JSONExtract.string(dict, keys: ["description", "physicalDescription"]),
            coverURL: coverURL,
            pageCount: pageCount,
            hasPDF: JSONExtract.bool(dict, keys: ["hasPdf", "hasPDF"]) ?? true
        )
    }

    private func resolveLiveCoverURL(_ url: URL) -> URL {
        guard let devHost = environment.libraryBaseURL.host?.lowercased(),
              let prodHost = environment.libraryWebBaseURL.host?.lowercased(),
              devHost != prodHost,
              url.host?.lowercased() == devHost,
              url.path.hasPrefix("/uploads/")
        else {
            return url
        }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = environment.libraryWebBaseURL.scheme ?? url.scheme
        components?.host = environment.libraryWebBaseURL.host
        components?.port = environment.libraryWebBaseURL.port
        return components?.url ?? url
    }

    private func parsePageCount(fromPhysicalDescription raw: String) -> Int? {
        let labeledPattern = #/(\d+)\s*(?:trang|tr\b|pages?|p\b)/#.ignoresCase()
        if let match = raw.firstMatch(of: labeledPattern),
           let pages = Int(match.output.1),
           pages > 0
        {
            return pages
        }
        return nil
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
