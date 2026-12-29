import Foundation
import Testing
@testable import TrackpadTool

@Suite struct FollowTimesTests {
    @Test func noStepsGivesNoLine() {
        #expect(FollowTimes().logLine(way: .window, app: "TextEdit") == nil)
    }

    @Test func oneStep() {
        var times = FollowTimes()
        times.add(0.0042)
        #expect(times.logLine(way: .window, app: "TextEdit")
                == "Window follow test: Move the window · TextEdit · 1 step · average 4.2 ms · slowest 4.2 ms")
    }

    @Test func severalStepsGiveAverageAndSlowest() {
        var times = FollowTimes()
        for seconds in [0.002, 0.010, 0.003] { times.add(seconds) }
        #expect(times.steps == 3)
        #expect(times.logLine(way: .copy, app: "Safari")
                == "Window follow test: Move a see-through copy · Safari · 3 steps · average 5.0 ms · slowest 10.0 ms")
    }
}

@Suite struct LatestMoverTests {
    /// What the mover did, read after its queue is done.
    private final class Record {
        var moves: [CGPoint] = []
        var failures = 0
        var failed = false
        var steps = 0
    }

    private func run(accepting: Bool, _ use: (LatestMover, DispatchQueue) -> Void) -> Record {
        let queue = DispatchQueue(label: "test.follow")
        let record = Record()
        let mover = LatestMover(queue: queue, move: { record.moves.append($0); return accepting },
                                onFailure: { record.failures += 1 })
        use(mover, queue)
        mover.finish { failed, times in
            record.failed = failed
            record.steps = times.steps
        }
        queue.sync {}
        return record
    }

    @Test func onlyTheNewestWaitingPositionIsApplied() {
        let record = run(accepting: true) { mover, queue in
            // A slow app: nothing gets through while three positions arrive.
            queue.suspend()
            for x in 1...3 { mover.send(CGPoint(x: x, y: 0)) }
            queue.resume()
        }
        #expect(record.moves == [CGPoint(x: 3, y: 0)])
        #expect(record.steps == 1)
        #expect(!record.failed)
    }

    @Test func everyPositionCountsWhenTheAppKeepsUp() {
        let record = run(accepting: true) { mover, queue in
            for x in 1...3 {
                mover.send(CGPoint(x: x, y: 0))
                queue.sync {}
            }
        }
        #expect(record.moves.count == 3)
        #expect(record.steps == 3)
    }

    @Test func aRefusedMoveStopsTheRestAndCountsNoStep() {
        let record = run(accepting: false) { mover, queue in
            mover.send(CGPoint(x: 1, y: 0))
            queue.sync {}
            mover.send(CGPoint(x: 2, y: 0))
        }
        #expect(record.moves == [CGPoint(x: 1, y: 0)])
        #expect(record.failures == 1)
        #expect(record.failed)
        #expect(record.steps == 0)
    }
}

@Suite struct FollowGeometryTests {
    @Test func pointerIsFlippedToAccessibilityCoordinates() {
        #expect(FollowGeometry.accessibilityPoint(CGPoint(x: 10, y: 900), mainHeight: 1000) == CGPoint(x: 10, y: 100))
        // A display above the main one has negative Accessibility heights.
        #expect(FollowGeometry.accessibilityPoint(CGPoint(x: -5, y: 1200), mainHeight: 1000) == CGPoint(x: -5, y: -200))
    }

    @Test func windowFrameGoesBackToAppKit() {
        let frame = FollowGeometry.cocoaFrame(CGRect(x: 20, y: 100, width: 300, height: 200), mainHeight: 1000)
        #expect(frame == CGRect(x: 20, y: 700, width: 300, height: 200))
    }

    @Test func pointerKeepsItsPlaceOnTheWindow() {
        let origin = FollowGeometry.origin(pointer: CGPoint(x: 500.4, y: 300.6), offset: CGSize(width: 100, height: 50))
        #expect(origin == CGPoint(x: 400, y: 251))
    }
}
