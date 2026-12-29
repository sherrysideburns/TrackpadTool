import AppKit
import ApplicationServices
import Testing
@testable import TrackpadTool

/// Collects what would go into the log.
final class Lines {
    var all: [String] = []
    lazy var writer = LogWriter(now: { Date(timeIntervalSince1970: 0) }) { [unowned self] _, message in
        all.append(message)
    }
}

@Suite struct WindowFailureLineTests {
    @Test func lineHasActionStepErrorAndKind() {
        #expect(WindowFailure.line(.snapLeft, .moving, .cannotComplete, .electron)
            == "Window action failed: Snap left half · moving the window · app did not answer (error -25204) · web-based (Electron) app")
    }

    @Test func everyLineNamesExactlyOneKind() {
        for kind in AppKind.allCases {
            let line = WindowFailure.line(.minimizeWindow, .minimizing, .failure, kind)
            #expect(AppKind.allCases.filter { line.hasSuffix("· \($0.rawValue)") } == [kind])
        }
    }
}

@Suite struct AppKindTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("kinds-\(UUID().uuidString)")

    /// A made-up app folder.
    func app(_ name: String, contains paths: [String] = [], info: [String: Any]? = nil) throws -> URL {
        let bundle = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: bundle.appendingPathComponent("Contents"),
                                                withIntermediateDirectories: true)
        for path in paths {
            try FileManager.default.createDirectory(at: bundle.appendingPathComponent(path),
                                                    withIntermediateDirectories: true)
        }
        if let info = info {
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: bundle.appendingPathComponent("Contents/Info.plist"))
        }
        return bundle
    }

    func kind(_ bundle: URL?, id: String? = "org.example.app", program: String = "app") -> AppKind {
        AppKind.detect(bundleURL: bundle, executableURL: URL(fileURLWithPath: "/tmp/x/\(program)"), identifier: id)
    }

    @Test func eachKindIsRecognised() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(kind(try app("Apple.app"), id: "com.apple.finder") == .apple)
        #expect(kind(try app("Wrapped.app", contains: ["Wrapper"])) == .iOS)
        #expect(kind(try app("Phone.app", info: ["LSRequiresIPhoneOS": true])) == .iOS)
        #expect(kind(try app("Web.app", contains: ["Contents/Frameworks/Electron Framework.framework"])) == .electron)
        #expect(kind(try app("Ide.app", contains: ["Contents/jbr"])) == .java)
        #expect(kind(try app("Old.app", contains: ["Contents/Java"])) == .java)
        #expect(kind(try app("Jdk.app", contains: ["Contents/PlugIns/17.jdk"])) == .java)
        #expect(kind(try app("Plain.app")) == .other)
    }

    @Test func withoutAnAppBundleOnlyJavaIsKnown() {
        #expect(kind(nil, id: nil, program: "java") == .java)
        #expect(kind(URL(fileURLWithPath: "/tmp/jdk/bin"), id: nil, program: "java") == .java)
        #expect(kind(nil, id: nil, program: "tool") == .unknown)
        #expect(kind(URL(fileURLWithPath: "/nowhere/Gone.app")) == .unknown)
    }
}

/// Made-up apps. A "window" is just an element with its own number, which
/// nothing is ever sent to.
final class FakeApps {
    var requests: [(pid: pid_t, attribute: String)] = []
    /// What an app answers for an attribute, when not all goes well.
    var errors: [String: AXError] = [:]
    var seconds: TimeInterval = 0
    private var time: TimeInterval = 0
    let lines = Lines()

    static func window(of pid: pid_t) -> AXUIElement { AXUIElementCreateApplication(pid + 1000) }

    func fail(_ pid: pid_t, _ attribute: String, _ error: AXError) { errors["\(pid) \(attribute)"] = error }

    private func answer(_ element: AXUIElement, _ attribute: String) -> (pid_t, AXError) {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        if pid > 1000 { pid -= 1000 }
        requests.append((pid, attribute))
        time += seconds
        return (pid, errors["\(pid) \(attribute)"] ?? .success)
    }

