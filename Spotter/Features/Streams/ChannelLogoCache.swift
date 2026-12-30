import Foundation
import ImageIO
import SpotterNetworking
import UIKit

/// Loads channel logos named by the user's playlists through Spotter's private loader
/// (no URLCache, no cookies) and keeps them in memory only. Failures are remembered for the session.
actor ChannelLogoCache {
    static let maxBytes = 1_048_576
    static let maxEntries = 300
    /// Longest side kept in memory: enough for the row logo at the largest text sizes on a 3x screen.
    static let maxPixels = 240

    private let loader: any HTTPDataLoading
    private var images: [URL: UIImage] = [:]
    private var order: [URL] = []
    private var failed: Set<URL> = []
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]

    init(loader: any HTTPDataLoading = URLSessionLoader()) {
        self.loader = loader
    }

    func image(for url: URL) async -> UIImage? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        if let cached = images[url] { return cached }
        if failed.contains(url) { return nil }
        if let task = inFlight[url] { return await task.value }

        let loader = loader
        let task = Task { await Self.load(url, with: loader) }
        inFlight[url] = task
        let result = await task.value
        inFlight[url] = nil
        if let result {
            store(result, for: url)
        } else if !Task.isCancelled {
            failed.insert(url)
        }
        return result
    }

    private func store(_ image: UIImage, for url: URL) {
        if images.updateValue(image, forKey: url) == nil { order.append(url) }
        while order.count > Self.maxEntries {
            images[order.removeFirst()] = nil
        }
    }

    private static func load(_ url: URL, with loader: any HTTPDataLoading) async -> UIImage? {
        guard let (stream, response) = try? await loader.bytes(for: .spotter(url, timeout: 15)) else { return nil }
        // Whenever we stop before the end, the transfer is cancelled too.
        guard (200..<300).contains(response.statusCode) else { stream.cancel(); return nil }
        if let mime = response.mimeType?.lowercased(), !mime.hasPrefix("image/"), !mime.hasPrefix("application/octet") {
            stream.cancel()
            return nil
        }
        // Reject by declared size before reading anything.
        if response.expectedContentLength > Int64(maxBytes) { stream.cancel(); return nil }
        var data = Data()
        do {
            for try await chunk in stream {
                data.append(chunk)
                // Abandon the stream as soon as the cap is exceeded.
                if data.count > maxBytes { stream.cancel(); return nil }
            }
        } catch {
            stream.cancel()
            return nil
        }
        return thumbnail(from: data)
    }

    /// Decodes here, off the main actor, and never larger than `maxPixels`; smaller logos keep their size.
    private static func thumbnail(from data: Data) -> UIImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        else { return nil }
        return UIImage(cgImage: image)
    }
}

import SwiftUI

extension ChannelLogoCache {
    /// Single default instance for the environment value (`SpotterApp` injects its own).
    static let shared = ChannelLogoCache()
}

extension EnvironmentValues {
    @Entry var channelLogoCache = ChannelLogoCache.shared
}
