import BrowserCore
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public actor FaviconRepository {
    private static let maxDiskEntries = 500
    private static let pruneTriggerThreshold = 550

    private let directoryURL: URL
    private let persistsToDisk: Bool
    private let urlSession: URLSession
    private let memoryCache = NSCache<NSString, FaviconImageBox>()
    private var inFlight: [String: Task<CGImage?, Never>] = [:]
    private var writesSinceLastPrune = 0

    public init(
        directoryURL: URL? = nil,
        persistsToDisk: Bool = true
    ) {
        self.persistsToDisk = persistsToDisk
        if let directoryURL {
            self.directoryURL = directoryURL
        } else {
            self.directoryURL = FileManager.default.urls(
                for: .cachesDirectory,
                in: .userDomainMask
            )[0]
            .appending(path: "Browser/Favicons", directoryHint: .isDirectory)
        }
        if persistsToDisk {
            urlSession = .shared
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            urlSession = URLSession(configuration: configuration)
        }
        memoryCache.countLimit = 128
        memoryCache.totalCostLimit = 16 * 1_024 * 1_024
    }

    public func image(for iconURL: URL, pageURL: URL) async -> CGImage? {
        guard let key = FaviconCacheKey.make(for: pageURL) else { return nil }
        if let cached = memoryCache.object(forKey: key as NSString) {
            return cached.image
        }
        if let task = inFlight[key] {
            return await task.value
        }

        let fileURL = directoryURL.appending(path: key, directoryHint: .notDirectory)
        let directoryURL = directoryURL
        let persistsToDisk = persistsToDisk
        let urlSession = urlSession
        var wroteToDisk = false
        let task = Task<(CGImage?, Bool), Never> {
            if persistsToDisk,
               let data = try? Data(contentsOf: fileURL),
               let image = Self.decode(data) {
                return (image, false)
            }
            guard let (data, response) = try? await urlSession.data(from: iconURL),
                  data.count <= 2 * 1_024 * 1_024,
                  let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode),
                  let image = Self.decode(data)
            else { return (nil, false) }

            var didWrite = false
            if persistsToDisk, let pngData = Self.encodePNG(image) {
                try? FileManager.default.createDirectory(
                    at: directoryURL,
                    withIntermediateDirectories: true
                )
                try? pngData.write(to: fileURL, options: .atomic)
                didWrite = true
            }
            return (image, didWrite)
        }
        let imageTask = Task<CGImage?, Never> {
            await task.value.0
        }
        inFlight[key] = imageTask
        let (image, didWrite) = await task.value
        wroteToDisk = didWrite
        inFlight[key] = nil
        if let image {
            memoryCache.setObject(
                FaviconImageBox(image),
                forKey: key as NSString,
                cost: image.width * image.height * 4
            )
        }
        if wroteToDisk {
            writesSinceLastPrune += 1
            if writesSinceLastPrune >= 25 {
                writesSinceLastPrune = 0
                Self.pruneDiskCacheIfNeeded(in: directoryURL)
            }
        }
        return image
    }

    public func cachedImage(for pageURL: URL) -> CGImage? {
        guard let key = FaviconCacheKey.make(for: pageURL) else { return nil }
        if let cached = memoryCache.object(forKey: key as NSString) {
            return cached.image
        }
        guard persistsToDisk else { return nil }
        let fileURL = directoryURL.appending(path: key, directoryHint: .notDirectory)
        guard let data = try? Data(contentsOf: fileURL),
              let image = Self.decode(data)
        else { return nil }
        memoryCache.setObject(
            FaviconImageBox(image),
            forKey: key as NSString,
            cost: image.width * image.height * 4
        )
        return image
    }

    public func clearMemoryCache() {
        memoryCache.removeAllObjects()
    }

    public func clearAllCaches() throws {
        inFlight.values.forEach { $0.cancel() }
        inFlight.removeAll()
        memoryCache.removeAllObjects()
        guard persistsToDisk else { return }
        guard FileManager.default.fileExists(atPath: directoryURL.path) else { return }
        try FileManager.default.removeItem(at: directoryURL)
    }

    private static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 64
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func encodePNG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    private static func pruneDiskCacheIfNeeded(in directoryURL: URL) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ), urls.count > pruneTriggerThreshold else { return }
        let sorted = urls.sorted { lhs, rhs in
            let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lDate < rDate
        }
        for url in sorted.prefix(urls.count - maxDiskEntries) {
            try? fm.removeItem(at: url)
        }
    }
}

private final class FaviconImageBox: @unchecked Sendable {
    let image: CGImage

    init(_ image: CGImage) {
        self.image = image
    }
}
