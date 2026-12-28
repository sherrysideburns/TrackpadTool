import Testing
@testable import TrackpadTool

@Suite struct PermissionWatchTests {
    @Test func offAtLaunchIsReportedOnce() {
        var watch = PermissionWatch()
        #expect(watch.update(trusted: false) == .wentOff(atLaunch: true))
        // Every later check while it stays off says nothing.
        #expect(watch.update(trusted: false) == nil)
        #expect(watch.update(trusted: false) == nil)
        #expect(watch.trusted == false)
    }

    @Test func allowedAtLaunchSaysNothing() {
        var watch = PermissionWatch()
        #expect(watch.update(trusted: true) == nil)
        #expect(watch.update(trusted: true) == nil)
        #expect(watch.shouldNotify() == false)
    }

    @Test func takenAwayWhileRunningThenAllowedAgain() {
        var watch = PermissionWatch()
        #expect(watch.update(trusted: true) == nil)
        #expect(watch.update(trusted: false) == .wentOff(atLaunch: false))
        #expect(watch.update(trusted: false) == nil)
        #expect(watch.update(trusted: true) == .cameBack)
        #expect(watch.update(trusted: true) == nil)
        #expect(watch.trusted == true)
    }

    @Test func notificationOnlyOncePerOffPeriod() {
        var watch = PermissionWatch()
        _ = watch.update(trusted: false)
        #expect(watch.shouldNotify() == true)
        // Polling every few seconds must not show it again.
        _ = watch.update(trusted: false)
        #expect(watch.shouldNotify() == false)
        #expect(watch.shouldNotify() == false)
        // Allowed, then taken away again: that's news, say it once more.
        _ = watch.update(trusted: true)
        #expect(watch.shouldNotify() == false)
        _ = watch.update(trusted: false)
        #expect(watch.shouldNotify() == true)
        #expect(watch.shouldNotify() == false)
    }

    @Test func noNotificationBeforeTheFirstCheck() {
        var watch = PermissionWatch()
        #expect(watch.shouldNotify() == false)
    }

    @Test func oneLogLineForEachWay() {
        let off = PermissionWatch.logLine(.wentOff(atLaunch: false))
        let launch = PermissionWatch.logLine(.wentOff(atLaunch: true))
        let back = PermissionWatch.logLine(.cameBack)
        #expect(off.contains("turned off"))
        #expect(launch.contains("off at launch"))
        #expect(back.contains("allowed again"))
        #expect(!off.contains("\n") && !back.contains("\n"))
    }
}
