import Foundation
import Testing
@testable import TrackpadTool

@Suite struct TapPauseCounterTests {
    let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    @Test func startsAtZero() {
        let counter = TapPauseCounter()
        #expect(counter.count == 0)
        #expect(TapPauseCounter.reportLine(count: 0) == "Click watcher paused by macOS this session: 0 times")
    }

    @Test func everyPauseCountsEvenWithoutAHeldClick() {
        var counter = TapPauseCounter()
        for i in 0..<5 { _ = counter.record(at: start.addingTimeInterval(Double(i))) }
        #expect(counter.count == 5)
    }

    @Test func firstPauseIsLoggedWithTheNumber() {
        var counter = TapPauseCounter()
        let line = counter.record(at: start)
        #expect(line == "Click watcher was paused by macOS and switched back on (1 time this session)")
    }

    @Test func atMostOneLineAMinute() {
        var counter = TapPauseCounter()
        #expect(counter.record(at: start) != nil)
        // A burst within the minute: counted, but not logged.
        #expect(counter.record(at: start.addingTimeInterval(1)) == nil)
        #expect(counter.record(at: start.addingTimeInterval(30)) == nil)
        #expect(counter.record(at: start.addingTimeInterval(59.9)) == nil)
        #expect(counter.count == 4)
        // A minute after the last line: logged again, with the number so far.
        let line = counter.record(at: start.addingTimeInterval(60))
        #expect(line?.contains("(5 times this session)") == true)
        #expect(counter.record(at: start.addingTimeInterval(90)) == nil)
        #expect(counter.count == 6)
    }

    @Test func droppedClickIsMentionedOnTheLine() {
        var counter = TapPauseCounter()
        let line = counter.record(at: start, droppedHeldClick: true)
        #expect(line?.hasSuffix("; a held click was dropped") == true)
        #expect(line?.contains("\n") == false)
    }

    @Test func reportLineHasTheNumber() {
        #expect(TapPauseCounter.reportLine(count: 1).hasSuffix(": 1 time"))
        #expect(TapPauseCounter.reportLine(count: 12).hasSuffix(": 12 times"))
    }
}
