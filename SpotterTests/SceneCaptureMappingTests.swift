import Testing
import UIKit
@testable import Spotter

@Suite struct SceneCaptureMappingTests {
    @Test func activeReadsMirrored() {
        #expect(SceneCaptureMapping.isMirrored(.active))
    }

    @Test func inactiveReadsNotMirrored() {
        #expect(!SceneCaptureMapping.isMirrored(.inactive))
        #expect(!SceneCaptureMapping.isMirrored(.unspecified))
    }
}
