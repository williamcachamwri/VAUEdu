import Foundation
import ImageIO
import SwiftUI

#if canImport(UIKit)
import UIKit
public typealias VAUPlatformCoverImage = UIImage
#elseif canImport(AppKit)
import AppKit
public typealias VAUPlatformCoverImage = NSImage
#endif

/// Two-tier (NSCache memory + 100 MB URLCache disk) downsampled cover thumbnail loader.
/// Decodes exact-pixel thumbnails off the main thread via ImageIO so scrolling 100+ books stays 120fps.
nonisolated public final class BookCoverImageCache: @unchecked Sendable {
    public static let shared = BookCoverImageCache()

    private let memoryCache: NSCache<NSString, VAUPlatformCoverImage>
    private let session: URLSession
    private let flightCoordinator = FlightCoordinator()

    private actor FlightCoordinator {
        private var inFlight: [String: Task<VAUPlatformCoverImage?, Never>] = [:]
        private var failedURLsUntil: [String: Date] = [:]
        private var consecutiveHostTimeouts: [String: Int] = [:]
        private var hostCircuitOpenUntil: [String: Date] = [:]

        func shouldSkip(url: URL) -> Bool {
            let now = Date()
            if let host = url.host?.lowercased(),
               let openUntil = hostCircuitOpenUntil[host],
               openUntil > now
            {
                return true
            }
            if let failUntil = failedURLsUntil[url.absoluteString], failUntil > now {
                return true
            }
            return false
        }

        func recordSuccess(url: URL) {
            failedURLsUntil.removeValue(forKey: url.absoluteString)
            if let host = url.host?.lowercased() {
                consecutiveHostTimeouts[host] = 0
                hostCircuitOpenUntil.removeValue(forKey: host)
            }
        }

        func recordFailure(url: URL, timedOut: Bool) {
            let now = Date()
            failedURLsUntil[url.absoluteString] = now.addingTimeInterval(300)
            if timedOut, let host = url.host?.lowercased() {
                let count = (consecutiveHostTimeouts[host] ?? 0) + 1
                consecutiveHostTimeouts[host] = count
                if count >= 3 {
                    hostCircuitOpenUntil[host] = now.addingTimeInterval(180)
                }
            }
        }

        func run(
            key: String,
            operation: @escaping @Sendable () async -> VAUPlatformCoverImage?
        ) async -> VAUPlatformCoverImage? {
            if let existing = inFlight[key] {
                return await existing.value
            }
            let task = Task<VAUPlatformCoverImage?, Never>(priority: .utility) {
                await operation()
            }
            inFlight[key] = task
            let value = await task.value
            inFlight.removeValue(forKey: key)
            return value
        }
    }

    private init() {
        let cache = NSCache<NSString, VAUPlatformCoverImage>()
        cache.countLimit = 180
        cache.totalCostLimit = 32 * 1024 * 1024
        self.memoryCache = cache

        let diskCache = URLCache(
            memoryCapacity: 16 * 1024 * 1024,
            diskCapacity: 100 * 1024 * 1024,
            diskPath: "com.vinhkhang.vau.edu.book-covers"
        )
        let config = URLSessionConfiguration.default
        config.urlCache = diskCache
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpMaximumConnectionsPerHost = 4
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 6
        self.session = URLSession(configuration: config)
    }

    /// Synchronous O(1) memory-cache hit for frame-0 rendering without placeholder flicker.
    public func cachedImage(for url: URL, maxPixelSize: Int) -> VAUPlatformCoverImage? {
        memoryCache.object(forKey: cacheKey(for: url, maxPixelSize: maxPixelSize))
    }

    public func image(for url: URL, maxPixelSize: Int) async -> VAUPlatformCoverImage? {
        let clampedPixels = max(64, min(maxPixelSize, 720))
        let key = cacheKey(for: url, maxPixelSize: clampedPixels)
        if let hit = memoryCache.object(forKey: key) {
            return hit
        }

        let keyString = key as String
        if await flightCoordinator.shouldSkip(url: url) {
            return nil
        }

        return await flightCoordinator.run(key: keyString) { [self] in
            if let hit = self.memoryCache.object(forKey: keyString as NSString) {
                return hit
            }
            if await self.flightCoordinator.shouldSkip(url: url) {
                return nil
            }
            var request = URLRequest(url: url)
            request.cachePolicy = .returnCacheDataElseLoad
            request.timeoutInterval = 4

            do {
                let (data, response) = try await self.session.data(for: request)
                guard let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode),
                      !data.isEmpty,
                      let decoded = Self.downsampleImage(data: data, maxPixelSize: clampedPixels)
                else {
                    await self.flightCoordinator.recordFailure(url: url, timedOut: false)
                    return nil
                }

                await self.flightCoordinator.recordSuccess(url: url)
                let estimatedCost = clampedPixels * clampedPixels * 4
                self.memoryCache.setObject(decoded, forKey: keyString as NSString, cost: estimatedCost)
                return decoded
            } catch {
                let nsError = error as NSError
                let isTimeout = nsError.domain == NSURLErrorDomain
                    && (nsError.code == NSURLErrorTimedOut || nsError.code == NSURLErrorCannotConnectToHost)
                await self.flightCoordinator.recordFailure(url: url, timedOut: isTimeout)
                return nil
            }
        }
    }

    public func prefetch(urls: [URL], maxPixelSize: Int) {
        let clampedPixels = max(64, min(maxPixelSize, 720))
        for url in urls {
            if cachedImage(for: url, maxPixelSize: clampedPixels) != nil {
                continue
            }
            Task.detached(priority: .utility) { [weak self] in
                _ = await self?.image(for: url, maxPixelSize: clampedPixels)
            }
        }
    }

    private func cacheKey(for url: URL, maxPixelSize: Int) -> NSString {
        "\(url.absoluteString)#\(maxPixelSize)" as NSString
    }

    private static func downsampleImage(data: Data, maxPixelSize: Int) -> VAUPlatformCoverImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return nil
        }

        #if canImport(UIKit)
        return UIImage(cgImage: cgImage)
        #elseif canImport(AppKit)
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        #endif
    }
}

public extension Image {
    init(vauPlatformCoverImage image: VAUPlatformCoverImage) {
        #if canImport(UIKit)
        self.init(uiImage: image)
        #elseif canImport(AppKit)
        self.init(nsImage: image)
        #endif
    }
}
