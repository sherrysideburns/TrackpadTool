import Foundation
import Testing
@testable import TrackpadTool

/// A made-up element of a window.
private struct FakeNode: TabTreeNode {
    var role = "AXGroup"
    var subrole = ""
    var title = ""
    var label = ""
    var isSelected: Bool?
    var children: [FakeNode] = []
}

private func tab(_ title: String, label: String = "", active: Bool? = false, subrole: String = "AXTabButton") -> FakeNode {
    FakeNode(role: "AXRadioButton", subrole: subrole, title: title, label: label, isSelected: active)
}

private func window(_ title: String, _ children: [FakeNode] = []) -> FakeNode {
    FakeNode(role: "AXWindow", title: title, children: children)
}

private func tabBar(_ tabs: [FakeNode]) -> FakeNode {
    FakeNode(children: [FakeNode(role: "AXTabGroup", children: [FakeNode(children: tabs)])])
}

private func read(_ windows: [FakeNode]?, isOpen: Bool = true) -> BrowserReading {
    TabSearch.read(isOpen: isOpen, windows: { windows }, now: { 0 })
}

@Suite struct TabReaderTests {
    @Test func severalTabsWithTheActiveOneMarked() {
        let reading = read([window("Second", [tabBar([
            tab("First"), tab("", label: "Second", active: true), tab("Third", active: nil, subrole: ""),
        ])])])
        #expect(reading.result == .tabNames)
        #expect(reading.result.line == "Tab names can be read")
        #expect(reading.windows == [ReadWindow(title: "Second", tabs: [
            ReadTab(name: "First", isActive: false),
            ReadTab(name: "Second", isActive: true),
            ReadTab(name: "Third", isActive: false),
        ])])
        #expect(reading.tabCount == 3)
        #expect(!reading.gaveUp)
    }

    @Test func oneTabWithoutATabBarGivesTheWindowTitleOnly() {
        let reading = read([window("Only page", [FakeNode(role: "AXButton", title: "Back")])])
        #expect(reading.result == .titlesOnly)
        #expect(reading.result.line == "Only window titles can be read")
        #expect(reading.windows == [ReadWindow(title: "Only page", tabs: [])])
    }

    @Test func noWindows() {
        let reading = read([])
        #expect(reading.result == .noWindows)
        #expect(reading.result.line == "No windows found")
    }

    @Test func browserNotOpen() {
        var asked = false
        let reading = TabSearch.read(isOpen: false, windows: { () -> [FakeNode]? in asked = true; return [] })
        #expect(reading.result == .notOpen)
        #expect(reading.result.line == "Not open")
        #expect(!asked)
    }

    @Test func nothingCanBeRead() {
        #expect(read(nil).result == .nothing)
        #expect(read([window("", [tabBar([tab("")])])]).result == .nothing)
        #expect(read(nil).result.line == "Nothing can be read")
    }

    @Test func webPageContentIsSkipped() {
        // A page with its own tab controls, one of them looking just like a
        // browser tab, inside the tab group Safari puts around its pages.
        let page = FakeNode(role: "AXWebArea", children: [
            tabBar([tab("Inside the page")]), tab("Also inside the page"),
        ])
        let content = FakeNode(role: "AXTabGroup", children: [FakeNode(role: "AXScrollArea", children: [page])])
        let reading = read([window("A page", [tabBar([tab("Real tab", active: true)]), content])])
        #expect(reading.windows.first?.tabs == [ReadTab(name: "Real tab", isActive: true)])
    }

    @Test func otherRadioButtonsAreNotTabs() {
        let reading = read([window("Settings", [tab("A choice", subrole: "")])])
        #expect(reading.tabCount == 0)
    }

    @Test func theSearchStopsAtTheDepthLimit() {
        var deep = tab("Too deep")
        for _ in 0...TabSearch.maxDepth { deep = FakeNode(children: [deep]) }
        #expect(read([window("Deep", [deep])]).tabCount == 0)
    }

    @Test func givesUpAfterTheTimeLimitAndKeepsWhatItRead() {
        var time: TimeInterval = 0
        // Every look at the clock takes a quarter of a second: enough to get
        // to the tab bar and read some of its tabs, not all of them.
        let many = (1...30).map { tab("Tab \($0)") }
        let reading = TabSearch.read(isOpen: true,
                                     windows: { [window("Slow", [tabBar(many)]), window("Never reached")] },
                                     now: { defer { time += 0.25 }; return time })
        #expect(reading.gaveUp)
        #expect(reading.windows.count == 1)
        #expect(reading.tabCount > 0 && reading.tabCount < 30)
        #expect(reading.milliseconds >= 10_000)
        #expect(reading.result == .tabNames)
    }

    @Test func aSlowAnswerWithNothingReadIsNotCalledNoWindows() {
        var time: TimeInterval = 0
        let reading = TabSearch.read(isOpen: true, windows: { () -> [FakeNode]? in time = 11; return [] },
                                     now: { time })
        #expect(reading.gaveUp)
        #expect(reading.result == .nothing)
    }

    @Test func namesNeverReachTheBreadcrumbs() {
        _ = read([window("Secret window 7Q", [tabBar([tab("Secret tab 7Q")])])])
        #expect(!Log.recentActivity.contains("7Q"))
    }

    /// The problem report is built from the log, so the tab test must not
    /// write to it or print.
    @Test func theTabTestFilesNeverLogOrPrint() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/TrackpadTool")
        for file in ["TabReader.swift", "TabTestView.swift"] {
            let code = try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8)
            for call in ["Log.", "print(", "NSLog(", "os_log(", "debugPrint(", "dump(", "NSPasteboard"] {
                #expect(!code.contains(call), "\(file) uses \(call)")
            }
        }
    }
}

@Suite struct TabTestModelTests {
    private let found = BrowserReading(result: .tabNames,
                                       windows: [ReadWindow(title: "W", tabs: [ReadTab(name: "T", isActive: true)])])

    /// A model whose readings only run when the test says so.
    private func model(trusted: Bool = true, pending: Pending) -> TabTestModel {
        TabTestModel(isTrusted: { trusted },
                     reader: { [found] _, _ in found },
                     run: { pending.work.append($0) },
                     deliver: { $0() })
    }

    private final class Pending {
        var work: [() -> Void] = []
        func finish() {
            let now = work
            work = []
            now.forEach { $0() }
        }
    }

    @Test func readsBothBrowsersAndReadsAgain() {
        let pending = Pending()
        let model = model(pending: pending)
        model.read()
        #expect(model.isReading)
        #expect(pending.work.count == 2)
        model.read()   // ignored while reading
        #expect(pending.work.count == 2)
        pending.finish()
        #expect(!model.isReading)
        #expect(model.readings == [.chrome: found, .safari: found])
        model.read()
        #expect(model.readings.isEmpty)
        #expect(pending.work.count == 2)
    }

    @Test func closingDuringAReadingDropsTheNames() {
        let pending = Pending()
        let model = model(pending: pending)
        model.read()
        model.close()
        pending.finish()
        #expect(model.readings.isEmpty)
        #expect(!model.isReading)
    }

    @Test func closingAfterAReadingDropsTheNames() {
        let pending = Pending()
        let model = model(pending: pending)
        model.read()
        pending.finish()
        model.close()
        #expect(model.readings.isEmpty)
    }

    @Test func accessibilityOffReadsNothing() {
        let pending = Pending()
        let model = model(trusted: false, pending: pending)
        model.read()
        #expect(model.accessibilityOff)
        #expect(pending.work.isEmpty)
        #expect(model.readings.isEmpty)
    }
}
