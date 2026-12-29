import Foundation
import Testing
@testable import TrackpadTool

@Suite struct CalibrateButtonSettingTests {
    private func load(_ json: String) throws -> Settings {
        try JSONDecoder().decode(Settings.self, from: Data(json.utf8))
    }

    @Test func newSettingsShowTheButton() {
        #expect(Settings().showCalibrateInMenu == true)
        #expect(Settings.windowsStyle.showCalibrateInMenu == true)
    }

    @Test func olderSettingsLoadWithButtonOnAndKeepTheRest() throws {
        let old = """
        {"version":3,"enabled":false,"advancedMode":true,"forceCalibration":0.42,"minimizeUnderPointer":true}
        """
        let s = try load(old)
        #expect(s.showCalibrateInMenu == true)
        #expect(s.forceCalibration == 0.42)
        #expect(s.enabled == false)
        #expect(s.advancedMode == true)
        #expect(s.minimizeUnderPointer == true)
        #expect(s.version == 3)
    }

    @Test func offStaysOffAfterSavingAndLoading() throws {
        var s = Settings()
        s.showCalibrateInMenu = false
        s.forceCalibration = 0.3
        let data = try JSONEncoder().encode(s)
        let back = try JSONDecoder().decode(Settings.self, from: data)
        #expect(back.showCalibrateInMenu == false)
        #expect(back == s)
    }

    @Test func unreadableValueLoadsAsOnAndKeepsTheRest() throws {
        let broken = """
        {"version":3,"forceCalibration":0.5,"showCalibrateInMenu":"nope"}
        """
        let s = try load(broken)
        #expect(s.showCalibrateInMenu == true)
        #expect(s.forceCalibration == 0.5)
    }

    @Test func restoringDefaultsTurnsItBackOn() {
        var s = Settings.windowsStyle
        s.showCalibrateInMenu = false
        s = .windowsStyle
        #expect(s.showCalibrateInMenu == true)
    }
}
