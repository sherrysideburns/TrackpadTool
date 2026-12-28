import Testing
@testable import TrackpadTool

@Suite struct TrackpadWatchTests {
    @Test func trackpadAtLaunchSaysNothing() {
        var watch = TrackpadWatch()
        #expect(watch.state == .notNeeded)
        #expect(watch.update(.trackpads(1)) == nil)
        #expect(watch.state == .fine)
        #expect(TrackpadWatch.message(watch.state) == nil)
    }

    @Test func noTrackpadAtLaunchIsReportedOnce() {
        var watch = TrackpadWatch()
        #expect(watch.update(.trackpads(0)) == .lost(atLaunch: true))
        #expect(watch.state == .noTrackpad)
        #expect(watch.update(.trackpads(0)) == nil)
        #expect(watch.update(.trackpads(1)) == .found(count: 1))
    }

    @Test func oneLossAndOneReturnAreOneEventEach() {
        var watch = TrackpadWatch()
        _ = watch.update(.trackpads(1))
        #expect(watch.update(.trackpads(0)) == .lost(atLaunch: false))
        // Checks every 10 s while it stays missing say nothing more.
        for _ in 0..<6 { #expect(watch.update(.trackpads(0)) == nil) }
        #expect(TrackpadWatch.message(watch.state)?.title == "No trackpad found")
        #expect(watch.update(.trackpads(1)) == .found(count: 1))
        #expect(watch.update(.trackpads(1)) == nil)
        #expect(watch.state == .fine)
        #expect(TrackpadWatch.message(watch.state) == nil)
    }

    @Test func oneOfTwoTrackpadsGoingAwayIsNoEvent() {
        var watch = TrackpadWatch()
        _ = watch.update(.trackpads(2))
        #expect(watch.update(.trackpads(1)) == nil)
        #expect(watch.state == .fine)
    }

    @Test func pauseAndResumeWhileMissingAddsNothing() {
        var watch = TrackpadWatch()
        _ = watch.update(.trackpads(1))
        #expect(watch.update(.trackpads(0)) == .lost(atLaunch: false))
        watch.notNeeded()
        // Paused: no message.
        #expect(watch.state == .notNeeded)
        #expect(TrackpadWatch.message(watch.state) == nil)
        // Resumed, still missing: the loss was already said.
        #expect(watch.update(.trackpads(0)) == nil)
        #expect(watch.state == .noTrackpad)
        #expect(watch.update(.trackpads(1)) == .found(count: 1))
    }

    @Test func pauseAndResumeWithTrackpadSaysNothing() {
        var watch = TrackpadWatch()
        _ = watch.update(.trackpads(1))
        watch.notNeeded()
        #expect(watch.update(.trackpads(1)) == nil)
    }

    @Test func unsupportedIsReportedOnceAndNotAsNoTrackpad() {
        var watch = TrackpadWatch()
        let missing = ["MTDeviceStart"]
        #expect(watch.update(.unsupported(missing: missing)) == .unsupported(missing: missing))
        #expect(watch.state == .unsupported)
        #expect(TrackpadWatch.message(watch.state)?.title == "This macOS version isn't supported yet")
        // Retries say nothing more.
        #expect(watch.update(.unsupported(missing: missing)) == nil)
        watch.notNeeded()
        #expect(TrackpadWatch.message(watch.state) == nil)
        #expect(watch.update(.unsupported(missing: missing)) == nil)
    }

    @Test func logLines() {
        let lost = TrackpadWatch.logLine(.lost(atLaunch: false), macOS: "26.1.0")
        let launch = TrackpadWatch.logLine(.lost(atLaunch: true), macOS: "26.1.0")
        let found = TrackpadWatch.logLine(.found(count: 1), macOS: "26.1.0")
        let unsupported = TrackpadWatch.logLine(
            .unsupported(missing: ["MTDeviceCreateList", "MTDeviceStart"]), macOS: "26.1.0")
        #expect(lost.contains("No trackpad found"))
        #expect(launch.contains("at launch"))
        #expect(found.contains("Trackpad found"))
        #expect(unsupported.contains("26.1.0"))
        #expect(unsupported.contains("MTDeviceCreateList"))
        #expect(unsupported.contains("MTDeviceStart"))
        #expect(!unsupported.contains("No trackpad"))
        for line in [lost, launch, found, unsupported] { #expect(!line.contains("\n")) }
    }

    @Test func messages() {
        #expect(TrackpadWatch.message(.noTrackpad)?.detail == "Gestures work again when it's connected.")
        #expect(TrackpadWatch.message(.unsupported)?.detail == "Gestures on the trackpad don't work.")
        #expect(TrackpadWatch.message(.notNeeded) == nil)
    }
}
