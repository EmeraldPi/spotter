import AVFoundation
import Testing
@testable import Playback

struct PlaybackPictureSourceTrackerTests {
    private final class Token {}

    @Test func nilToNativeIsAChange() {
        var tracker = PlaybackPictureSourceTracker()
        let layerA = AVPlayerLayer()
        #expect(tracker.update(native: nil, software: nil) == false)
        #expect(tracker.update(native: layerA, software: nil) == true)
    }

    @Test func sameNativeObjectIsNotAChange() {
        var tracker = PlaybackPictureSourceTracker()
        let layerA = AVPlayerLayer()
        _ = tracker.update(native: layerA, software: nil)
        #expect(tracker.update(native: layerA, software: nil) == false)
    }

    @Test func replacementAndRouteSwitchAreChanges() {
        var tracker = PlaybackPictureSourceTracker()
        let layerA = AVPlayerLayer()
        let layerB = AVPlayerLayer()
        let software = Token()
        _ = tracker.update(native: layerA, software: nil)
        #expect(tracker.update(native: layerB, software: nil) == true)
        #expect(tracker.update(native: nil, software: software) == true)
        #expect(tracker.update(native: nil, software: nil) == true)
    }

    @Test func nativeWinsWhenBothExist() {
        var tracker = PlaybackPictureSourceTracker()
        let layerA = AVPlayerLayer()
        let software = Token()
        _ = tracker.update(native: layerA, software: nil)
        #expect(tracker.update(native: layerA, software: software) == false)
    }
}
