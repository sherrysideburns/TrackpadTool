import AppKit
import ApplicationServices

/// Makes positions for a move call that may be slow, on its own queue. Only
/// the newest position waits; older ones are skipped, never queued. Each
/// successful call is timed, and after a failed one nothing more is moved.
final class LatestMover {
    private let queue: DispatchQueue
    private let move: (CGPoint) -> Bool
    private let onFailure: () -> Void
    private let lock = NSLock()
    /// Guarded by `lock`.
    private var pending: CGPoint?
    private var draining = false
    /// Only used on `queue`.
    private var times = FollowTimes()
    private var failed = false

    /// `onFailure` is called on `queue`, once.
    init(queue: DispatchQueue, move: @escaping (CGPoint) -> Bool, onFailure: @escaping () -> Void = {}) {
        self.queue = queue
        self.move = move
        self.onFailure = onFailure
    }

    func send(_ point: CGPoint) {
        lock.lock()
        pending = point
        let start = !draining
        draining = true
        lock.unlock()
        if start { queue.async { self.drain() } }
    }

    /// Calls `done` on `queue` after the last sent position has been applied.
    func finish(_ done: @escaping (_ failed: Bool, _ times: FollowTimes) -> Void) {
        // The queue is serial: a drain that was asked for runs before this.
        queue.async { done(self.failed, self.times) }
    }

    private func drain() {
        while true {
            lock.lock()
            let next = pending
            pending = nil
            if next == nil { draining = false }
            lock.unlock()
            guard let point = next else { return }
            if failed { continue }
            let started = ProcessInfo.processInfo.systemUptime
            if move(point) {
                times.add(ProcessInfo.processInfo.systemUptime - started)
            } else {
                failed = true
                onFailure()
            }
        }
    }
}

/// AppKit counts from the bottom left of the main display, Accessibility from
/// its top left.
enum FollowGeometry {
    static func accessibilityPoint(_ p: CGPoint, mainHeight: CGFloat) -> CGPoint {
        CGPoint(x: p.x, y: mainHeight - p.y)
    }

    /// An Accessibility frame as an AppKit one.
    static func cocoaFrame(_ r: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: mainHeight - r.maxY, width: r.width, height: r.height)
    }

    /// Where the window goes: the pointer keeps its place on the window.
    static func origin(pointer: CGPoint, offset: CGSize) -> CGPoint {
        CGPoint(x: (pointer.x - offset.width).rounded(), y: (pointer.y - offset.height).rounded())
    }
}

/// The hidden window follow test (Settings › General, ⌥-click "Version"):
/// while ⌃⌥ are held, the front window of another app, or a see-through copy
/// of it, follows the pointer. Kept in memory only, so a restart hides it and
/// turns it off.
final class FollowTest: ObservableObject {
    static let shared = FollowTest()

    @Published private(set) var revealed = false
    @Published var way: FollowWay = .off {
        didSet { if way != oldValue { wayChanged() } }
    }

    /// One press of ⌃⌥ with a window to move.
    private final class Try {
        let way: FollowWay
        let window: AXUIElement
        let app: String
        /// From the window's top left corner to the pointer.
        let offset: CGSize
        let size: CGSize
        /// The newest position asked for (Accessibility coordinates).
        var origin: CGPoint
        var mover: LatestMover?
        var panel: NSPanel?
        /// Copy way: the panel's step times.
        var times = FollowTimes()

        init(way: FollowWay, window: AXUIElement, app: String, offset: CGSize, frame: CGRect) {
            self.way = way
            self.window = window
            self.app = app
            self.offset = offset
            size = frame.size
            origin = CGPoint(x: frame.minX.rounded(), y: frame.minY.rounded())
        }
    }

    private static let queue = DispatchQueue(label: "TrackpadTool.follow-test", qos: .userInteractive)

    private var current: Try?
    private var keysWereHeld = false
    private var timer: Timer?
    private var sleepObserver: NSObjectProtocol?
    /// Keeps App Nap from slowing the timer while the test is on.
    private var activity: NSObjectProtocol?

    private init() {}

    func reveal() { revealed = true }

    // MARK: Switching on and off

    private func wayChanged() {
        endTry(release: false)
        if way == .off { stop() } else { start() }
    }

