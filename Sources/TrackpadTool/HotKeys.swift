import AppKit
import Carbon.HIToolbox

/// Global keyboard shortcuts (Shortcuts page). Uses the system's hot key
/// registration, so the keys are caught in every app without needing
/// Input Monitoring, and they don't reach the app in front.
final class HotKeyCenter: ObservableObject {
    static let shared = HotKeyCenter()

    /// Shortcuts macOS or another app already uses (they couldn't be taken).
    @Published private(set) var taken: Set<UUID> = []

    /// Runs an action (set by the engine).
    var run: ((ActionConfig, Shortcut) -> Void)?

    /// The snap spots key went down or up, or was released by us.
    enum SnapKeyEvent { case pressed(Shortcut), released }
    var snapKeyChanged: ((SnapKeyEvent) -> Void)?
    /// The snap spots key couldn't be taken (or is one of your shortcuts).
    @Published private(set) var snapSpotsTaken = false

    static let shortcutSignature = OSType(0x5450_5453)   // 'TPTS'
    static let snapSignature = OSType(0x5450_5353)       // 'TPSS'

    private var snapKey: Shortcut?
    private var snapRef: EventHotKeyRef?
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: (ActionConfig, Shortcut)] = [:]
    private var bindings: [KeyBinding] = []
    private var enabled = false
    private var pauseCount = 0
    private var hasRegistered = false
    private var handler: EventHandlerRef?

    private init() {}

    /// Registers the shortcuts again (called whenever settings change).
    /// `snapKey` is nil while snap spots (or gestures) are off.
    func update(_ bindings: [KeyBinding], enabled: Bool, snapKey: Shortcut?) {
        if bindings == self.bindings && enabled == self.enabled && snapKey == self.snapKey
            && pauseCount == 0 && hasRegistered { return }
        hasRegistered = true
        self.bindings = bindings
        self.enabled = enabled
        self.snapKey = snapKey
        register()
    }

    /// While a shortcut is being recorded, our own shortcuts are released.
    func pause() {
        pauseCount += 1
        unregisterAll()
    }

    func resume() {
        pauseCount = max(0, pauseCount - 1)
        if pauseCount == 0 { register() }
    }

    private func register() {
        unregisterAll()
        guard pauseCount == 0 else { return }
        if snapKey == nil && snapSpotsTaken { snapSpotsTaken = false }
        guard enabled || snapKey != nil else { return }
        installHandler()
        // Your shortcuts first: they keep the key if both use it.
        let used = enabled ? registerShortcuts() : []
        if let key = snapKey { registerSnapKey(key, used: used) }
    }

    /// Returns the shortcuts that were registered.
    private func registerShortcuts() -> [Shortcut] {
        var number: UInt32 = 1
        var seen = Set<String>()
        var failed = Set<UUID>()
        for b in bindings {
            guard let s = b.shortcut, b.action.kind != .macDefault else { continue }
            // A plain key (no ⌘, ⌥ or ⌃) would swallow normal typing.
            guard s.isSafeEverywhere else { failed.insert(b.id); continue }
            let key = "\(s.keyCode)-\(s.modifiers)"
            guard seen.insert(key).inserted else { failed.insert(b.id); continue }   // used twice
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.shortcutSignature, id: number)
            let status = RegisterEventHotKey(UInt32(s.keyCode), Self.carbonModifiers(s.flags), id,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref = ref {
                refs.append(ref)
                actions[number] = (b.action, s)
            } else {
                failed.insert(b.id)
            }
            number += 1
        }
        if failed != taken {
            taken = failed
            if !failed.isEmpty { Log.warn("\(failed.count) keyboard shortcut(s) are already in use elsewhere or set twice") }
        }
        return actions.values.map { $0.1 }
    }

    /// Whether the snap spots key may be registered next to these shortcuts.
    static func canUseSnapKey(_ key: Shortcut, besides used: [Shortcut]) -> Bool {
        key.isSafeEverywhere && !used.contains {
            $0.keyCode == key.keyCode && carbonModifiers($0.flags) == carbonModifiers(key.flags)
        }
    }

    private func registerSnapKey(_ key: Shortcut, used: [Shortcut]) {
        var taken = true
        if Self.canUseSnapKey(key, besides: used) {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.snapSignature, id: 1)
            let status = RegisterEventHotKey(UInt32(key.keyCode), Self.carbonModifiers(key.flags), id,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref = ref {
                snapRef = ref
                taken = false
            }
        }
        if taken != snapSpotsTaken {
            snapSpotsTaken = taken
            if taken { Log.warn("The snap spots key is already in use or can't be used") }
        }
    }

    private func unregisterAll() {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs = []
        actions = [:]
        if let ref = snapRef {
            UnregisterEventHotKey(ref)
            snapRef = nil
            // Its release won't arrive any more.
            snapKeyChanged?(.released)
        }
    }

    private func installHandler() {
        guard handler == nil else { return }
        var specs = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKey = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
            if status == noErr {
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                HotKeyCenter.shared.fire(HotKeyCenter.route(signature: hotKey.signature, pressed: pressed), id: hotKey.id)
            }
            return noErr
        }, specs.count, &specs, nil, &handler)
    }

    enum Route: Equatable { case shortcut, snapDown, snapUp, ignore }

    /// What a hot key event is for. Only a press of one of your shortcuts runs it.
    static func route(signature: OSType, pressed: Bool) -> Route {
        switch signature {
        case shortcutSignature: return pressed ? .shortcut : .ignore
        case snapSignature: return pressed ? .snapDown : .snapUp
        default: return .ignore
        }
    }

    fileprivate func fire(_ route: Route, id: UInt32) {
        switch route {
        case .shortcut:
            guard let (action, shortcut) = actions[id] else { return }
            DispatchQueue.main.async { [weak self] in self?.run?(action, shortcut) }
        case .snapDown:
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.snapRef != nil, let key = self.snapKey else { return }
                self.snapKeyChanged?(.pressed(key))
            }
        case .snapUp:
            DispatchQueue.main.async { [weak self] in self?.snapKeyChanged?(.released) }
        case .ignore:
            break
        }
    }

    private static func carbonModifiers(_ flags: CGEventFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.maskCommand) { m |= UInt32(cmdKey) }
        if flags.contains(.maskShift) { m |= UInt32(shiftKey) }
        if flags.contains(.maskAlternate) { m |= UInt32(optionKey) }
        if flags.contains(.maskControl) { m |= UInt32(controlKey) }
        return m
    }
}
