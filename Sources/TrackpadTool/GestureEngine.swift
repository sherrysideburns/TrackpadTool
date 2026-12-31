import AppKit

/// Connects the trackpad reader, the gesture recognizer and the actions.
/// It only listens to the trackpad, clicks or force presses while at least
/// one gesture of that kind is set to something other than "macOS default".
final class GestureEngine {
    static let shared = GestureEngine()

    private let recognizer = GestureRecognizer()
    private let clickTap = ClickTap()
    private var switcherSession = false
    /// A volume slider is following the fingers.
    private var sliderSession = false
    /// Slider movement not handled yet (trackpad thread → main thread).
    private let slideDeltas = SlideDeltas()

    private var store: SettingsStore { SettingsStore.shared }

    /// A copy of what the click watcher needs, readable from its own thread.
    private let tapState = TapSnapshot()
    private var frontObserver: NSObjectProtocol?
    private var pollTimer: Timer?
    private var trackpadObserver: NSObjectProtocol?

    private init() {
        let slides = slideDeltas
        recognizer.onEvent = { event in
            // Slider movement comes about 100 times a second: add it up and
            // hand the main thread one total whenever it's ready, instead of
            // queueing every frame (which piled up and made the slider lag).
            if case .slide(let dy) = event {
                if slides.add(dy) {
                    DispatchQueue.main.async { GestureEngine.shared.handle(.slide(slides.take())) }
                }
                return
            }
            DispatchQueue.main.async { GestureEngine.shared.handle(event) }
        }
        let r = recognizer
        MultitouchReader.shared.onFrame = { points, timestamp in
            r.process(points, timestamp: timestamp)
        }
        // These run on the click watcher's thread: they only read tapState.
        let state = tapState
        clickTap.actionForClick = { touches in
            let snap = state.read()
            // Practising: clicks pass through to macOS unchanged.
            if snap.practising { return nil }
            return GestureEngine.clickAction(touches, snap)
        }
        clickTap.actionForForcePress = { point in
            // A corner with its own force press action wins; otherwise Force press.
            let snap = state.read()
            if snap.practising { return nil }
            if let p = point, let corner = GestureEngine.corner(p, snap.settings),
               let c = GestureEngine.action(for: corner.forceGesture, snap) {
                return c
            }
            return GestureEngine.action(for: .forcePress, snap)
        }
        clickTap.forceThreshold = { clickPressure in
            let s = state.read().settings
            if s.forceStrength == .matchMac, let calibrated = s.forceCalibration, calibrated > 0 {
                return calibrated
            }
            return clickPressure * s.forceStrength.ratio
        }

        // Keep the copy current: the app in front. A slow timer notices
        // trackpads connected later.
        tapState.update(frontApp: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        frontObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.tapState.update(frontApp: app?.bundleIdentifier)
        }
        // Cheap when nothing needs the trackpad: it returns right away.
        let timer = Timer(timeInterval: 10, repeats: true) { _ in
            MultitouchReader.shared.refreshDevicesIfNeeded()
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        // The last trackpad went away mid-swipe: don't leave the window
        // switcher or the volume slider open.
        trackpadObserver = NotificationCenter.default.addObserver(
            forName: MultitouchReader.stateChanged, object: MultitouchReader.shared, queue: .main
        ) { [weak self] _ in
            let state = MultitouchReader.shared.trackpadState
            if state == .noTrackpad || state == .unsupported { self?.endSwitcherSession() }
        }
        clickTap.run = { action in
            GestureEngine.shared.perform(action)
        }
        HotKeyCenter.shared.run = { action, shortcut in
            GestureEngine.shared.perform(action, label: "Shortcut \(shortcut.display)")
        }
        HotKeyCenter.shared.snapKeyChanged = { event in
            switch event {
            case .pressed(let key): SnapSpots.shared.press(key)
            case .released: SnapSpots.shared.release()
            }
        }
        LaunchPlacer.shared.start()
    }

    /// Practice mode, for the welcome window's practice page. Off by default.
    /// While on, a recognised gesture goes to `onPracticeGesture` instead of
    /// being carried out, and clicks and force presses pick no action.
    private(set) var practising = false
    /// Gets each recognised gesture while practising (main thread).
    var onPracticeGesture: ((Gesture) -> Void)?

    func setPractising(_ on: Bool) {
        guard practising != on else { return }
        practising = on
        tapState.update(practising: on)
        // Don't leave a switcher or slider running into practice.
        if on {
            endSwitcherSession()
            endSlider()
        }
        // Paused, or with no gesture set, nothing reads the trackpad yet.
        reconfigure()
    }

    /// Call whenever settings change.
    func reconfigure() {
        tapState.update(settings: store.settings)
        // Keyboard shortcuts are an Advanced feature: off with Advanced mode.
        // The snap spots key doesn't need Advanced mode.
        HotKeyCenter.shared.update(store.settings.keyShortcuts,
                                   enabled: store.settings.enabled && store.settings.advancedMode,
                                   snapKey: store.settings.enabled && store.settings.showSnapSpots
                                       ? store.settings.snapSpotsKey : nil)
        var needsTouch = false, needsClicks = false, needsForce = false
        var swipes3 = false, swipes4 = false
        if store.settings.enabled {
            for g in Gesture.allCases where store.isUsed(g) {
                if g.group == .forcePress {
                    // Force press is read from the trackpad's pressure data.
                    needsForce = true
                    needsTouch = true
                } else {
                    needsTouch = true
                    if g.isClick { needsClicks = true }
                    if g.isMultiFingerSwipe {
                        if g.group == .threeFingers { swipes3 = true }
                        if g.group == .fourFingers { swipes4 = true }
                    }
                }
            }
        }
        let enabled = store.settings.enabled
        let detectTipTap = enabled && (store.isUsed(.tipTapLeft) || store.isUsed(.tipTapRight))
        let detectEdges = enabled && [Gesture.edgeLeft, .edgeRight, .edgeTop, .edgeBottom].contains { store.isUsed($0) }
        let slides = Gesture.allCases.filter { g in
            g.isVerticalSlide && store.allConfigs(for: g).contains { $0.kind == .volumeSlider }
        }
        let reportSlides = enabled && !slides.isEmpty
        recognizer.setOptions(.init(tipTap: detectTipTap, edges: detectEdges, slides: reportSlides))
        // Two fingers sliding from an edge would scroll the page as well.
        let edgeSlider = enabled && slides.contains { $0.group == .edgeSwipes }

        // Practice has to see your swipe, whatever the setup.
        if needsTouch || practising {
            MultitouchReader.shared.start()
        } else {
            endSwitcherSession()
            MultitouchReader.shared.stop()
        }
        clickTap.configure(clicks: needsClicks, forcePress: needsForce,
                           blockScroll: (three: swipes3, four: swipes4), edgeSlider: edgeSlider)
    }

    func restartAfterWake() {
        endSwitcherSession()
        MultitouchReader.shared.restart()
        clickTap.restart()
    }

    /// Accessibility was just allowed (again): the click watcher has to be
    /// created anew, even if an old one still exists.
    func restartClickWatcher() {
        clickTap.forceRestart()
        reconfigure()
    }

    /// A switcher or slider left open when the trackpad reader stops mid-swipe.
    private func endSwitcherSession() {
        if switcherSession {
            switcherSession = false
            WindowSwitcher.shared.commit()
        }
        endSlider()
    }

    private func endSlider() {
        guard sliderSession else { return }
        sliderSession = false
        clickTap.setSliding(false)
        VolumeSlider.shared.end()
    }

    var isListening: Bool { MultitouchReader.shared.isRunning }
    var clickTapFailed: Bool { clickTap.failed }
    /// How often macOS paused the click watcher this session.
    var clickTapPauseCount: Int { clickTap.pauseCount }

    // MARK: Running actions

    /// The action for a gesture in the app that's in front, or nil for "macOS default".
    private func config(for gesture: Gesture) -> ActionConfig? {
        guard store.settings.enabled else { return nil }
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let c = store.effectiveConfig(for: gesture, app: app)
        return c.kind == .macDefault ? nil : c
    }

    /// Runs an action, or explains why it can't.
    private func perform(_ config: ActionConfig, gesture: Gesture? = nil, label: String? = nil) {
        Log.breadcrumb("\(label ?? "Gesture \(gesture?.fullTitle ?? "click")") → \(config.kind.title)")
        if !AX.isTrusted && !config.kind.worksWithoutAccessibility {
            GlassHUD.shared.show(symbol: "lock", text: "Allow Accessibility for TrackpadTool in System Settings")
            return
        }
        if config.kind == .volumeSlider, let g = gesture, g.isVerticalSlide {
            endSlider()
            sliderSession = true
            if g.group == .edgeSwipes { clickTap.setSliding(true) }
            VolumeSlider.shared.begin()
        } else if config.kind.isSwitcher, let g = gesture, g.isMultiFingerSwipe {
            switcherSession = true
            WindowSwitcher.shared.begin(direction: g.direction, mode: .windows)
        } else {
            ActionRunner.shared.run(config)
        }
    }

    private func handle(_ event: GestureRecognizer.Event) {
        switch event {
        case .trigger(let gesture):
            if practising {
                onPracticeGesture?(gesture)
                return
            }
            if let c = config(for: gesture) { perform(c, gesture: gesture) }
        case .step(let direction):
            if switcherSession { WindowSwitcher.shared.step(direction) }
        case .slide(let dy):
            if sliderSession { VolumeSlider.shared.move(dy) }
        case .ended:
            if switcherSession {
                switcherSession = false
                WindowSwitcher.shared.commit()
            }
            endSlider()
        }
    }

    // MARK: Click watcher side (any thread; uses the snapshot only)

    /// The action for a gesture, or nil for "macOS default".
    fileprivate static func action(for gesture: Gesture, _ snap: TapSnapshot.Values) -> ActionConfig? {
        let s = snap.settings
        guard s.enabled else { return nil }
        let c = s.resolve(gesture, app: snap.frontApp)
        return c.kind == .macDefault ? nil : c
    }

    /// Which click gesture a physical click is, from the fingers on the trackpad.
    /// Fingers that had been resting well before the others landed (over
    /// 1.5 s) don't count, so a normal click with a resting thumb stays a
    /// normal click, while three fingers placed at a relaxed pace still count.
    fileprivate static func clickAction(_ touches: [MultitouchReader.LiveTouch], _ snap: TapSnapshot.Values) -> ActionConfig? {
        guard let newest = touches.map({ $0.started }).max() else { return nil }
        let landedTogether = touches.filter { newest - $0.started < 1.5 }
        let gesture: Gesture?
        switch landedTogether.count {
        case 3: gesture = .threeClick
        case 4: gesture = .fourClick
        case 1 where touches.count == 1 && isPhysicalPress(touches[0]):
            gesture = corner(landedTogether[0].point, snap.settings)?.gesture
        default: gesture = nil
        }
        guard let g = gesture else { return nil }
        return action(for: g, snap)
    }

    /// A one-finger click only counts as a corner click if that finger made
    /// it: it just landed (a tap), or it presses like a click. A thumb
    /// resting in a corner while you click an external mouse doesn't count.
    private static func isPhysicalPress(_ t: MultitouchReader.LiveTouch) -> Bool {
        let age = MultitouchReader.shared.frameTime - t.started
        return age < 0.35 || t.point.pressure >= MultitouchReader.clickPressureFloor
    }

    /// Which corner a one-finger click landed in, using each corner's size
    /// (Settings › Gestures › Corner clicks). y: 0 = bottom edge, 1 = top edge.
    fileprivate static func corner(_ p: TouchPoint, _ s: Settings) -> Corner? {
        for c in Corner.allCases {
            let size = s.cornerSize(c)
            guard size != .off else { continue }
            let inX = c.isLeft ? p.x < size.width : p.x > 1 - size.width
            let inY = c.isTop ? p.y > 1 - size.height : p.y < size.height
            if inX && inY { return c }
        }
        return nil
    }
}

/// What the click watcher needs to pick an action, copied from the main
/// thread whenever it changes, so the watcher never touches live settings.
final class TapSnapshot {
    struct Values {
        var settings: Settings
        var frontApp: String?
        /// Practice mode: clicks and force presses pick no action.
        var practising = false
    }