    private func start() {
        // Keys already held don't start a try; press them again.
        keysWereHeld = Self.keysHeld
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        // Common modes: keep going while a menu is open.
        RunLoop.main.add(t, forMode: .common)
        timer = t
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                         reason: "Window follow test")
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.endTry(release: false) }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        if let a = activity { ProcessInfo.processInfo.endActivity(a) }
        activity = nil
        if let o = sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        sleepObserver = nil
    }

    // MARK: A try

    private static var keysHeld: Bool {
        NSEvent.modifierFlags.isSuperset(of: [.control, .option])
    }

    /// Height of the main display, which anchors both coordinate systems.
    private static var mainHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    private static var pointer: CGPoint {
        FollowGeometry.accessibilityPoint(NSEvent.mouseLocation, mainHeight: mainHeight)
    }

    private func tick() {
        let held = Self.keysHeld
        defer { keysWereHeld = held }
        if held && !keysWereHeld {
            begin()
        } else if held {
            step()
        } else if keysWereHeld {
            endTry(release: true)
        }
    }

    private func begin() {
        endTry(release: false)
        guard AX.isTrusted else {
            GlassHUD.shared.show(symbol: "lock", text: "Allow Accessibility for TrackpadTool in System Settings")
            return
        }
        // The desktop can be Finder's "focused window" too, but isn't a window.
        guard let window = WindowSnapper.focusedWindow(),
              AX.string(window, kAXRoleAttribute as String) == (kAXWindowRole as String),
              let frame = WindowSnapper.frame(of: window) else {
            GlassHUD.shared.show(symbol: "macwindow", text: "No window to move")
            return
        }
        guard AX.bool(window, "AXFullScreen") != true else {
            GlassHUD.shared.show(symbol: "arrow.up.left.and.arrow.down.right", text: "A full-screen window can’t be moved")
            return
        }
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &settable) == .success,
              settable.boolValue else {
            showRefused()
            return
        }
        var pid: pid_t = 0
        AXUIElementGetPid(window, &pid)
        let app = NSRunningApplication(processIdentifier: pid)
        let pointer = Self.pointer
        current = Try(way: way, window: window, app: app?.localizedName ?? "Unknown app",
                      offset: CGSize(width: pointer.x - frame.minX, height: pointer.y - frame.minY),
                      frame: frame)
        if way == .copy {
            // On screen before the first step, so opening it isn't timed.
            let panel = makePanel(size: frame.size, icon: app?.icon)
            panel.setFrameOrigin(FollowGeometry.cocoaFrame(frame, mainHeight: Self.mainHeight).origin)
            panel.orderFrontRegardless()
            current?.panel = panel
        } else if let t = current {
            t.mover = makeMover(for: t)
        }
    }

    private func step() {
        guard let t = current else { return }
        let origin = FollowGeometry.origin(pointer: Self.pointer, offset: t.offset)
        guard origin != t.origin else { return }
        t.origin = origin
        if let panel = t.panel {
            let started = ProcessInfo.processInfo.systemUptime
            let frame = FollowGeometry.cocoaFrame(CGRect(origin: origin, size: t.size), mainHeight: Self.mainHeight)
            panel.setFrameOrigin(frame.origin)
            panel.displayIfNeeded()
            CATransaction.flush()
            t.times.add(ProcessInfo.processInfo.systemUptime - started)
        } else {
            t.mover?.send(origin)
        }
    }

    /// Ends the try. `release` is true when the keys were let go: only then
    /// does the copy way move the real window.
    private func endTry(release: Bool) {
        guard let t = current else { return }
        current = nil
        if t.way == .copy {
            t.panel?.orderOut(nil)
            t.panel = nil
            guard t.times.steps > 0 else { return }
            write(t.times, t)
            guard release else { return }
            let mover = makeMover(for: t)
            mover.send(t.origin)
            mover.finish { [weak self] failed, _ in
                if failed { DispatchQueue.main.async { self?.showRefused() } }
            }
        } else {
            // The last position is still applied; then the line is written.
            t.mover?.finish { [weak self] failed, times in
                DispatchQueue.main.async {
                    self?.write(times, t)
                    if failed { self?.showRefused() }
                }
            }
        }
    }

    private func makeMover(for t: Try) -> LatestMover {
        let window = t.window
        return LatestMover(queue: Self.queue, move: { point in
            var p = point
            guard let value = AXValueCreate(.cgPoint, &p) else { return false }
            return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
        }, onFailure: { [weak self, weak t] in
            // Stop this try (window way); finishing it shows the message.
            DispatchQueue.main.async {
                guard let self = self, let t = t, self.current === t else { return }
                self.endTry(release: false)
            }
        })
    }

    private func write(_ times: FollowTimes, _ t: Try) {
        if let line = times.logLine(way: t.way, app: t.app) { Log.info(line) }
    }

    private func showRefused() {
        GlassHUD.shared.show(symbol: "exclamationmark.triangle", text: "This window won’t move")
    }

    // MARK: The see-through copy

    /// May go anywhere, like the window it stands for.
    private final class CopyPanel: NSPanel {
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    private func makePanel(size: CGSize, icon: NSImage?) -> NSPanel {
        let p = CopyPanel(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .floating
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let view = NSView(frame: NSRect(origin: .zero, size: size))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.2).cgColor
        view.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.7).cgColor
        view.layer?.borderWidth = 2
        view.layer?.cornerRadius = 12
        if let icon = icon {
            let side = min(96, size.width / 2, size.height / 2)
            let image = NSImageView(frame: NSRect(x: (size.width - side) / 2, y: (size.height - side) / 2,
                                                  width: side, height: side))
            image.image = icon
            image.imageScaling = .scaleProportionallyUpOrDown
            view.addSubview(image)
        }
        p.contentView = view
        return p
    }
}
