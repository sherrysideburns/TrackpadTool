import Testing
@testable import TrackpadTool

/// The macOS warnings for one gesture (the practice page uses these).
@Suite struct MacOSClashTests {
    @Test func threeFingerLeftGetsBothWarningsWhenBothAreOn() {
        let lines = ConflictChecker.macOSLines(for: .threeSwipeLeft, threeFingerDrag: true, threeHoriz: true)
        #expect(lines == [ConflictChecker.dragWarning, ConflictChecker.fullScreenSwipeWarning])
    }

    @Test func oneSettingOnGivesOnlyItsWarning() {
        #expect(ConflictChecker.macOSLines(for: .threeSwipeLeft, threeFingerDrag: true, threeHoriz: false)
            == [ConflictChecker.dragWarning])
        #expect(ConflictChecker.macOSLines(for: .threeSwipeLeft, threeFingerDrag: false, threeHoriz: true)
            == [ConflictChecker.fullScreenSwipeWarning])
    }

    @Test func noWarningWhenBothAreOff() {
        #expect(ConflictChecker.macOSLines(for: .threeSwipeLeft, threeFingerDrag: false, threeHoriz: false).isEmpty)
    }

    @Test func fullScreenWarningIsOnlyForLeftAndRight() {
        // Up and down are not between full-screen apps, so only the drag warning can apply.
        #expect(ConflictChecker.macOSLines(for: .threeSwipeUp, threeFingerDrag: false, threeHoriz: true).isEmpty)
        #expect(ConflictChecker.macOSLines(for: .threeSwipeDown, threeFingerDrag: true, threeHoriz: true)
            == [ConflictChecker.dragWarning])
    }

    @Test func fourFingerGestureGetsNoThreeFingerWarning() {
        #expect(ConflictChecker.macOSLines(for: .fourSwipeLeft, threeFingerDrag: true, threeHoriz: true).isEmpty)
    }
}
