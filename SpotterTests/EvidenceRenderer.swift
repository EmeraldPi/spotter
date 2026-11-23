import SwiftUI
import UIKit

/// Renders SwiftUI views off-screen in the hosted test app so the agent can inspect them as PNGs.
@MainActor enum EvidenceRenderer {
    struct Options: Sendable, Equatable {
        var size = CGSize(width: 402, height: 874)
        var style: UIUserInterfaceStyle = .light
        var contentSize: UIContentSizeCategory = .large
        var verticalSizeClass: UIUserInterfaceSizeClass = .regular
    }

    enum RenderError: Error { case noWindowScene, noBitmap }

    /// `SPOTTER_EVIDENCE_DIR` (forwarded from `TEST_RUNNER_SPOTTER_EVIDENCE_DIR`); nil when missing or empty.
    nonisolated static var outputDirectory: URL? {
        guard let raw = ProcessInfo.processInfo.environment["SPOTTER_EVIDENCE_DIR"] else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : URL(fileURLWithPath: trimmed, isDirectory: true)
    }

    static func render(_ view: some View, options: Options) async throws -> UIImage {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw RenderError.noWindowScene
        }
        let window = UIWindow(windowScene: scene)
        defer {
            window.rootViewController = nil
            window.isHidden = true
            window.windowScene = nil
        }
        window.frame = CGRect(origin: .zero, size: options.size)
        let hosting = UIHostingController(rootView: view)
        hosting.traitOverrides.userInterfaceStyle = options.style
        hosting.traitOverrides.preferredContentSizeCategory = options.contentSize
        hosting.traitOverrides.verticalSizeClass = options.verticalSizeClass
        window.rootViewController = hosting
        window.isHidden = false  // never makeKey: the test host's key window stays untouched
        window.layoutIfNeeded()
        await Task.yield()
        await Task.yield()
        window.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let renderer = UIGraphicsImageRenderer(size: options.size, format: format)
        return renderer.image { _ in
            hosting.view.drawHierarchy(in: CGRect(origin: .zero, size: options.size), afterScreenUpdates: true)
        }
    }

    private struct Bitmap {
        let width: Int
        let height: Int
        let data: [UInt8]  // RGBA, top row first

        func pixel(_ x: Int, _ y: Int) -> (red: UInt8, green: UInt8, blue: UInt8) {
            let x = min(max(x, 0), width - 1), y = min(max(y, 0), height - 1)
            let i = (y * width + x) * 4
            return (data[i], data[i + 1], data[i + 2])
        }
    }

    private static func bitmap(_ image: UIImage) -> Bitmap? {
        guard let cg = image.cgImage else { return nil }
        let width = cg.width, height = cg.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? Bitmap(width: width, height: height, data: data) : nil
    }

    static func isBlank(_ image: UIImage) -> Bool {
        guard let bitmap = bitmap(image) else { return true }
        let first = bitmap.pixel(0, 0)
        for row in 0..<16 {
            for column in 0..<16 {
                let p = bitmap.pixel(column * (bitmap.width - 1) / 15, row * (bitmap.height - 1) / 15)
                if p != first { return false }
            }
        }
        return true
    }

    static func centerPixel(_ image: UIImage) -> (red: UInt8, green: UInt8, blue: UInt8) {
        guard let bitmap = bitmap(image) else { return (0, 0, 0) }
        return bitmap.pixel(bitmap.width / 2, bitmap.height / 2)
    }

    static func cornerPixel(_ image: UIImage) -> (red: UInt8, green: UInt8, blue: UInt8) {
        bitmap(image)?.pixel(2, 2) ?? (0, 0, 0)
    }

    @discardableResult static func writePNG(_ image: UIImage, named: String, to directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "\(named).png")
        guard let data = image.pngData() else { throw RenderError.noBitmap }
        try data.write(to: url)
        return url
    }
}
