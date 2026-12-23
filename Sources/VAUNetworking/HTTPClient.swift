import Foundation
import os

public enum HTTPMethod: String, Codable, Hashable, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case delete = "DELETE"
    case patch = "PATCH"
    case head = "HEAD"
}

public struct HTTPRequest: Equatable, Sendable {
    public let url: URL
    public let method: HTTPMethod
    public var headers: [String: String]
    public var body: Data?
    public var timeoutInterval: TimeInterval
    public var followRedirects: Bool
    public var handleCookies = true

    public init(
        url: URL,
        method: HTTPMethod = .get,
        headers: [String: String] = [:],
        body: Data? = nil,
        timeoutInterval: TimeInterval = 30,
        followRedirects: Bool = true
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
        self.timeoutInterval = timeoutInterval
        self.followRedirects = followRedirects
    }

    public func withHeader(_ name: String, value: String) -> HTTPRequest {
        var copy = self
        copy.headers[name] = value
        return copy
    }

    public static func make(
        baseURL: URL,
        path: String,
        method: HTTPMethod = .get,
        queryItems: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: Data? = nil,
        timeoutInterval: TimeInterval = 30,
        followRedirects: Bool = true
    ) throws -> HTTPRequest {
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw HTTPError.invalidURL(baseURL.absoluteString)
        }

        let basePath = components.percentEncodedPath.hasSuffix("/")
            ? String(components.percentEncodedPath.dropLast())
            : components.percentEncodedPath
        components.percentEncodedPath = basePath + normalizedPath

        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }

        guard let resolvedURL = components.url else {
            throw HTTPError.invalidURL("\(baseURL.absoluteString)\(normalizedPath)")
        }

        return HTTPRequest(
            url: resolvedURL,
            method: method,
            headers: headers,
            body: body,
            timeoutInterval: timeoutInterval,
            followRedirects: followRedirects
        )
    }

    public static func jsonBody<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }

    public static func formURLEncodedBody(_ parameters: [(String, String)]) -> Data {
        let encoded = parameters
            .map { key, value in
                "\(escapeFormComponent(key))=\(escapeFormComponent(value))"
            }
            .joined(separator: "&")
        return Data(encoded.utf8)
    }

    private static let formUnreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    private static func escapeFormComponent(_ raw: String) -> String {
        raw.addingPercentEncoding(withAllowedCharacters: formUnreserved) ?? raw
    }
}

public struct HTTPResponse: Equatable, Sendable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data
    public let url: URL?

    public init(
        statusCode: Int,
        headers: [String: String] = [:],
        body: Data = Data(),
        url: URL? = nil
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
        self.url = url
    }

    public var isSuccess: Bool {
        (200..<300).contains(statusCode)
    }

    public func headerValue(_ name: String) -> String? {
        let target = name.lowercased()
        return headers.first { $0.key.lowercased() == target }?.value
    }
}

public enum HTTPError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case redirectBlocked(statusCode: Int, location: String?)
    case transportError(String)
    case nonHTTPResponse
    case httpStatus(code: Int, message: String?, body: Data)
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidURL(raw):
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Invalid URL" : "Invalid URL: \(trimmed)"
        case let .redirectBlocked(statusCode, location):
            if let location, !location.isEmpty {
                return "Blocked HTTP \(statusCode) redirect to \(location)"
            }
            return "Blocked HTTP \(statusCode) redirect"
        case let .transportError(detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Network error" : "Network error: \(trimmed)"
        case .nonHTTPResponse:
            return "Non-HTTP server response"
        case let .httpStatus(code, message, _):
            if let message {
                let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return "HTTP \(code): \(trimmed)"
                }
            }
            let reason = HTTPURLResponse.localizedString(forStatusCode: code).capitalized
            return "HTTP \(code): \(reason)"
        case let .invalidResponse(detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Invalid server response" : "Invalid server response: \(trimmed)"
        }
    }
}

public protocol HTTPTransport: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

public final class URLSessionHTTPTransport: HTTPTransport, Sendable {
    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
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

