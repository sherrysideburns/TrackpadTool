import Foundation
import Testing
@testable import TrackpadTool

/// The timing of the practice picture's slide.
@Suite struct PracticePictureTests {
    private func date(_ seconds: Double) -> Date {
        Date(timeIntervalSinceReferenceDate: seconds)
    }

    @Test func slideStartsAtZeroAndGoesUpToTheEnd() {
        // Exactly on a period boundary the slide is back at the start.
        #expect(PracticeSwipeArt.position(at: date(0)) == 0)
        #expect(abs(PracticeSwipeArt.position(at: date(1)) - 0.5) < 0.0001)
    }

    @Test func slideRepeatsEveryPeriod() {
        let first = PracticeSwipeArt.position(at: date(0.5))
        let later = PracticeSwipeArt.position(at: date(0.5 + PracticeSwipeArt.period * 3))
        #expect(abs(first - later) < 0.0001)
        #expect(first >= 0 && first < 1)
    }

    @Test func positionNeverLeavesZeroToOne() {
        for step in 0..<200 {
            let p = PracticeSwipeArt.position(at: date(Double(step) * 0.037 - 50))
            #expect(p >= 0 && p < 1, "position \(p) out of range")
        }
    }
}