    private let lock = NSLock()
    private var values = Values(settings: .windowsStyle, frontApp: nil)

    func read() -> Values {
        lock.lock(); defer { lock.unlock() }
        return values
    }

    func update(settings: Settings) { lock.lock(); values.settings = settings; lock.unlock() }
    func update(frontApp: String?) { lock.lock(); values.frontApp = frontApp; lock.unlock() }
    func update(practising: Bool) { lock.lock(); values.practising = practising; lock.unlock() }
}

/// Watches trackpad clicks (3/4-finger clicks, corner clicks) and force
/// presses, so they can run an action instead. Needs Accessibility permission.
///
/// A click that matches a gesture is held back until you let go. If you
/// start dragging instead, the press is handed back to macOS untouched,
/// so click-and-drag always works.
///
/// It runs on its own thread, so clicks anywhere on the Mac never wait for
/// TrackpadTool's main thread (and macOS doesn't switch the watcher off
/// when the app is busy). Its state is guarded by `stateLock`.
final class ClickTap {
    /// The watcher's own thread and run loop, started once.
    private static let thread = TapThread()
    private let stateLock = NSRecursiveLock()

    var actionForClick: (([MultitouchReader.LiveTouch]) -> ActionConfig?)?
    /// The force press action for a press at this spot (nil = spot unknown).
    var actionForForcePress: ((TouchPoint?) -> ActionConfig?)?
    var run: ((ActionConfig) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var watchClicks = false
    private var watchForce = false
    /// Finger counts whose swipes are set: their scrolling is held back so
    /// the page doesn't scroll before the swipe's action runs.
    private var blockScroll3 = false
    private var blockScroll4 = false
    /// An edge swipe drives a slider: its two-finger scrolling is held back while it slides.
    private var watchSlider = false
    private var sliding = false
    /// The scroll that was under way when the slider started has been ended cleanly.
    private var slideScrollEnded = false
    /// Scrolling is being held back until every finger has lifted.
    private var scrollBlocked = false
    /// Momentum after a held-back swipe is dropped until this time.
    private var dropMomentumUntil: CFAbsoluteTime = 0
    private var forceFired = false
    private(set) var failed = false
    /// How often macOS paused this watcher since launch.
    private var tapPauses = TapPauseCounter()
    var pauseCount: Int {
        stateLock.lock(); defer { stateLock.unlock() }
        return tapPauses.count
    }

    /// The press being held back, and the action it would run on release.
    private var heldDown: CGEvent?
    private var heldAction: ActionConfig?

    /// Which routes have delivered force-press events (logged once each).
    private var seenRoutes = Set<String>()

    // Force press from the trackpad's own pressure readings, checked on
    // every trackpad frame (not a timer, so it reacts as soon as possible).
    // The pressure to reach is set when the click happens: the pressure at
    // which macOS gives its force-click buzz (calibrated), or a multiple of
    // the pressure of the click itself.
    var forceThreshold: (_ clickPressure: Float) -> Float = { $0 * 1.8 }
    private let forceLock = NSLock()
    // Guarded by forceLock (written on the main thread, read on the trackpad's thread):
    private var forceWatching = false
    private var forceTriggered = false
    private var forceBaseline: Float = 0
    private var forceLimit: Float = 0
    private var forcePeak: Float = 0
    /// Where the finger pressed, for force presses in a corner.
    private var forcePoint: TouchPoint?
    // Main thread only:
    private var reportedNoPressure = false

    /// Marks events we re-send, so the watcher lets them through.
    private static let replayMark: Int64 = 0x5450_5454

    // Event types without a CGEventType case.
    private static var loggedForce = false
    private static let quickLookType: UInt32 = 33   // NSEvent.EventType.quickLook
    private static let pressureType: UInt32 = 34    // NSEvent.EventType.pressure

    func configure(clicks: Bool, forcePress: Bool, blockScroll: (three: Bool, four: Bool), edgeSlider: Bool) {
        let wanted = clicks || forcePress || blockScroll.three || blockScroll.four || edgeSlider
        stateLock.lock(); defer { stateLock.unlock() }
        if clicks == watchClicks && forcePress == watchForce && blockScroll.three == blockScroll3
            && blockScroll.four == blockScroll4 && edgeSlider == watchSlider && (tap != nil) == wanted { return }
        stop()
        watchClicks = clicks
        watchForce = forcePress
        blockScroll3 = blockScroll.three
        blockScroll4 = blockScroll.four
        watchSlider = edgeSlider
        // Not wanted any more: no failure left to retry.
        if wanted { start() } else { failed = false }
    }

    /// An edge-swipe slider started (true) or ended (false).
    func setSliding(_ on: Bool) {
        stateLock.lock(); defer { stateLock.unlock() }
        if sliding && !on {
            // Drop the momentum scrolling that follows the lifted fingers.
            dropMomentumUntil = CFAbsoluteTimeGetCurrent() + 1.5
        }
        if on && !sliding { slideScrollEnded = false }
        sliding = on
    }

    func restart() {
        stateLock.lock(); defer { stateLock.unlock() }
        guard tap != nil else { return }
        stop()
        start()
    }

    /// Starts over whether or not a watcher exists (after Accessibility
    /// was granted again, an old tap no longer receives anything).
    func forceRestart() {
        stateLock.lock(); defer { stateLock.unlock() }
        let wanted = watchClicks || watchForce || blockScroll3 || blockScroll4 || watchSlider
        stop()
        if wanted { start() } else { failed = false }
    }

    private func start() {
        guard tap == nil else { return }
        var mask = (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
                 | (CGEventMask(1) << CGEventType.leftMouseUp.rawValue)
                 | (CGEventMask(1) << CGEventType.leftMouseDragged.rawValue)
        if blockScroll3 || blockScroll4 || watchSlider {
            mask |= (CGEventMask(1) << CGEventType.scrollWheel.rawValue)
        }
        if watchForce {
            mask |= (CGEventMask(1) << CGEventMask(Self.quickLookType))
                  | (CGEventMask(1) << CGEventMask(Self.pressureType))
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<ClickTap>.fromOpaque(refcon).takeUnretainedValue()
                return me.handle(type: type, event: event)
            },
            userInfo: refcon
        ) else {
            // Warn once until it works again (this is retried every few seconds).
            if !failed { Log.warn("Click watcher not allowed yet (Accessibility permission needed)") }
            failed = true
            return
        }
        failed = false
        tap = t
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        source = src
        CFRunLoopAddSource(Self.thread.runLoop, src, .commonModes)
        CFRunLoopWakeUp(Self.thread.runLoop)
        CGEvent.tapEnable(tap: t, enable: true)
        if watchForce {
            MultitouchReader.shared.onForceFrame = { [weak self] points in self?.forceFrame(points) }
            // Once per launch: the watcher restarts with many settings changes.
            if !Self.loggedForce { Self.loggedForce = true; Log.info("Watching force presses") }
        }
    }

    /// A click happened: note its pressure and what a force press needs.
    private func beginForceWatch() {
        let touches = MultitouchReader.shared.currentTouches
        forceLock.lock(); defer { forceLock.unlock() }
        forceWatching = false
        forcePoint = nil
        // Only a real press: tap-and-drag starts with a light touch, and a
        // threshold based on that would trigger mid-drag.
        guard touches.count == 1, touches[0].point.pressure >= MultitouchReader.clickPressureFloor else { return }
        let p = touches[0].point
        forcePoint = p
        forceBaseline = p.pressure
        forcePeak = p.pressure
        forceLimit = forceThreshold(p.pressure)
        forceTriggered = false
        forceWatching = true
    }

    /// Every trackpad frame (on the trackpad's own thread).
    private func forceFrame(_ points: [TouchPoint]) {
        forceLock.lock()
        guard forceWatching, points.count == 1 else { forceLock.unlock(); return }
        let p = points[0]
        forcePeak = max(forcePeak, p.pressure)
        var fire = false
        if !forceTriggered, forceLimit > 0, p.pressure >= forceLimit {
            forceTriggered = true
            fire = true
        }
        forceLock.unlock()
        if fire {
            DispatchQueue.main.async { [weak self] in self?.fireForcePress(via: "trackpad pressure") }
        }
    }

    /// The click ended; warns once if this trackpad gives no pressure readings.
    private func endForceWatch(log: Bool) {
        forceLock.lock()
        let was = forceWatching
        forceWatching = false
        let base = forceBaseline, peak = forcePeak
        forceLock.unlock()
        guard was, log else { return }
        if base <= 0 && peak <= 0 {
            if !reportedNoPressure {
                reportedNoPressure = true
                Log.warn("Force press: this trackpad gives no pressure readings")
            }
            return
        }
    }

    /// Runs the force-press action once per press, whichever route sees it first.
    @discardableResult
    private func fireForcePress(via route: String) -> Bool {
        stateLock.lock(); defer { stateLock.unlock() }
        let live = MultitouchReader.shared.currentTouches.first?.point
        forceLock.lock()
        let point = forcePoint ?? live
        forceLock.unlock()
        guard !forceFired, !ForceCalibration.isActive, let action = actionForForcePress?(point) else { return false }
        forceFired = true
        Log.breadcrumb("Force press caught by \(route)")
        DispatchQueue.main.async { [weak self] in self?.run?(action) }
        return true
    }

    private func saw(_ route: String) {
        if seenRoutes.insert(route).inserted { Log.info("Force press: receiving \(route) events") }
    }

    private func stop() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        if let s = source { CFRunLoopRemoveSource(Self.thread.runLoop, s, .commonModes) }
        tap = nil
        source = nil
        MultitouchReader.shared.onForceFrame = nil
        forceLock.lock(); forceWatching = false; forceLock.unlock()
        heldDown = nil
        heldAction = nil
        forceFired = false
        scrollBlocked = false
        sliding = false
    }

