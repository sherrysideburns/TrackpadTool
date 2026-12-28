import Foundation
import AppKit

/// Reads raw finger positions from the trackpad through Apple's private
/// MultitouchSupport framework (the same approach BetterTouchTool and
/// similar tools use). The framework is loaded at runtime, so nothing here
/// needs special build flags.

typealias MTDeviceRef = UnsafeMutableRawPointer
typealias MTContactCallback = @convention(c) (MTDeviceRef?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32

private typealias MTDeviceCreateListFn = @convention(c) () -> Unmanaged<CFArray>?
private typealias MTRegisterCallbackFn = @convention(c) (MTDeviceRef?, MTContactCallback?) -> Void
private typealias MTDeviceStartFn = @convention(c) (MTDeviceRef?, Int32) -> Void
private typealias MTDeviceStopFn = @convention(c) (MTDeviceRef?) -> Void

struct TouchPoint {
    let id: Int32
    let x: Float   // 0 = left edge, 1 = right edge
    let y: Float   // 0 = bottom edge, 1 = top edge
    /// How hard the finger presses (Force Touch trackpads; units are the
    /// trackpad's own, so only compare readings with each other).
    var pressure: Float = 0
    /// Contact size, for diagnostics.
    var size: Float = 0
}

/// Size and field offsets of one finger record ("MTTouch") in a frame.
private enum MTTouchLayout {
    static let stride = 96
    static let identifier = 16
    static let state = 20
    static let normalizedX = 32
    static let normalizedY = 36
    static let size = 48       // "zTotal"
    static let pressure = 52
}

private typealias MTDeviceGetFamilyIDFn = @convention(c) (MTDeviceRef?, UnsafeMutablePointer<Int32>?) -> Int32
private typealias MTDeviceGetDeviceIDFn = @convention(c) (MTDeviceRef?, UnsafeMutablePointer<UInt64>?) -> Int32

private let contactCallback: MTContactCallback = { device, data, count, timestamp, _ in
    var points: [TouchPoint] = []
    if let data = data, count > 0 {
        points.reserveCapacity(Int(count))
        for i in 0..<Int(count) {
            let base = data.advanced(by: i * MTTouchLayout.stride)
            let state = base.load(fromByteOffset: MTTouchLayout.state, as: Int32.self)
            // 4 = finger landing, 5 = finger touching
            guard state == 4 || state == 5 else { continue }
            points.append(TouchPoint(
                id: base.load(fromByteOffset: MTTouchLayout.identifier, as: Int32.self),
                x: base.load(fromByteOffset: MTTouchLayout.normalizedX, as: Float.self),
                y: base.load(fromByteOffset: MTTouchLayout.normalizedY, as: Float.self),
                pressure: base.load(fromByteOffset: MTTouchLayout.pressure, as: Float.self),
                size: base.load(fromByteOffset: MTTouchLayout.size, as: Float.self)
            ))
        }
    }
    MultitouchReader.shared.deliver(points, from: device, timestamp: timestamp)
    return 0
}

final class MultitouchReader {
    static let shared = MultitouchReader(pretend: Pretend.fromLaunchArguments)

    /// Finds a function of the framework by name (dlsym, or a test's own).
    typealias SymbolLookup = (String) -> UnsafeMutableRawPointer?

    /// Without these three, no trackpad can be read.
    static let neededFunctions = ["MTDeviceCreateList", "MTRegisterContactFrameCallback", "MTDeviceStart"]

    /// The needed functions this macOS doesn't have.
    static func missingFunctions(_ lookup: SymbolLookup) -> [String] {
        neededFunctions.filter { lookup($0) == nil }
    }

    /// Hidden start-up option, for pictures and checking: pretend there's
    /// no trackpad (--pretend-no-trackpad) or that this macOS lacks a
    /// needed function (--pretend-unsupported).
    enum Pretend {
        case none, noTrackpad, unsupported

        static var fromLaunchArguments: Pretend {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--pretend-unsupported") { return .unsupported }
            if args.contains("--pretend-no-trackpad") { return .noTrackpad }
            return .none
        }
    }

    /// Posted on the main thread when `trackpadState` changes.
    static let stateChanged = Notification.Name("TrackpadToolTrackpadStateChanged")

    private let lookupOverride: SymbolLookup?
    private let pretend: Pretend
    /// Where log lines go (true = warning); a test catches them here.
    var log: (_ warn: Bool, _ line: String) -> Void = { warn, line in
        if warn { Log.warn(line) } else { Log.info(line) }
    }
    private var watch = TrackpadWatch()
    /// Fine, no trackpad, unsupported, or not needed: what the menus show.
    var trackpadState: TrackpadWatch.State { watch.state }
    private var frameworkLooked = false
    /// Needed functions this macOS lacks (empty = all there).
    private(set) var missing: [String] = []

    /// Below this pressure a touch isn't pressing like a click (a click on a
    /// Force Touch trackpad reads about 90–130; a resting finger far less).
    static let clickPressureFloor: Float = 40

    private var handle: UnsafeMutableRawPointer?
    private var createList: MTDeviceCreateListFn?
    private var register: MTRegisterCallbackFn?
    private var unregister: MTRegisterCallbackFn?
    private var startDevice: MTDeviceStartFn?
    private var stopDevice: MTDeviceStopFn?
    private var familyID: MTDeviceGetFamilyIDFn?
    private var deviceID: MTDeviceGetDeviceIDFn?

    /// Which devices macOS listed: their numbers where macOS offers them,
    /// otherwise only how many (trackpads and others).
    private struct ListKey: Equatable {
        let count: Int
        let ids: [UInt64]?
    }

    private var deviceList: CFArray?
    private var devices: [MTDeviceRef] = []
    /// What macOS listed last time.
    private var listed = ListKey(count: 0, ids: nil)
    private var lastLoggedCount = -1
    private(set) var isRunning = false
    var deviceCount: Int { devices.count }
    /// Listening was asked for (even if no trackpad is connected yet).
    private var wanted = false
    private var lastDeviceCheck: TimeInterval = 0
    private var lastStartAttempt: TimeInterval = 0
    private let deliverLock = NSLock()

    // Guarded by `lock` (written on the framework's thread, read anywhere):
    private let lock = NSLock()
    private var _onFrame: (([TouchPoint], Double) -> Void)?
    private var _onForceFrame: (([TouchPoint]) -> Void)?
    /// Latest fingers per trackpad, with when that trackpad last reported.
    private var perDevice: [UInt: (points: [TouchPoint], at: TimeInterval)] = [:]
    /// Each trackpad's number, so finger ids from two trackpads never clash.
    private var deviceNumber: [UInt: Int32] = [:]
    private var _points: [TouchPoint] = []
    /// When each finger first touched (seconds, the framework's clock).
    private var _started: [Int32: Double] = [:]
    /// The framework's clock at the latest frame.
    private var _frameTime: Double = 0
    /// When the last frame arrived (seconds since boot, our clock).
    private var _lastFrame: TimeInterval = 0

    /// Called on the framework's own thread for every touch frame.
    var onFrame: (([TouchPoint], Double) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onFrame }
        set { lock.lock(); _onFrame = newValue; lock.unlock() }
    }

    /// Also called for every frame, for force-press detection.
    var onForceFrame: (([TouchPoint]) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onForceFrame }
        set { lock.lock(); _onForceFrame = newValue; lock.unlock() }
    }

    /// A finger on the trackpad and when it landed.
    struct LiveTouch {
        let point: TouchPoint
        let started: Double
    }

    /// Fingers on the trackpad right now, with when each landed. Empty if the
    /// trackpad has gone quiet, so old data never counts.
    var currentTouches: [LiveTouch] {
        lock.lock(); defer { lock.unlock() }
        guard ProcessInfo.processInfo.systemUptime - _lastFrame < 0.3 else { return [] }
        return _points.map { LiveTouch(point: $0, started: _started[$0.id] ?? 0) }
    }

    /// The framework's clock at the latest frame (same clock as `LiveTouch.started`).
    var frameTime: Double {
        lock.lock(); defer { lock.unlock() }
        return _frameTime
    }

    /// `lookup` stands in for the framework in tests; nil = the real one.
    init(lookup: SymbolLookup? = nil, pretend: Pretend = .none) {
        lookupOverride = lookup
        self.pretend = pretend
    }

    /// Loads the framework once and notes which needed functions are missing.
    private func loadFramework() -> Bool {
        if frameworkLooked { return missing.isEmpty }
        frameworkLooked = true
        let lookup: SymbolLookup
        if let override = lookupOverride {
            lookup = override
        } else {
            let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
            guard let h = dlopen(path, RTLD_NOW) else {
                missing = Self.neededFunctions
                return false
            }
            handle = h
            lookup = { dlsym(h, $0) }
        }
        missing = Self.missingFunctions(lookup)
        if pretend == .unsupported && missing.isEmpty { missing = ["MTDeviceStart (pretend)"] }
        guard missing.isEmpty else { return false }
        func sym<T>(_ name: String, _ type: T.Type) -> T? {
            guard let p = lookup(name) else { return nil }
            return unsafeBitCast(p, to: type)
        }
        createList = sym("MTDeviceCreateList", MTDeviceCreateListFn.self)
        register = sym("MTRegisterContactFrameCallback", MTRegisterCallbackFn.self)
        unregister = sym("MTUnregisterContactFrameCallback", MTRegisterCallbackFn.self)
        startDevice = sym("MTDeviceStart", MTDeviceStartFn.self)
        stopDevice = sym("MTDeviceStop", MTDeviceStopFn.self)
        familyID = sym("MTDeviceGetFamilyID", MTDeviceGetFamilyIDFn.self)
        deviceID = sym("MTDeviceGetDeviceID", MTDeviceGetDeviceIDFn.self)
        return true
    }

    /// The device list, or nil (also while pretending there's no trackpad).
    private func readList() -> CFArray? {
        guard pretend != .noTrackpad, let createList = createList else { return nil }
        return createList()?.takeRetainedValue()
    }

    /// Which devices a list holds. No list counts as an empty one.
    private func listKey(_ list: CFArray?) -> ListKey {
        guard let list = list else { return ListKey(count: 0, ids: deviceID == nil ? nil : []) }
        let count = CFArrayGetCount(list)
        guard let deviceID = deviceID else { return ListKey(count: count, ids: nil) }
        var ids: [UInt64] = []
        for i in 0..<count {
            guard let raw = CFArrayGetValueAtIndex(list, i) else { continue }
            var id: UInt64 = 0
            // No number for one of them: compare only how many.
            guard deviceID(UnsafeMutableRawPointer(mutating: raw), &id) == 0 else {
                return ListKey(count: count, ids: nil)
            }
            ids.append(id)
        }
        return ListKey(count: count, ids: ids.sorted())
    }

    /// Feeds a check into the watch: one log line per change, and a
    /// notice to open menus when what they show changes.
    @discardableResult
    private func report(_ reading: TrackpadWatch.Reading?) -> TrackpadWatch.Change? {
        let before = watch.state
        var change: TrackpadWatch.Change?
        if let reading = reading {
            change = watch.update(reading)
        } else {
            watch.notNeeded()
        }
        if let change = change {
            let line = TrackpadWatch.logLine(change, macOS: TrackpadWatch.macOSVersion)
            if case .found = change { log(false, line) } else { log(true, line) }
        }
        if watch.state != before {
            NotificationCenter.default.post(name: Self.stateChanged, object: self)
        }
        return change
    }

    /// Magic Mice report touches too; their family ids are 112–127.
    /// Built-in and Magic Trackpads are below 112 or from 128 up.
    private func isMouse(_ device: MTDeviceRef) -> (mouse: Bool, family: Int32) {
        guard let familyID = familyID else { return (false, -1) }
        var family: Int32 = 0
        _ = familyID(device, &family)
        return ((112...127).contains(family), family)
    }

    @discardableResult
    func start() -> Bool {
        let wasWanted = wanted
        wanted = true
        if isRunning { return true }
        // No trackpad found a moment ago: don't walk the device list again on
        // every settings change; refreshDevicesIfNeeded notices a new one.
        let now = ProcessInfo.processInfo.systemUptime
        if wasWanted && lastStartAttempt > 0 && now - lastStartAttempt < 10 { return false }
        lastStartAttempt = now
        guard loadFramework(), let register = register, let startDevice = startDevice else {
            report(.unsupported(missing: missing))
            return false
        }
        // No list or an unreadable one: no trackpad.
        let list = readList()
        deviceList = list
        devices = []
        listed = listKey(list)
        var skipped: [Int32] = []
        for i in 0..<(list.map(CFArrayGetCount) ?? 0) {
            guard let list = list, let raw = CFArrayGetValueAtIndex(list, i) else { continue }
            let device = UnsafeMutableRawPointer(mutating: raw)
            let kind = isMouse(device)
            if kind.mouse { skipped.append(kind.family); continue }
            // Its number first, so its first frames already get their own finger ids.
            lock.lock(); deviceNumber[UInt(bitPattern: device)] = Int32(devices.count); lock.unlock()
            register(device, contactCallback)
            startDevice(device, 0)
            devices.append(device)
        }
        isRunning = !devices.isEmpty
        // A loss or return is one line from the watch; otherwise the usual
        // line at launch, or when a second trackpad comes or goes.
        let change = report(.trackpads(devices.count))
        if change == nil && !devices.isEmpty && devices.count != lastLoggedCount {
            log(false, "Listening to \(devices.count) trackpad(s)" + (skipped.isEmpty ? "" : "; skipped \(skipped.count) mouse device(s) (family \(skipped.map(String.init).joined(separator: ", ")))"))
        }
        lastLoggedCount = devices.count
        return isRunning
    }

    func stop() {
        wanted = false
        stopDevices()
        report(nil)
    }

    private func stopDevices() {
        for device in devices {
            unregister?(device, contactCallback)
            stopDevice?(device)
        }
        devices = []
        deviceList = nil
        isRunning = false
        lock.lock(); _points = []; _started = [:]; perDevice = [:]; deviceNumber = [:]; lock.unlock()
    }

    /// Devices stop sending frames after sleep; start them again. Also
    /// works when no trackpad was there before (it may be now).
    func restart() {
        guard wanted else { return }
        lastStartAttempt = 0
        // Not through stop(): the trackpad is still needed, so the menus
        // don't flicker and nothing is logged unless something changed.
        stopDevices()
        start()
    }

    /// A trackpad connected, removed, or removed and back since the last
    /// look: start over with the new list. Checked by a 10 s timer and when
    /// a menu opens (`now`), only while gestures need the trackpad.
    func refreshDevicesIfNeeded(now force: Bool = false) {
        guard wanted, createList != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // A little under 10 s, so a timer firing a bit early doesn't skip a turn.
        if !force && now - lastDeviceCheck < 8 { return }
        lastDeviceCheck = now
        if listKey(readList()) != listed {
            restart()
        }
    }

    /// Number of fingers on the trackpad right now (0 if it has gone quiet).
    var touchCount: Int {
        lock.lock(); defer { lock.unlock() }
        return ProcessInfo.processInfo.systemUptime - _lastFrame < 0.3 ? _points.count : 0
    }

    fileprivate func deliver(_ raw: [TouchPoint], from device: MTDeviceRef?, timestamp: Double) {
        // Each trackpad sends frames on its own thread: handle one whole
        // frame at a time, in order, so the recognizer never runs twice at once.
        deliverLock.lock(); defer { deliverLock.unlock() }
        let now = ProcessInfo.processInfo.systemUptime
        let key = device.map { UInt(bitPattern: $0) } ?? 0
        lock.lock()
        let number = deviceNumber[key] ?? 0
        // Give each trackpad its own range of finger ids.
        let points = number == 0 ? raw : raw.map {
            TouchPoint(id: $0.id + number * 1000, x: $0.x, y: $0.y, pressure: $0.pressure, size: $0.size)
        }
        perDevice[key] = (points, now)
        // All trackpads' fingers together; a quiet trackpad's empty frames
        // no longer wipe out the fingers on the other one.
        // One trackpad (the usual case): its frame as is, no new array.
        let merged: [TouchPoint]
        if perDevice.count == 1 {
            merged = points
        } else {
            var all: [TouchPoint] = []
            for (_, entry) in perDevice where now - entry.at < 0.3 { all += entry.points }
            merged = all
        }
        _points = merged
        _lastFrame = now
        _frameTime = timestamp
        // When each finger landed: add new ones, drop lifted ones (only
        // rebuilt when a finger lifted, not on every frame).
        for p in merged where _started[p.id] == nil { _started[p.id] = timestamp }
        if _started.count > merged.count {
            _started = _started.filter { id, _ in merged.contains { $0.id == id } }
        }
        let frame = _onFrame, force = _onForceFrame
        lock.unlock()
        frame?(merged, timestamp)
        force?(merged)
    }
}
