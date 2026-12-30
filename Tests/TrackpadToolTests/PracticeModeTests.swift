import Testing
@testable import TrackpadTool

/// The copy the click watcher reads while practice mode is on or off.
@Suite struct PracticeModeTests {
    @Test func practiceIsOffByDefault() {
        let snap = TapSnapshot()
        #expect(snap.read().practising == false)
    }

    @Test func practiceTurnsOnAndOffWithoutLosingTheRest() {
        let snap = TapSnapshot()
        snap.update(frontApp: "com.apple.finder")
        snap.update(practising: true)
        #expect(snap.read().practising)
        #expect(snap.read().frontApp == "com.apple.finder")

        snap.update(practising: false)
        #expect(snap.read().practising == false)
        #expect(snap.read().frontApp == "com.apple.finder")
    }
}