    /// Trackpad scrolling while three or four fingers are down is the start
    /// of a swipe, not a scroll: it's held back until all fingers lift (and
    /// the momentum after it too). Scrolling that had already started gets
    /// one "scroll ended" so apps don't keep bouncing.
    private func filterScroll(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        // Only trackpad-style (continuous) scrolling; a mouse wheel is left alone.
        guard event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0 else { return pass }
        let fingers = MultitouchReader.shared.touchCount
        let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0

        if scrollBlocked {
            let phase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
            let newScroll = phase == 1 || phase == 128   // began / may begin
            if fingers == 0 {
                scrollBlocked = false
                dropMomentumUntil = CFAbsoluteTimeGetCurrent() + 1.5
            } else if newScroll && fingers < 3 {
                // A fresh two-finger scroll after the swipe: let it through.
                scrollBlocked = false
                dropMomentumUntil = 0
            } else {
                return nil
            }
        }
        if momentum && CFAbsoluteTimeGetCurrent() < dropMomentumUntil { return nil }
        if !momentum { dropMomentumUntil = 0 }

        let swipeFingers = (fingers == 3 && blockScroll3) || (fingers >= 4 && blockScroll4)
        guard swipeFingers else { return pass }
        scrollBlocked = true
        // If a scroll was under way, end it cleanly instead of cutting it off.
        let phase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
        if phase == 1 || phase == 2 {   // began or changed
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 4)   // ended
            for f in [CGEventField.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
                      .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2] {
                event.setIntegerValueField(f, value: 0)
            }
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: 0)
            return pass
        }
        return nil
    }

    /// Sends the held-back press (and the event that ended the wait) on to macOS.
    private func replay(_ events: [CGEvent]) {
        for e in events {
            guard let copy = e.copy() else { continue }
            copy.setIntegerValueField(.eventSourceUserData, value: Self.replayMark)
            copy.post(tap: .cgSessionEventTap)
        }
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        stateLock.lock(); defer { stateLock.unlock() }
        let pass = Unmanaged.passUnretained(event)
        let raw = type.rawValue

        if raw == CGEventType.tapDisabledByTimeout.rawValue || raw == CGEventType.tapDisabledByUserInput.rawValue {
            // macOS paused the watcher. Its mouse-up went straight to the app,
            // so a press we were holding back is dropped (re-sending it now
            // would leave the button stuck down).
            let dropped = heldDown != nil
            if dropped {
                heldDown = nil
                heldAction = nil
            }
            forceFired = false
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            if let line = tapPauses.record(droppedHeldClick: dropped) { Log.warn(line) }
            return pass
        }

        // Force press: act on the deep click (stage 2) and keep Look Up from
        // appearing. Three routes, whichever comes first: the pressure event
        // here, the Look Up event macOS sends on a force click, or the
        // pressure monitor (see start()).
        if raw == Self.pressureType {
            saw("pressure (event tap)")
            if forceFired { return nil }
            guard watchForce, let ns = NSEvent(cgEvent: event), ns.stage >= 2 else { return pass }
            return fireForcePress(via: "pressure event") ? nil : pass
        }
        if raw == Self.quickLookType {
            saw("Look Up (event tap)")
            if forceFired { return nil }
            return fireForcePress(via: "Look Up event") ? nil : pass
        }

        // Our own re-sent events go straight through.
        if event.getIntegerValueField(.eventSourceUserData) == Self.replayMark { return pass }

        if raw == CGEventType.scrollWheel.rawValue {
            if watchSlider && event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0 {
                // While an edge-swipe slider moves (and the momentum right
                // after it), trackpad scrolling would move the page too.
                let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0
                if sliding && MultitouchReader.shared.touchCount == 0 {
                    // The fingers are gone but the end never arrived (trackpad
                    // disconnected, say): don't keep blocking scrolling.
                    sliding = false
                    dropMomentumUntil = CFAbsoluteTimeGetCurrent() + 1.5
                }
                if sliding {
                    // End the scroll that ran before the swipe was recognised,
                    // instead of cutting it off mid-way.
                    let phase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
                    if !slideScrollEnded && (phase == 1 || phase == 2) {
                        slideScrollEnded = true
                        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 4)   // ended
                        for f in [CGEventField.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
                                  .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2] {
                            event.setIntegerValueField(f, value: 0)
                        }
                        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)
                        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: 0)
                        return pass
                    }
                    return nil
                }
                if momentum && CFAbsoluteTimeGetCurrent() < dropMomentumUntil { return nil }
            }
            return (blockScroll3 || blockScroll4) ? filterScroll(event) : pass
        }

        if raw == CGEventType.leftMouseDown.rawValue && watchForce {
            // A new press: a late force press from the last one no longer counts.
            forceFired = false
            beginForceWatch()
        }
        if raw == CGEventType.leftMouseDown.rawValue && watchClicks {
            heldDown = nil
            heldAction = nil
            if let action = actionForClick?(MultitouchReader.shared.currentTouches) {
                // Hold the press back until we know it isn't the start of a drag.
                heldDown = event.copy()
                heldAction = action
                return nil
            }
        }
        if raw == CGEventType.leftMouseDragged.rawValue, let down = heldDown {
            // Moving more than a few points = a drag: give macOS the press after all.
            let dx = event.location.x - down.location.x, dy = event.location.y - down.location.y
            if dx * dx + dy * dy > 16 {
                heldDown = nil
                heldAction = nil
                replay([down, event])
                return nil
            }
            return nil
        }
        if raw == CGEventType.leftMouseUp.rawValue {
            endForceWatch(log: true)
            let wasForcePress = forceFired
            forceFired = false
            if heldDown != nil, let action = heldAction {
                heldDown = nil
                heldAction = nil
                // A force press already ran its action: the click it started
                // (in a corner, say) doesn't run one as well.
                if wasForcePress { return nil }
                // Released without dragging: it was the gesture.
                DispatchQueue.main.async { [weak self] in self?.run?(action) }
                return nil
            }
        }
        return pass
    }
}

/// A thread with a run loop that lives as long as the app, for the click
/// watcher's events.
final class TapThread {
    let runLoop: CFRunLoop

    init() {
        var loop: CFRunLoop?
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread {
            loop = CFRunLoopGetCurrent()
            // A far-off timer keeps the run loop running while it has no events.
            let keepAlive = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + 1e9, 1e9, 0, 0) { _ in }
            CFRunLoopAddTimer(CFRunLoopGetCurrent(), keepAlive, .commonModes)
            ready.signal()
            while true { CFRunLoopRun() }
        }
        thread.name = "TrackpadTool click watcher"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        runLoop = loop!
    }
}

/// Adds up slider movement between the trackpad's thread and the main thread.
final class SlideDeltas {
    private let lock = NSLock()
    private var total: Float = 0
    private var pending = false

    /// Adds movement; true when the main thread has to be told (nothing pending).
    func add(_ dy: Float) -> Bool {
        lock.lock(); defer { lock.unlock() }
        total += dy
        if pending { return false }
        pending = true
        return true
    }

    /// Everything since the last take.
    func take() -> Float {
        lock.lock(); defer { lock.unlock() }
        let t = total
        total = 0
        pending = false
        return t
    }
}
