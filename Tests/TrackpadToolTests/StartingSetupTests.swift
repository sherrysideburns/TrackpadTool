import AppKit
import SwiftUI
import Testing
@testable import TrackpadTool

/// The choice on the welcome window. Everything here works on settings in
/// memory: the saved settings file is never read or written.
@Suite struct StartingSetupTests {
    // SwiftUI has a `Settings` too.
    private typealias Settings = TrackpadTool.Settings

    private func rowsOn(_ s: Settings) -> Set<MoveRow> {
        Set(MoveRow.allCases.filter { s.comboRowIsOn($0) })
    }

    private func boundGestures(_ s: Settings) -> [String: ActionKind] {
        s.bindings.mapValues(\.kind).filter { $0.value != .macDefault }
    }

    private func extrasOn(_ s: Settings) -> [MoveRow] {
        MoveRow.extras.filter { s.isOn($0.module) }
    }

    @Test func offersTheThreeCombosAndNone() {
        #expect(StartingSetup.allCases.map(\.title) == ["Everyday", "Window manager", "Music remote", "Start without a combo"])
        #expect(StartingSetup.allCases.compactMap { $0.combo?.id } == MoveCatalog.combos.map(\.id))
        #expect(StartingSetup.noCombo.rows.isEmpty)
        #expect(WelcomeModel().choice == .chill)
    }