    private func value(_ pid: pid_t, _ attribute: String) -> CFTypeRef? {
        var point = CGPoint(x: 10, y: 40), size = CGSize(width: 300, height: 200)
        switch attribute {
        case kAXWindowsAttribute: return [Self.window(of: pid)] as CFArray
        case kAXFocusedWindowAttribute: return Self.window(of: pid)
        case kAXSubroleAttribute: return kAXStandardWindowSubrole as CFString
        case kAXMinimizedAttribute: return kCFBooleanFalse
        case kAXPositionAttribute: return AXValueCreate(.cgPoint, &point)
        case kAXSizeAttribute: return AXValueCreate(.cgSize, &size)
        default: return nil
        }
    }

    func action(_ kind: ActionKind) -> WindowAction {
        let calls = AppCalls(
            copy: { [unowned self] element, attribute in
                let (pid, error) = answer(element, attribute)
                return (error, error == .success ? value(pid, attribute) : nil)
            },
            set: { [unowned self] element, attribute, _ in answer(element, "set " + attribute).1 },
            perform: { [unowned self] element, name in answer(element, name).1 },
            elementAt: { _, _ in (.noValue, nil) },
            now: { [unowned self] in time })
        return WindowAction(kind, calls: calls, appKind: { _ in .other }, log: lines.writer)
    }

    /// Snaps or minimizes app 1's front window.
    func run(_ kind: ActionKind) {
        let action = action(kind)
        defer { action.finish() }
        let requests = action.app(1)
        guard let window = WindowSnapper.focusedWindow(requests) else { return }
        WindowSnapper.perform(window, requests)
    }
}

@Suite struct WindowActionTests {
    @Test func unansweredRequestIsLoggedAndNothingMoreIsSent() {
        let apps = FakeApps()
        apps.fail(1, kAXPositionAttribute, .cannotComplete)
        apps.run(.snapLeft)
        #expect(apps.requests.map(\.attribute) == [kAXFocusedWindowAttribute, kAXPositionAttribute])
        #expect(apps.lines.all == [WindowFailure.line(.snapLeft, .reading, .cannotComplete, .other)])
    }

    // Centering needs a screen to work out where the window goes.
    @Test(.enabled(if: !NSScreen.screens.isEmpty)) func unansweredMoveStopsAtTheFirstRequest() {
        let apps = FakeApps()
        apps.fail(1, "set " + kAXSizeAttribute, .cannotComplete)
        apps.run(.centerWindow)
        #expect(apps.requests.last?.attribute == "set " + kAXSizeAttribute)
        #expect(apps.requests.filter { $0.attribute.hasPrefix("set ") }.count == 1)
        #expect(apps.lines.all == [WindowFailure.line(.centerWindow, .moving, .cannotComplete, .other)])
    }

    @Test(.enabled(if: !NSScreen.screens.isEmpty)) func errorWhenMovingIsNotedOncePerAction() {
        let apps = FakeApps()
        apps.fail(1, "set " + kAXSizeAttribute, .failure)
        for _ in 0..<5 { apps.run(.centerWindow) }
        apps.lines.writer.flush()
        #expect(apps.lines.all.first == WindowFailure.line(.centerWindow, .moving, .failure, .other))
        #expect(apps.lines.all.count == 2)
        #expect(apps.lines.all.last?.contains("4 more times (5 in total)") == true)
    }

    @Test func nothingToActOnAndSortChecksAreNotLogged() {
        let apps = FakeApps()
        apps.fail(1, kAXFocusedWindowAttribute, .noValue)
        apps.run(.snapLeft)
        apps.fail(2, kAXSubroleAttribute, .attributeUnsupported)
        let action = apps.action(.minimizeAllWindows)
        #expect(ActionRunner.minimize([2], action).isEmpty)
        action.finish()
        #expect(apps.lines.all.isEmpty)
    }

