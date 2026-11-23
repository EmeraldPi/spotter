import SwiftUI
import Testing
import UIKit
@testable import Spotter

private struct EnvironmentProbe: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        (colorScheme == .dark ? Color(red: 1, green: 0, blue: 0) : Color(red: 0, green: 1, blue: 0))
            .overlay {
                (dynamicTypeSize.isAccessibilitySize ? Color(red: 0, green: 0, blue: 1) : Color.white)
                    .frame(width: 40, height: 40)
            }
            .ignoresSafeArea()
    }
}

@MainActor @Suite(.timeLimit(.minutes(5)))
struct RenderEvidenceTests {
    @Test func rendersNonBlankImageAtRequestedSize() async throws {
        let image = try await EvidenceRenderer.render(Text("Spotter").padding(), options: .init(size: CGSize(width: 200, height: 100)))
        #expect(image.size == CGSize(width: 200, height: 100))
        #expect(!EvidenceRenderer.isBlank(image))
    }

    @Test func honoursForcedStyle() async throws {
        let dark = try await EvidenceRenderer.render(EnvironmentProbe(), options: .init(size: CGSize(width: 120, height: 120), style: .dark))
        let light = try await EvidenceRenderer.render(EnvironmentProbe(), options: .init(size: CGSize(width: 120, height: 120), style: .light))
        #expect(EvidenceRenderer.cornerPixel(dark).red >= 200 && EvidenceRenderer.cornerPixel(dark).green <= 60)
        #expect(EvidenceRenderer.cornerPixel(light).green >= 200 && EvidenceRenderer.cornerPixel(light).red <= 60)
    }

    @Test func honoursContentSize() async throws {
        let ax = try await EvidenceRenderer.render(
            EnvironmentProbe(), options: .init(size: CGSize(width: 120, height: 120), contentSize: .accessibilityExtraLarge))
        let normal = try await EvidenceRenderer.render(EnvironmentProbe(), options: .init(size: CGSize(width: 120, height: 120)))
        #expect(EvidenceRenderer.centerPixel(ax).blue >= 200 && EvidenceRenderer.centerPixel(ax).red <= 60)
        let white = EvidenceRenderer.centerPixel(normal)
        #expect(white.red >= 240 && white.green >= 240 && white.blue >= 240)
    }

    @Test(.enabled(if: EvidenceRenderer.outputDirectory != nil), arguments: EvidenceRenderCase.allCases)
    func evidence(_ renderCase: EvidenceRenderCase) async throws {
        let image = try await EvidenceRenderer.render(EvidenceRenderCaseView(renderCase: renderCase), options: renderCase.options)
        #expect(!EvidenceRenderer.isBlank(image))
        let url = try EvidenceRenderer.writePNG(image, named: renderCase.rawValue, to: try #require(EvidenceRenderer.outputDirectory))
        #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }
}
