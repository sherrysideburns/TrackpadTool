import CoreGraphics
import Foundation
import Testing
@testable import TrackpadTool

@Suite struct SnapSpotsSettingsTests {
    private func load(_ json: String) throws -> Settings {
        try JSONDecoder().decode(Settings.self, from: Data(json.utf8))
    }

    @Test func startsOnWithControlOptionSpace() {
        let s = Settings()
        #expect(s.showSnapSpots)
        #expect(s.snapSpotsKey.keyCode == 49)
        #expect(s.snapSpotsKey.flags == [.maskControl, .maskAlternate])
        #expect(s.snapSpotsKey.display == "⌃⌥Space")
    }

    @Test func olderSettingsGetTheDefaultsAndKeepTheRest() throws {
        let s = try load(#"{"version":3,"enabled":false,"windowGap":8}"#)
        #expect(s.showSnapSpots)
        #expect(s.snapSpotsKey == .snapSpotsDefault)
        #expect(s.enabled == false)
        #expect(s.windowGap == 8)
    }

    @Test func damagedValuesGetTheDefaultsAndKeepTheRest() throws {
        let s = try load(#"{"version":3,"showSnapSpots":"nope","snapSpotsKey":{"keyCode":"x"},"forceCalibration":0.5}"#)
        #expect(s.showSnapSpots)
        #expect(s.snapSpotsKey == .snapSpotsDefault)
        #expect(s.forceCalibration == 0.5)
    }

    @Test func changesSurviveSavingAndLoading() throws {
        var s = Settings()
        s.showSnapSpots = false
        s.snapSpotsKey = .make(96, [])
        let back = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s))
        #expect(back == s)
    }
}

@Suite struct SnapSpotLayoutTests {
    private func spots(_ w: CGFloat, _ h: CGFloat, gap: CGFloat = 0) -> [CGRect] {
        SnapSpotLayout.spots(fullSize: CGSize(width: w, height: h),
                             area: CGRect(x: 0, y: 25, width: w, height: h - 25), gap: gap)
    }

    @Test(arguments: [(1920.0, 1080.0), (1512.0, 982.0), (2560.0, 1600.0), (1080.0, 1920.0), (1999.0, 1000.0)])
    func normalAndUprightDisplaysGetTwo(size: (Double, Double)) {
        let r = spots(size.0, size.1)
        #expect(r.count == 2)
        #expect(r[0] == CGRect(x: 0, y: 25, width: size.0 / 2, height: size.1 - 25))
        #expect(r[1] == CGRect(x: size.0 / 2, y: 25, width: size.0 / 2, height: size.1 - 25))
    }

    @Test(arguments: [(2000.0, 1000.0), (3440.0, 1440.0), (5120.0, 1440.0)])
    func wideDisplaysGetThree(size: (Double, Double)) {
        let r = spots(size.0, size.1)
        #expect(r.count == 3)
        #expect(abs(r[0].minX) < 0.001)
        #expect(abs(r[1].minX - size.0 / 3) < 0.001)
        #expect(abs(r[2].maxX - size.0) < 0.001)
    }

    @Test func gapKeepsSpaceAroundAndBetween() {
        let r = spots(1920, 1080, gap: 10)
        #expect(r[0] == CGRect(x: 10, y: 35, width: 945, height: 1035))
        #expect(r[1] == CGRect(x: 965, y: 35, width: 945, height: 1035))
        let wide = spots(3440, 1440, gap: 10)
        #expect(abs(wide[1].minX - wide[0].maxX - 10) < 0.001)
        #expect(abs(wide[2].maxX - 3430) < 0.001)
    }

    @Test func spotsAreTheSnapActionsPlaces() {
        let area = CGRect(x: -3440, y: 25, width: 3440, height: 1350)
        let r = SnapSpotLayout.spots(fullSize: CGSize(width: 3440, height: 1440), area: area, gap: 12)
        let actions: [ActionKind] = [.snapLeftThird, .snapCenterThird, .snapRightThird]
        #expect(r == actions.compactMap { WindowSnapper.place($0, in: area, gap: 12) })
        #expect(WindowSnapper.place(.centerWindow, in: area, gap: 0) == nil)
    }

    @Test func menuBarAndDockAreNotAWindow() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let usable = CGRect(x: 0, y: 70, width: 1440, height: 805)
        func on(_ x: CGFloat, _ y: CGFloat) -> Bool {
            SnapSpotLayout.isOnMenuBarOrDock(CGPoint(x: x, y: y), screen: screen, usable: usable)
        }
        #expect(on(700, 30))      // Dock
        #expect(on(700, 890))     // menu bar
        #expect(!on(700, 400))
        #expect(!on(2000, 30))    // another display
    }

    @Test func lettingGoOfAModifierIsNoticed() {
        let key: CGEventFlags = [.maskControl, .maskAlternate]
        #expect(SnapSpotLayout.modifiersHeld(required: key, current: [.maskControl, .maskAlternate, .maskAlphaShift]))
        #expect(!SnapSpotLayout.modifiersHeld(required: key, current: .maskControl))
        #expect(!SnapSpotLayout.modifiersHeld(required: key, current: []))
        // An F-key on its own has nothing to check.
        #expect(SnapSpotLayout.modifiersHeld(required: .maskSecondaryFn, current: []))
    }
}

@Suite struct SnapSpotsKeyTests {
    @Test func theSnapKeyNeverRunsAShortcut() {
        #expect(HotKeyCenter.shortcutSignature != HotKeyCenter.snapSignature)
        #expect(HotKeyCenter.route(signature: HotKeyCenter.snapSignature, pressed: true) == .snapDown)
        #expect(HotKeyCenter.route(signature: HotKeyCenter.snapSignature, pressed: false) == .snapUp)
        #expect(HotKeyCenter.route(signature: HotKeyCenter.shortcutSignature, pressed: true) == .shortcut)
        #expect(HotKeyCenter.route(signature: HotKeyCenter.shortcutSignature, pressed: false) == .ignore)
        #expect(HotKeyCenter.route(signature: 0, pressed: true) == .ignore)
    }

    @Test func aShortcutOfYoursKeepsItsKey() {
        let key = Shortcut.snapSpotsDefault
        #expect(HotKeyCenter.canUseSnapKey(key, besides: []))
        #expect(HotKeyCenter.canUseSnapKey(key, besides: [.make(49, [.maskCommand])]))
        #expect(!HotKeyCenter.canUseSnapKey(key, besides: [key]))
    }

    @Test func plainKeysAreRefusedAndFKeysAllowed() {
        #expect(!HotKeyCenter.canUseSnapKey(.make(49, []), besides: []))
        #expect(!HotKeyCenter.canUseSnapKey(.make(0, .maskShift), besides: []))
        #expect(HotKeyCenter.canUseSnapKey(.make(96, []), besides: []))
        // The fn flag a recorded F-key carries doesn't make it a different key.
        #expect(!HotKeyCenter.canUseSnapKey(.make(96, .maskSecondaryFn), besides: [.make(96, [])]))
    }
}