    @Test func slowAppWithoutErrorIsLoggedAsTakingTooLong() {
        let apps = FakeApps()
        apps.seconds = 0.3
        let action = apps.action(.minimizeAllWindows)
        #expect(ActionRunner.minimize([1], action).count == 1)
        action.finish()
        #expect(apps.lines.all == [WindowFailure.line(.minimizeAllWindows, .waiting, .success, .other)])
    }

    @Test func oneSecondIsMeasuredPerApp() {
        let apps = FakeApps()
        apps.seconds = 0.2   // 0.8 s for each app, 1.6 s together
        let action = apps.action(.minimizeAllWindows)
        _ = ActionRunner.minimize([1, 2], action)
        action.finish()
        #expect(apps.lines.all.isEmpty)
    }

    @Test func hangingAppIsSkippedAndTheOthersCarryOn() {
        let apps = FakeApps()
        apps.fail(1, kAXWindowsAttribute, .cannotComplete)
        apps.fail(2, "set " + kAXMinimizedAttribute, .cannotComplete)
        let action = apps.action(.minimizeAllWindows)
        let minimized = ActionRunner.minimize([1, 2, 3], action)
        ActionRunner.unminimize([(FakeApps.window(of: 1), 1)], action)
        action.finish()
        #expect(apps.requests.filter { $0.pid == 1 }.count == 1)
        #expect(apps.requests.filter { $0.pid == 2 }.last?.attribute == "set " + kAXMinimizedAttribute)
        #expect(minimized.map(\.pid) == [3])
        #expect(apps.lines.all == [
            WindowFailure.line(.minimizeAllWindows, .listing, .cannotComplete, .other),
            WindowFailure.line(.minimizeAllWindows, .minimizing, .cannotComplete, .other),
        ])
    }

    @Test func successfulActionEndsTheRun() {
        let apps = FakeApps()
        apps.lines.writer.failed("A")
        apps.lines.writer.failed("A")
        let action = apps.action(.minimizeAllWindows)
        _ = ActionRunner.minimize([1], action)
        action.finish()
        #expect(apps.lines.all.count == 2)
        #expect(apps.lines.all.last?.contains("1 more time (2 in total)") == true)
    }
}

@Suite struct RepeatedFailureTests {
    @Test func fiveInARowAreOneLineAndOneCount() {
        let lines = Lines()
        for _ in 0..<5 { lines.writer.failed("A") }
        #expect(lines.all == ["A"])
        lines.writer.flush()
        lines.writer.flush()
        #expect(lines.all.count == 2)
        #expect(lines.all[1].hasPrefix("Same window failure 4 more times (5 in total), last at "))
    }

    @Test func anotherFailureOrLineEndsTheRun() {
        let lines = Lines()
        lines.writer.failed("A")
        lines.writer.failed("A")
        lines.writer.failed("B")
        lines.writer.failed("B")
        lines.writer.write("INFO", "Quit normally")
        lines.writer.failed("B")
        #expect(lines.all.count == 6)
        #expect(lines.all[1].hasPrefix("Same window failure 1 more time (2 in total)"))
        #expect(lines.all[2] == "B")
        #expect(lines.all[3].hasPrefix("Same window failure 1 more time"))
        #expect(lines.all[4...] == ["Quit normally", "B"])
    }

    @Test func clearingTheLogForgetsTheCount() {
        let lines = Lines()
        lines.writer.failed("A")
        lines.writer.failed("A")
        lines.writer.discard()
        lines.writer.flush()
        #expect(lines.all == ["A"])
    }

    @Test func countsFromSeveralThreads() {
        let lines = Lines()
        let writer = lines.writer
        DispatchQueue.concurrentPerform(iterations: 100) { _ in writer.failed("A") }
        writer.flush()
        #expect(lines.all.count == 2)
        #expect(lines.all.last?.contains("(100 in total)") == true)
    }
}