    private let session: URLSession
    private let noRedirectDelegate = NoRedirectDelegate()

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.httpShouldHandleCookies = request.handleCookies
        urlRequest.httpBody = request.body
        urlRequest.timeoutInterval = request.timeoutInterval
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
            if name.caseInsensitiveCompare("Cookie") == .orderedSame {
                urlRequest.httpShouldHandleCookies = false
            }
        }

        let data: Data
        let rawResponse: URLResponse
        do {
            let delegate: (any URLSessionTaskDelegate)? = request.followRedirects ? nil : noRedirectDelegate
            (data, rawResponse) = try await session.data(for: urlRequest, delegate: delegate)
        } catch {
            throw HTTPError.transportError(error.localizedDescription)
        }

        guard let httpResponse = rawResponse as? HTTPURLResponse else {
            throw HTTPError.nonHTTPResponse
        }

        var headers: [String: String] = [:]
        for (key, value) in httpResponse.allHeaderFields {
            if let name = key as? String {
                headers[name] = String(describing: value)
            }
        }

        return HTTPResponse(
            statusCode: httpResponse.statusCode,
            headers: headers,
            body: data,
            url: httpResponse.url
        )
    }
}

public actor MockHTTPTransport: HTTPTransport {
    private enum QueuedOutcome: Sendable {
        case response(HTTPResponse)
        case failure(any Error)
    }

    private var queue: [QueuedOutcome] = []
    private var handler: (@Sendable (HTTPRequest) async throws -> HTTPResponse)?
    private var recorded: [HTTPRequest] = []

    public init(handler: (@Sendable (HTTPRequest) async throws -> HTTPResponse)? = nil) {
        self.handler = handler
    }

    public func setHandler(_ handler: (@Sendable (HTTPRequest) async throws -> HTTPResponse)?) {
        self.handler = handler
    }

    public func enqueue(_ response: HTTPResponse) {
        queue.append(.response(response))
    }

    public func enqueueJSON(
        _ json: String,
        statusCode: Int = 200,
        headers: [String: String] = ["Content-Type": "application/json"]
    ) {
        enqueue(HTTPResponse(statusCode: statusCode, headers: headers, body: Data(json.utf8)))
    }

    public func enqueueError(_ error: any Error) {
        queue.append(.failure(error))
    }

    public func requests() -> [HTTPRequest] {
        recorded
    }

    public func reset() {
        queue.removeAll()
        recorded.removeAll()
        handler = nil
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        recorded.append(request)

        if !queue.isEmpty {
            let next = queue.removeFirst()
            switch next {
            case let .response(response):
                return response
            case let .failure(error):
                throw error
            }
        }

        if let handler {
            return try await handler(request)
        }

        throw HTTPError.transportError("No stubbed response for \(request.method.rawValue) \(request.url.path)")
    }
}

public struct HTTPClient: Sendable {
    private static let logger = Logger(
        subsystem: "com.vinhkhang.vau.edu",
        category: "HTTPClient"
    )

    public let transport: any HTTPTransport

    public init(transport: any HTTPTransport = URLSessionHTTPTransport()) {
        self.transport = transport
    }

    public func executeRaw(_ request: HTTPRequest) async throws -> HTTPResponse {
        let response = try await transport.send(request)
        if !request.followRedirects, (300..<400).contains(response.statusCode) {
            let location = response.headerValue("Location")
            Self.logger.warning("Blocked redirect status \(response.statusCode, privacy: .public) for \(request.url.path, privacy: .private)")
            throw HTTPError.redirectBlocked(statusCode: response.statusCode, location: location)
        }
        return response
    }

    public func execute(_ request: HTTPRequest) async throws -> HTTPResponse {
        let response = try await executeRaw(request)
        return try validate(response, for: request)
    }

    func validate(_ response: HTTPResponse, for request: HTTPRequest) throws -> HTTPResponse {
        guard response.isSuccess else {
            let message = Self.extractServerMessage(from: response.body)
            Self.logger.error("HTTP \(response.statusCode, privacy: .public) on \(request.method.rawValue, privacy: .public) \(request.url.path, privacy: .private)")
            throw HTTPError.httpStatus(code: response.statusCode, message: message, body: response.body)
        }
        return response
    }

    public static func extractServerMessage(from body: Data) -> String? {
        guard !body.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        else {
            return nil
        }
        for key in ["message", "error_description", "error", "title"] {
            if let text = json[key] as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            } else if let nested = json[key] as? [String: Any],
                      let nestedText = nested["message"] as? String
            {
                let trimmed = nestedText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
        }
        return nil
    }
}