    @Test func chillTurnsOnExactlyItsRows() {
        let s = StartingSetup.chill.settings
        #expect(rowsOn(s) == [.threeSwipes, .threeClick, .corners])
        #expect(boundGestures(s) == [
            "3-swipeUp": .restoreHiddenApps, "3-swipeDown": .hideAllApps,
            "3-swipeLeft": .windowSwitcher, "3-swipeRight": .windowSwitcher,
            "3-click": .middleClick,
            "corner-topLeft": .volumeDown, "corner-topRight": .volumeUp,
            "corner-bottomLeft": .playPause, "corner-bottomRight": .nextTrack,
        ])
    }

    @Test func workTurnsOnExactlyItsRows() {
        let s = StartingSetup.work.settings
        #expect(rowsOn(s) == [.threeSwipes, .fourSwipes, .threeClick, .fourClick])
        #expect(boundGestures(s) == [
            "3-swipeUp": .restoreMinimizedWindow, "3-swipeDown": .minimizeWindow,
            "3-swipeLeft": .windowSwitcher, "3-swipeRight": .windowSwitcher,
            "4-swipeUp": .toggleMaximizeWindow, "4-swipeDown": .minimizeWindow,
            "4-swipeLeft": .snapLeft, "4-swipeRight": .snapRight,
            "3-click": .middleClick, "4-click": .showDesktop,
        ])
    }

    @Test func musicTurnsOnExactlyItsRows() {
        let s = StartingSetup.music.settings
        #expect(rowsOn(s) == [.threeSwipes, .threeClick, .corners])
        #expect(boundGestures(s) == [
            "3-swipeUp": .volumeSlider, "3-swipeDown": .volumeSlider,
            "3-swipeLeft": .previousTrack, "3-swipeRight": .nextTrack,
            "3-click": .playPause,
            "corner-topLeft": .volumeDown, "corner-topRight": .volumeUp,
            "corner-bottomLeft": .playPause, "corner-bottomRight": .nextTrack,
        ])
    }

    @Test(arguments: StartingSetup.allCases)
    func leavesExtrasAndShortcutsOff(_ setup: StartingSetup) {
        let s = setup.settings
        #expect(extrasOn(s).isEmpty)
        #expect(s.keyShortcuts.isEmpty)
        #expect(s.apps.isEmpty)
        // Or the next start would switch TipTap and the others on again.
        #expect(s.allModulesSwitchedOn)
        // Every action stays available to pick.
        #expect(ModuleID.allCases.filter { $0.kind == .actions }.allSatisfy { s.isOn($0) })
    }

    @Test func withoutAComboEverythingIsLeftToMacOS() {
        let s = StartingSetup.noCombo.settings
        #expect(rowsOn(s).isEmpty)
        #expect(boundGestures(s).isEmpty)
        #expect(Gesture.allCases.allSatisfy { s.resolve($0, app: nil).kind == .macDefault })
    }

    @Test func aNewInstallStartsWithNothingSwitchedOn() {
        let s = Settings.whenNothingLoaded(fileExists: false)
        #expect(s == Settings.starting(with: nil))
        #expect(boundGestures(s).isEmpty)
        #expect(extrasOn(s).isEmpty)
        #expect(s.keyShortcuts.isEmpty)
    }

    @Test func anUnreadableFileStillGivesTheWindowsStyleSetup() {
        #expect(Settings.whenNothingLoaded(fileExists: true) == Settings.windowsStyle)
    }

    @Test func aSavedStartLoadsBackUnchanged() throws {
        var s = StartingSetup.work.settings
        let data = try JSONEncoder().encode(s)
        s = try JSONDecoder().decode(Settings.self, from: data)
        let changed = s.upgrade()
        #expect(!changed)
        #expect(s == StartingSetup.work.settings)
    }

    @Test func cornersTheComboUsesGetASize() {
        var s = Settings.empty
        for c in Corner.allCases { s.cornerSizes[c.rawValue] = .off }
        SettingsStore.put(MoveCatalog.combos[0], into: &s, find: MoveCatalog.move)
        #expect(Corner.allCases.allSatisfy { s.cornerSize($0) != .off })
    }

    @Test(arguments: [StartingSetup.chill, .work, .music])
    func isRecognisedAsThatComboAndNoOther(_ setup: StartingSetup) {
        let s = setup.settings
        let matching = MoveCatalog.combos.filter { s.matches($0, find: MoveCatalog.move) }
        #expect(matching.map(\.id) == [setup.rawValue])
    }

    @Test func noComboAndAChangedRowAreNotRecognised() {
        let none = StartingSetup.noCombo.settings
        #expect(!MoveCatalog.combos.contains { none.matches($0, find: MoveCatalog.move) })
        var changed = StartingSetup.chill.settings
        changed.bindings[Gesture.threeClick.key] = ActionConfig(kind: .mute)
        #expect(!MoveCatalog.combos.contains { changed.matches($0, find: MoveCatalog.move) })
    }

    @Test func theReadyCombosHaveTheirNewNames() {
        #expect(MoveCatalog.combos.map(\.name) == ["Everyday", "Window manager", "Music remote"])
        #expect(!MoveCatalog.combos.contains { ["Chill", "Work", "Music"].contains($0.name) })
    }

    @Test func theRenamedTilesShowTheirNewNamesAndLines() {
        let renamed: [(id: String, name: String, summary: String)] = [
            ("threeSwipes.windows", "Hide & switch", "apps away and back"),
            ("fourSwipes.windows", "Hide & switch", "apps away and back"),
            ("threeSwipes.media", "Volume & tracks", "for your music"),
            ("fourSwipes.media", "Volume & tracks", "for your music"),
            ("threeSwipes.overview", "Desktops", "everything at a glance"),
            ("fourSwipes.overview", "Desktops", "everything at a glance"),
            ("corners.media", "Music buttons", "play, next, volume"),
            ("corners.overview", "See everything", "desktop, Mission Control"),
        ]
        for tile in renamed {
            let move = MoveCatalog.move(tile.id)
            #expect(move?.name == tile.name, "\(tile.id)")
            #expect(move?.summary == tile.summary, "\(tile.id)")
        }
    }

    @Test func theOtherTileNamesAreUnchanged() {
        #expect(MoveCatalog.move("threeSwipes.minimize")?.name == "Minimize")
        #expect(MoveCatalog.move("threeSwipes.snapping")?.name == "Snapping")
        #expect(MoveCatalog.move("threeSwipes.tabs")?.name == "Tabs")
        #expect(MoveCatalog.move("threeClick.middle")?.name == "Middle click")
        #expect(MoveCatalog.move("threeClick.playPause")?.name == "Play or pause")
        #expect(MoveCatalog.move("threeClick.hideAll")?.name == "Hide all apps")
        #expect(MoveCatalog.move("threeClick.mute")?.name == "Mute")
        #expect(MoveCatalog.move("threeClick.desktop")?.name == "Show desktop")
        #expect(MoveCatalog.move("threeClick.missionControl")?.name == "Mission Control")
        #expect(MoveCatalog.move("tipTap.copyPaste")?.name == "Copy and paste")
        #expect(MoveCatalog.move("tipTap.tracks")?.name == "Tracks")
        #expect(MoveCatalog.move("edgeSwipes.spaces")?.name == "Spaces")
        #expect(MoveCatalog.move("edgeSwipes.clear")?.name == "Clear desk")
        #expect(MoveCatalog.move("forcePress.screenshot")?.name == "Screenshot")
    }

    @Test func theHiddenIDsOfCombosAndTilesAreUnchanged() {
        // Saved setups and combo files point to these ids, so they must not change.
        #expect(MoveCatalog.combos.map(\.id) == ["chill", "work", "music"])
        #expect(MoveCatalog.combos[0].moves[.threeSwipes] == "threeSwipes.windows")
        #expect(MoveCatalog.combos[0].moves[.corners] == "corners.media")
        #expect(MoveCatalog.combos[1].moves[.fourSwipes] == "fourSwipes.snapping")
        #expect(MoveCatalog.combos[2].moves[.threeSwipes] == "threeSwipes.media")
        #expect(MoveCatalog.all.map(\.id) == [
            "threeSwipes.windows", "threeSwipes.minimize", "threeSwipes.snapping",
            "threeSwipes.media", "threeSwipes.tabs", "threeSwipes.overview",
            "fourSwipes.windows", "fourSwipes.minimize", "fourSwipes.snapping",
            "fourSwipes.media", "fourSwipes.tabs", "fourSwipes.overview",
            "threeClick.middle", "threeClick.playPause", "threeClick.hideAll",
            "threeClick.mute", "threeClick.desktop", "threeClick.missionControl",
            "fourClick.middle", "fourClick.playPause", "fourClick.hideAll",
            "fourClick.mute", "fourClick.desktop", "fourClick.missionControl",
            "corners.media", "corners.snapping", "corners.overview",
            "tipTap.tabs", "tipTap.copyPaste", "tipTap.tracks",
            "edgeSwipes.spaces", "edgeSwipes.snapping", "edgeSwipes.clear",
            "forcePress.middle", "forcePress.playPause", "forcePress.screenshot",
        ])
    }

    /// A 13-inch MacBook at its smallest usual size is 800 points high, less
    /// the menu bar, the Dock and the title bar.
    @MainActor @Test func theFirstStartWindowFitsOnAMacBookScreen() {
        _ = NSApplication.shared
        let view = WelcomeView(status: StatusWatcher.shared, choosesSetup: true) { _ in }
        let size = NSHostingView(rootView: view).fittingSize
        #expect(size.width == 560)
        #expect(size.height > 300 && size.height <= 680, "height is \(size.height)")
    }
}
