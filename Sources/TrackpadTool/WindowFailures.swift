import AppKit
import ApplicationServices

// Notes when snapping or minimizing doesn't happen. A line holds only fixed
// words: the action, the step, the error code and a broad kind of app. Never
// a window title, app name, identifier or path.

/// The broad group an app belongs to, worked out from its files on this Mac.
enum AppKind: String, CaseIterable {
    case apple = "Apple app"
    case electron = "web-based (Electron) app"
    case java = "Java app"
    case iOS = "iPad/iPhone app"
    case other = "other Mac app"
    case unknown = "unknown kind of app"

    static func detect(bundleURL: URL?, executableURL: URL?, identifier: String?) -> AppKind {
        let files = FileManager.default
        guard let bundle = bundleURL, bundle.pathExtension.lowercased() == "app" else {
            return executableURL?.lastPathComponent == "java" ? .java : .unknown
        }
        guard files.fileExists(atPath: bundle.path) else { return .unknown }
        if identifier?.hasPrefix("com.apple.") == true { return .apple }

        let contents = bundle.appendingPathComponent("Contents")
        func has(_ path: String, in folder: URL) -> Bool {
            files.fileExists(atPath: folder.appendingPathComponent(path).path)
        }
        let info = NSDictionary(contentsOf: contents.appendingPathComponent("Info.plist"))
            ?? NSDictionary(contentsOf: bundle.appendingPathComponent("Info.plist"))
        // An iPad app on a Mac is wrapped: Outer.app/Wrapper/Inner.app.
        if has("Wrapper", in: bundle) || has("WrappedBundle", in: bundle)
            || bundle.deletingLastPathComponent().lastPathComponent == "Wrapper"
            || info?["LSRequiresIPhoneOS"] as? Bool == true {
            return .iOS
        }
        if has("Frameworks/Electron Framework.framework", in: contents) { return .electron }
        if ["Java", "runtime", "jbr", "Resources/Java", "Resources/jre"].contains(where: { has($0, in: contents) }) {
            return .java
        }
        let plugIns = (try? files.contentsOfDirectory(atPath: contents.appendingPathComponent("PlugIns").path)) ?? []
        if plugIns.contains(where: { $0.hasSuffix(".jdk") || $0.hasSuffix(".jre") }) { return .java }
        return .other
    }

    private static let lock = NSLock()
    private static var known: [String: AppKind] = [:]

    /// The kind of a running app, remembered for as long as it runs.
    static func running(_ pid: pid_t) -> AppKind {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return .unknown }
        // With the start time, so a reused process number isn't mistaken.
        let key = "\(pid) \(app.launchDate?.timeIntervalSince1970 ?? 0)"
        lock.lock(); defer { lock.unlock() }
        if let kind = known[key] { return kind }
        let kind = detect(bundleURL: app.bundleURL, executableURL: app.executableURL,
                          identifier: app.bundleIdentifier)
        known[key] = kind
        return kind
    }
}

/// What the action was doing when it went wrong.
enum WindowStep: String {
    case finding = "finding the window"
    case reading = "reading the window"
    case moving = "moving the window"
    case minimizing = "minimizing the window"
    case bringingBack = "bringing the window back"
    case listing = "listing the app's windows"
    /// No error, but the app took more than a second in total.
    case waiting = "waiting for the app"
}

enum WindowFailure {
    static func meaning(_ error: AXError) -> String {
        switch error {
        case .success: return "took too long"
        case .failure: return "general failure"
        case .illegalArgument: return "request not accepted"
        case .invalidUIElement: return "the window is gone"
        case .cannotComplete: return "app did not answer"
        case .attributeUnsupported, .actionUnsupported, .parameterizedAttributeUnsupported,
             .notificationUnsupported: return "not supported"
        case .notImplemented: return "app does not offer this"
        case .apiDisabled: return "Accessibility is off"
        case .noValue: return "no value"
        default: return "other error"
        }
    }

    static func line(_ action: ActionKind, _ step: WindowStep, _ error: AXError, _ app: AppKind) -> String {
        "Window action failed: \(action.title) · \(step.rawValue) · \(meaning(error)) (error \(error.rawValue)) · \(app.rawValue)"
    }
}

/// The requests to other apps, so tests can put a made-up app in their place.
struct AppCalls {
    var copy: (AXUIElement, String) -> (AXError, CFTypeRef?)
    var set: (AXUIElement, String, CFTypeRef) -> AXError
    var perform: (AXUIElement, String) -> AXError
    var elementAt: (AXUIElement, CGPoint) -> (AXError, AXUIElement?)
    var now: () -> TimeInterval

    static let real = AppCalls(
        copy: { element, attribute in
            var value: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
            return (error, value)
        },
        set: { AXUIElementSetAttributeValue($0, $1 as CFString, $2) },
        perform: { AXUIElementPerformAction($0, $1 as CFString) },
        elementAt: { app, point in
            var element: AXUIElement?
            let error = AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &element)
            return (error, element)
        },
        now: { ProcessInfo.processInfo.systemUptime })
}

/// One run of a window action. Make one, ask each app through `app(_:)`, and
/// call `finish()` when the action is over.
final class WindowAction {
    let kind: ActionKind
    fileprivate let calls: AppCalls
    fileprivate let appKind: (pid_t) -> AppKind
    fileprivate let log: LogWriter
    fileprivate var failed = false
    fileprivate var changed = false
    private var apps: [pid_t: AppRequests] = [:]

    init(_ kind: ActionKind, calls: AppCalls = .real,
         appKind: @escaping (pid_t) -> AppKind = AppKind.running, log: LogWriter = Log.writer) {
        self.kind = kind
        self.calls = calls
        self.appKind = appKind
        self.log = log
    }

