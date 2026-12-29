import AppKit
import ApplicationServices

// The hidden "Tab test": which windows and tabs of Chrome and Safari can be
// read with the Accessibility permission.
//
// Tab names and window titles are private. Nothing in this file writes them
// to the log, the breadcrumbs or the screen's output streams.

/// The browsers the tab test reads.
enum TabBrowser: CaseIterable {
    case chrome, safari

    var name: String {
        switch self {
        case .chrome: return "Chrome"
        case .safari: return "Safari"
        }
    }

    var bundleID: String {
        switch self {
        case .chrome: return "com.google.Chrome"
        case .safari: return "com.apple.Safari"
        }
    }
}

/// One element of a window: the live Accessibility element, or a made-up one
/// in the tests. Each value is only asked for when the search needs it.
protocol TabTreeNode {
    var role: String { get }
    var subrole: String { get }
    var title: String { get }
    /// The Accessibility description.
    var label: String { get }
    /// Nil when macOS doesn't say.
    var isSelected: Bool? { get }
    var children: [Self] { get }
}

struct ReadTab: Equatable {
    let name: String
    let isActive: Bool
}

struct ReadWindow: Equatable {
    let title: String
    let tabs: [ReadTab]
}

/// What was read from one browser.
struct BrowserReading: Equatable {
    enum Result: Equatable {
        case tabNames, titlesOnly, nothing, noWindows, notOpen

        var line: String {
            switch self {
            case .tabNames: return "Tab names can be read"
            case .titlesOnly: return "Only window titles can be read"
            case .nothing: return "Nothing can be read"
            case .noWindows: return "No windows found"
            case .notOpen: return "Not open"
            }
        }
    }

    var result: Result
    var windows: [ReadWindow] = []
    var milliseconds = 0
    var gaveUp = false

    var tabCount: Int { windows.reduce(0) { $0 + $1.tabs.count } }
}

/// The search and the choice of result line, without any live calls.
enum TabSearch {
    static let timeLimit: TimeInterval = 10
    /// Chrome's tab bar is about ten levels down.
    static let maxDepth = 25

    /// Reads one browser. `windows` returns nil when the browser doesn't answer.
    static func read<Node: TabTreeNode>(
        isOpen: Bool,
        windows: () -> [Node]?,
        now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        cancelled: () -> Bool = { false }
    ) -> BrowserReading {
        guard isOpen else { return BrowserReading(result: .notOpen) }
        let start = now()
        var stopped = false
        func stop() -> Bool {
            if !stopped { stopped = cancelled() || now() - start >= timeLimit }
            return stopped
        }

        let list = windows()
        var read: [ReadWindow] = []
        for window in list ?? [] {
            if stop() { break }
            let title = window.title
            var tabs: [ReadTab] = []
            search(window, depth: 0, inTabGroup: false, into: &tabs, stop: stop)
            read.append(ReadWindow(title: title, tabs: tabs))
        }

        let elapsed = now() - start
        let gaveUp = stopped || elapsed > timeLimit
        return BrowserReading(result: result(answered: list != nil, gaveUp: gaveUp, windows: read),
                              windows: read,
                              milliseconds: Int((elapsed * 1000).rounded()),
                              gaveUp: gaveUp)
    }

    /// The result line for a browser that is open.
    static func result(answered: Bool, gaveUp: Bool, windows: [ReadWindow]) -> BrowserReading.Result {
        if windows.contains(where: { $0.tabs.contains { !$0.name.isEmpty } }) { return .tabNames }
        if windows.contains(where: { !$0.title.isEmpty }) { return .titlesOnly }
        // No windows only counts when the browser answered in time.
        if windows.isEmpty && answered && !gaveUp { return .noWindows }
        return .nothing
    }

    /// Tabs are radio buttons with the tab subrole, or inside a tab group.
    /// Web pages are never looked into, so their own tab controls don't count.
    private static func search<Node: TabTreeNode>(
        _ node: Node, depth: Int, inTabGroup: Bool, into tabs: inout [ReadTab], stop: () -> Bool
    ) {
        if stop() { return }
        let role = node.role
        if role == "AXWebArea" { return }
        if role == (kAXRadioButtonRole as String), inTabGroup || node.subrole == "AXTabButton" {
            let title = node.title
            tabs.append(ReadTab(name: title.isEmpty ? node.label : title, isActive: node.isSelected == true))
            return
        }
        guard depth < maxDepth, !stop() else { return }
        let inside = inTabGroup || role == (kAXTabGroupRole as String)
        for child in node.children {
            if stop() { return }
            search(child, depth: depth + 1, inTabGroup: inside, into: &tabs, stop: stop)
        }
    }
}

// MARK: - Live Accessibility

private struct LiveTabNode: TabTreeNode {
    let element: AXUIElement

    var role: String { AX.string(element, kAXRoleAttribute as String) ?? "" }
    var subrole: String { AX.string(element, kAXSubroleAttribute as String) ?? "" }
    var title: String { AX.string(element, kAXTitleAttribute as String) ?? "" }
    var label: String { AX.string(element, kAXDescriptionAttribute as String) ?? "" }

    /// A tab button's value is 1 when it is the active tab.
    var isSelected: Bool? {
        AX.bool(element, kAXValueAttribute as String) ?? AX.bool(element, kAXSelectedAttribute as String)
    }

    var children: [LiveTabNode] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list.map { LiveTabNode(element: $0) }
    }
}

enum TabReader {
    /// Reads one browser. It only asks for values: nothing is clicked, set or
    /// brought forward. Waits on the browser, so not for the main thread.
    static func read(_ browser: TabBrowser, cancelled: () -> Bool) -> BrowserReading {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID)
            .filter { !$0.isTerminated }
        return TabSearch.read(isOpen: !apps.isEmpty, windows: { windows(of: apps.map(\.processIdentifier)) },
                              cancelled: cancelled)
    }

    private static func windows(of pids: [pid_t]) -> [LiveTabNode]? {
        var found: [AXUIElement] = []
        var answered = false
        for pid in pids {
            let windows = AX.windows(of: pid)
            // An empty list can also mean no answer: check that it talks at all.
            if !windows.isEmpty || AX.string(AXUIElementCreateApplication(pid), kAXRoleAttribute as String) != nil {
                answered = true
            }
            found += windows
        }
        return answered ? found.map { LiveTabNode(element: $0) } : nil
    }
}
