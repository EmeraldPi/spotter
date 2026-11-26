import Foundation
import Testing
@testable import SpotterTV

/// Move Up/Down map onto SwiftUI `move(fromOffsets:toOffset:)` arguments; the edges and out-of-range rows give nil.
@Suite struct TVReorderStepTests {
    @Test func edgesAndOutOfRangeAreNil() {
        #expect(TVReorderStep.move(0, .up, count: 3) == nil)
        #expect(TVReorderStep.move(2, .down, count: 3) == nil)
        #expect(TVReorderStep.move(3, .up, count: 2) == nil)
        #expect(TVReorderStep.move(-1, .down, count: 3) == nil)
        #expect(TVReorderStep.move(0, .down, count: 1) == nil)
    }

    @Test func movesMatchSwiftUIMoveSemantics() throws {
        func applied(_ index: Int, _ direction: TVReorderStep.Direction) throws -> [String] {
            var items = ["a", "b", "c", "d"]
            let move = try #require(TVReorderStep.move(index, direction, count: items.count))
            items.move(fromOffsets: move.source, toOffset: move.destination)
            return items
        }
        #expect(try applied(2, .up) == ["a", "c", "b", "d"])
        #expect(try applied(1, .down) == ["a", "c", "b", "d"])
        #expect(try applied(0, .down) == ["b", "a", "c", "d"])
        #expect(try applied(3, .up) == ["a", "b", "d", "c"])
    }
}