    /// The same one every time for an app, so an app that didn't answer
    /// stays skipped for the rest of the action.
    func app(_ pid: pid_t) -> AppRequests {
        if let known = apps[pid] { return known }
        let new = AppRequests(self, pid)
        apps[pid] = new
        return new
    }

    func finish() {
        for app in apps.values { app.noteIfSlow() }
        // Only an action that changed something counts as a success.
        if changed && !failed { log.flush() }
        apps = [:]
    }
}

/// The requests of one action to one app. After the first one that isn't
/// answered, nothing more is sent to that app.
final class AppRequests {
    let action: WindowAction
    let pid: pid_t
    private(set) var unanswered = false
    private var spent: TimeInterval = 0
    /// One action notes the same failure of an app once, however many
    /// requests or windows ran into it.
    private var noted: Set<String> = []

    fileprivate init(_ action: WindowAction, _ pid: pid_t) {
        self.action = action
        self.pid = pid
    }

    // MARK: Looking up

    func value(_ element: AXUIElement, _ attribute: String, step: WindowStep = .reading) -> CFTypeRef? {
        guard !unanswered else { return nil }
        let (error, value) = timed { action.calls.copy(element, attribute) }
        // Nothing there is normal; so is a window that can't say what sort it is.
        let sortCheck = attribute == kAXRoleAttribute || attribute == kAXSubroleAttribute
        if error != .success && error != .noValue && !(sortCheck && error == .attributeUnsupported) {
            note(error, step)
        }
        return error == .success ? value : nil
    }

    func element(_ element: AXUIElement, _ attribute: String, step: WindowStep = .finding) -> AXUIElement? {
        guard let v = value(element, attribute, step: step), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    func element(at point: CGPoint) -> AXUIElement? {
        guard !unanswered else { return nil }
        let app = AXUIElementCreateApplication(pid)
        let (error, element) = timed { action.calls.elementAt(app, point) }
        if error != .success && error != .noValue { note(error, .finding) }
        return error == .success ? element : nil
    }

    func windows() -> [AXUIElement] {
        guard pid != AX.ownPID else { return [] }
        let app = AXUIElementCreateApplication(pid)
        return value(app, kAXWindowsAttribute, step: .listing) as? [AXUIElement] ?? []
    }

    func string(_ element: AXUIElement, _ attribute: String) -> String? {
        value(element, attribute) as? String
    }

    func bool(_ element: AXUIElement, _ attribute: String) -> Bool? {
        (value(element, attribute) as? NSNumber)?.boolValue
    }

    func isStandardWindow(_ window: AXUIElement) -> Bool {
        string(window, kAXSubroleAttribute) == (kAXStandardWindowSubrole as String)
    }

    // MARK: Changing

    @discardableResult
    func set(_ element: AXUIElement, _ attribute: String, _ value: CFTypeRef, step: WindowStep) -> Bool {
        change(step) { action.calls.set(element, attribute, value) }
    }

    @discardableResult
    func set(_ element: AXUIElement, _ attribute: String, _ on: Bool, step: WindowStep) -> Bool {
        set(element, attribute, (on ? kCFBooleanTrue : kCFBooleanFalse) as CFTypeRef, step: step)
    }

    func perform(_ element: AXUIElement, _ name: String, step: WindowStep) {
        change(step) { action.calls.perform(element, name) }
    }

    // MARK: Noting

    @discardableResult
    private func change(_ step: WindowStep, _ request: () -> AXError) -> Bool {
        guard !unanswered else { return false }
        let error = timed(request)
        guard error == .success else {
            note(error, step)
            return false
        }
        action.changed = true
        return true
    }

    private func timed<T>(_ request: () -> T) -> T {
        let start = action.calls.now()
        defer { spent += action.calls.now() - start }
        return request()
    }

    private func note(_ error: AXError, _ step: WindowStep) {
        if error == .cannotComplete { unanswered = true }
        record(WindowFailure.line(action.kind, step, error, action.appKind(pid)))
    }

    private func record(_ line: String) {
        action.failed = true
        if noted.insert(line).inserted { action.log.failed(line) }
    }

    fileprivate func noteIfSlow() {
        guard noted.isEmpty, spent > 1 else { return }
        record(WindowFailure.line(action.kind, .waiting, .success, action.appKind(pid)))
    }
}

/// Writes log lines and counts a window failure that repeats: the first one
/// is written at once, the ones after it as one line with a count when the
/// run ends. Safe to use from several threads; `sink` must not log itself.
final class LogWriter {
    private let lock = NSLock()
    private let sink: (_ level: String, _ message: String) -> Void
    private let now: () -> Date
    private var last: String?
    private var more = 0
    private var lastAt = Date()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    init(now: @escaping () -> Date = { Date() }, sink: @escaping (_ level: String, _ message: String) -> Void) {
        self.now = now
        self.sink = sink
    }

    /// Any other log line. It ends a run of repeats.
    func write(_ level: String, _ message: String) {
        lock.lock(); defer { lock.unlock() }
        endRun()
        sink(level, message)
    }

    func failed(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        if line == last {
            more += 1
            lastAt = now()
            return
        }
        endRun()
        last = line
        sink("WARN", line)
    }

    /// Writes the pending count: after a successful window action, before
    /// the log is read and when quitting.
    func flush() {
        lock.lock(); defer { lock.unlock() }
        endRun()
    }

    /// Forgets the pending count (the log is being cleared).
    func discard() {
        lock.lock(); defer { lock.unlock() }
        last = nil
        more = 0
    }

    private func endRun() {
        if more > 0 {
            sink("WARN", "Same window failure \(more) more \(more == 1 ? "time" : "times") (\(more + 1) in total), last at \(Self.timeFormatter.string(from: lastAt))")
        }
        last = nil
        more = 0
    }
}
