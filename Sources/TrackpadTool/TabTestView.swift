import SwiftUI

/// What the "Tab test" window shows. The names live only here and are dropped
/// when the window closes.
final class TabTestModel: ObservableObject {
    @Published private(set) var readings: [TabBrowser: BrowserReading] = [:]
    @Published private(set) var pending: Set<TabBrowser> = []
    @Published private(set) var accessibilityOff = false

    var isReading: Bool { !pending.isEmpty }

    typealias Reader = (TabBrowser, () -> Bool) -> BrowserReading

    private let isTrusted: () -> Bool
    private let reader: Reader
    private let run: (@escaping () -> Void) -> Void
    private let deliver: (@escaping () -> Void) -> Void
    private var cancel = CancelFlag()

    init(isTrusted: @escaping () -> Bool = { AX.isTrusted },
         reader: @escaping Reader = { TabReader.read($0, cancelled: $1) },
         run: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.global(qos: .userInitiated).async(execute: $0) },
         deliver: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }) {
        self.isTrusted = isTrusted
        self.reader = reader
        self.run = run
        self.deliver = deliver
    }

    /// Reads both browsers away from the main thread, each on its own, so a
    /// slow one doesn't hold up the other.
    func read() {
        guard !isReading else { return }
        readings = [:]
        accessibilityOff = !isTrusted()
        guard !accessibilityOff else { return }
        cancel = CancelFlag()
        pending = Set(TabBrowser.allCases)
        for browser in TabBrowser.allCases {
            run { [reader, deliver, cancel, weak self] in
                let reading = reader(browser, { cancel.isSet })
                deliver {
                    guard let self = self, !cancel.isSet else { return }
                    self.readings[browser] = reading
                    self.pending.remove(browser)
                }
            }
        }
    }

    /// Stops a running reading and forgets every name.
    func close() {
        cancel.set()
        readings = [:]
        pending = []
    }

    private final class CancelFlag {
        private let lock = NSLock()
        private var value = false

        var isSet: Bool {
            lock.lock(); defer { lock.unlock() }
            return value
        }

        func set() {
            lock.lock(); defer { lock.unlock() }
            value = true
        }
    }
}

/// The hidden "Tab test" window. The names are plain text: they can't be
/// selected, copied or saved.
struct TabTestView: View {
    @ObservedObject var model: TabTestModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if model.accessibilityOff {
                        Text("Accessibility is off, so nothing can be read. Turn on TrackpadTool in System Settings › Privacy & Security › Accessibility, then click Read again.")
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ForEach(TabBrowser.allCases, id: \.self) { browser in
                            part(browser)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            Divider()
            HStack {
                Spacer()
                Button("Read again") { model.read() }
                    .disabled(model.isReading)
            }
            .padding(12)
        }
        .textSelection(.disabled)
        .frame(minWidth: 420, minHeight: 360)
    }

    @ViewBuilder
    private func part(_ browser: TabBrowser) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: browser.name).font(.title3.weight(.semibold))
            if let reading = model.readings[browser] {
                Text(verbatim: reading.result.line).font(.headline)
                Text(verbatim: "Windows: \(reading.windows.count) · Tabs: \(reading.tabCount) · Time: \(reading.milliseconds) ms")
                    .foregroundStyle(.secondary)
                if reading.gaveUp {
                    Text("Gave up after 10 seconds. This is what was read until then.")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(reading.windows.enumerated()), id: \.offset) { _, window in
                    windowRows(window)
                }
            } else if model.pending.contains(browser) {
                Text("Reading…").foregroundStyle(.secondary)
            }
        }
    }

    private func windowRows(_ window: ReadWindow) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: window.title.isEmpty ? "(window without a title)" : window.title)
                .fontWeight(.medium)
                .padding(.top, 6)
            ForEach(Array(window.tabs.enumerated()), id: \.offset) { _, tab in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: tab.isActive ? "●" : "○")
                        .accessibilityHidden(true)
                    Text(verbatim: tab.name.isEmpty ? "(tab without a name)" : tab.name)
                    if tab.isActive {
                        Text("Active").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 14)
            }
        }
    }
}
