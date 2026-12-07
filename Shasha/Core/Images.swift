import Foundation
import ImageIO
import CoreGraphics

/// Image loading tuned for smooth scrolling on Apple TV:
/// - decoded images are kept in memory, so scrolling back shows them instantly
/// - images are downsampled to the size they are shown at, off the main thread
/// - simultaneous requests for the same image share one download
actor ImagePipeline {
    static let shared = ImagePipeline()

    nonisolated let memory: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 200 * 1024 * 1024
        return cache
    }()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024,
                                   diskCapacity: 500 * 1024 * 1024)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: config)
    }()

    private var inFlight: [NSString: Task<CGImage?, Never>] = [:]

    nonisolated static func key(_ url: URL, _ maxPixel: CGFloat) -> NSString {
        "\(url.absoluteString)#\(Int(maxPixel))" as NSString
    }

    nonisolated func cached(_ url: URL?, maxPixel: CGFloat) -> CGImage? {
        guard let url else { return nil }
        return memory.object(forKey: Self.key(url, maxPixel))
    }

    func load(_ url: URL, maxPixel: CGFloat) async -> CGImage? {
        let key = Self.key(url, maxPixel)
        if let image = memory.object(forKey: key) { return image }
        if let task = inFlight[key] { return await task.value }

        let session = self.session
        let task = Task<CGImage?, Never>.detached(priority: .userInitiated) {
            // Phase 6: a 404 (e.g. a player photo that was never published)
            // must not be decoded as an image — it stays a placeholder.
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return Self.downsample(data, maxPixel: maxPixel)
        }
        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil
        if let image {
            memory.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        }
        return image
    }

    nonisolated static func downsample(_ data: Data, maxPixel: CGFloat) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,   // decode now, not during scrolling
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return cg
    }
}
