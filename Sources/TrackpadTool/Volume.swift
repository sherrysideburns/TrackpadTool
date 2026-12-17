import AppKit
import AudioToolbox
import CoreAudio
import SwiftUI

// MARK: - The Mac's output volume

/// Reads and sets the volume of the current output (speakers, headphones),
/// the same value the volume keys change. Needs no permission.
enum SystemVolume {
    static func outputDevice() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown else { return nil }
        return id
    }

    private static let volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    private static let muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    /// 0…1, or nil when the output has no volume of its own (some HDMI and
    /// digital outputs).
    static func get() -> Float? {
        var address = volumeAddress
        guard let device = outputDevice(), AudioObjectHasProperty(device, &address) else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    /// Whether the volume of the current output can be changed.
    static var canSet: Bool {
        var address = volumeAddress
        guard let device = outputDevice(), AudioObjectHasProperty(device, &address) else { return false }
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    static func set(_ level: Float, on given: AudioDeviceID? = nil) {
        guard let device = given ?? outputDevice() else { return }
        var value = Float32(min(max(level, 0), 1))
        let size = UInt32(MemoryLayout<Float32>.size)
        var address = volumeAddress
        let status = AudioObjectSetPropertyData(device, &address, 0, nil, size, &value)
        if status != noErr { Log.warn("Volume couldn't be set (CoreAudio \(status))") }
    }

    static var isMuted: Bool {
        var address = muteAddress
        guard let device = outputDevice(), AudioObjectHasProperty(device, &address) else { return false }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return false }
        return value != 0
    }

    static func setMuted(_ muted: Bool, on given: AudioDeviceID? = nil) {
        var address = muteAddress
        guard let device = given ?? outputDevice(), AudioObjectHasProperty(device, &address) else { return }
        var value = UInt32(muted ? 1 : 0)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }
}

// MARK: - The slider

/// The "Volume slider" action: after an up or down swipe the fingers stay
/// down and the volume follows them until they lift. Main thread only.
final class VolumeSlider {
    static let shared = VolumeSlider()

    private var level: Float = 0
    private var active = false
    private var lastSet: Float = -1
    /// Looked up once per slide, not on every movement.
    private var device: AudioDeviceID?
    private var muted = false

    private init() {}

    /// A swipe set to the slider was recognised.
    func begin() {
        guard SystemVolume.canSet, let current = SystemVolume.get() else {
            active = false
            GlassHUD.shared.show(symbol: "speaker.slash", text: "This sound output has no volume control")
            return
        }
        active = true
        device = SystemVolume.outputDevice()
        muted = SystemVolume.isMuted
        level = current
        lastSet = current
        VolumeHUD.shared.show(level: level, muted: muted)
    }

    /// The fingers moved up (positive) or down, as a share of the trackpad's height.
    func move(_ dy: Float) {
        guard active else { return }
        let range = SettingsStore.shared.settings.sliderSpeed.fullRange
        level = min(max(level + dy / range, 0), 1)
        // A tiny change isn't worth a call to the audio system.
        guard abs(level - lastSet) >= 0.004 || level == 0 || level == 1, level != lastSet else { return }
        lastSet = level
        var unmute = false
        if muted && level > 0 {
            // Turning the volume up unmutes, as the volume keys do.
            unmute = true
            muted = false
        }
        apply(level, unmute: unmute)
        VolumeHUD.shared.show(level: level, muted: muted)
    }

    // Setting the volume can take a while (Bluetooth speakers especially):
    // done on its own queue, only the newest level, never on the main thread.
    private let audioQueue = DispatchQueue(label: "TrackpadTool.volume", qos: .userInteractive)
    private let audioLock = NSLock()
    private var queuedLevel: Float?
    private var queuedUnmute = false

    private func apply(_ level: Float, unmute: Bool) {
        audioLock.lock()
        let idle = queuedLevel == nil
        queuedLevel = level
        if unmute { queuedUnmute = true }
        audioLock.unlock()
        guard idle else { return }   // the queue picks up the newest level
        let device = self.device
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            self.audioLock.lock()
            let level = self.queuedLevel
            let unmute = self.queuedUnmute
            self.queuedLevel = nil
            self.queuedUnmute = false
            self.audioLock.unlock()
            guard let level = level else { return }
            SystemVolume.set(level, on: device)
            if unmute { SystemVolume.setMuted(false, on: device) }
        }
    }

    /// The fingers lifted.
    func end() {
        guard active else { return }
        active = false
        VolumeHUD.shared.hideSoon()
    }

    /// The action run without a swipe (a click or a shortcut): show the volume.
    func showCurrent() {
        guard let current = SystemVolume.get() else {
            GlassHUD.shared.show(symbol: "speaker.slash", text: "This sound output has no volume control")
            return
        }
        VolumeHUD.shared.show(level: current, muted: SystemVolume.isMuted)
        VolumeHUD.shared.hideSoon()
    }
}

// MARK: - HUD

/// The volume slider as glass that morphs like a droplet: a round speaker
/// button forms first, then the bar pulls out of it and splits off; when
/// you let go the bar melts back into the button, which then disappears.
/// While you slide it updates in place.
final class VolumeHUD {
    static let shared = VolumeHUD()

    final class Model: ObservableObject {
        @Published var level: Float = 0
        @Published var muted = false
        /// The round button is on screen.
        @Published var isShown = false
        /// The bar has split off the button.
        @Published var open = false
        /// The level is changing: the handle swells into a see-through bubble.
        @Published var moving = false
        /// How far the drop is pulled along by its movement: negative = to the
        /// left, positive = to the right, 0 = round.
        @Published var stretch: CGFloat = 0
    }

    private let model = Model()
    private var panel: NSPanel?
    /// Counts shows, so a hide that finishes after a new show doesn't hide it.
    private var generation = 0
    private var hideWork: DispatchWorkItem?
    private var settleWork: DispatchWorkItem?
    static let button: CGFloat = 56
    static let barWidth: CGFloat = 300
    static let gap: CGFloat = 12
    private static let size = NSSize(width: button + gap + barWidth + glassMargin * 2,
                                     height: button + glassMargin * 2)

    private init() {}

    func show(level: Float, muted: Bool) {
        if model.level != level {
            if model.open { bubble(delta: CGFloat(level - model.level)) }
            model.level = level
        }
        if model.muted != muted { model.muted = muted }
        hideWork?.cancel()
        hideWork = nil
        let panel = makePanel()
        generation += 1
        let shown = generation
        if !panel.isVisible || !model.isShown {
            if !panel.isVisible { place(panel) }
            panel.orderFrontRegardless()
            animate(GlassMotion.appear) { self.model.isShown = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                guard let self = self, self.generation == shown, self.model.isShown else { return }
                self.animate(GlassMotion.open) { self.model.open = true }
            }
        } else if !model.open {
            animate(GlassMotion.open) { model.open = true }
        }
    }

    /// The handle turns into a bubble while the level moves, and settles
    /// back into a white handle a moment after it stops.
    private func bubble(delta: CGFloat) {
        // Faster changes pull the drop longer, like a raindrop running down glass.
        let pull = max(-0.7, min(0.7, delta * 14))
        // Only a visible change starts a new spring (not every tiny step).
        if !model.moving || abs(pull - model.stretch) > 0.08 {
            animate(.spring(response: 0.22, dampingFraction: 0.6)) {
                if !model.moving { model.moving = true }
                model.stretch = pull
            }
        }
        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            // Stops with a little wobble, then settles round.
            self.animate(.spring(response: 0.4, dampingFraction: 0.45)) {
                self.model.moving = false
                self.model.stretch = 0
            }
        }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    func hideSoon() {
        hideWork?.cancel()
        let shown = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.generation == shown else { return }
            // The bar melts back into the button, then the button goes.
            self.animate(GlassMotion.close) { self.model.open = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                guard self.generation == shown else { return }
                self.animate(GlassMotion.close) { self.model.isShown = false }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                // Only if nothing showed it again meanwhile.
                guard self.generation == shown, !self.model.isShown else { return }
                self.panel?.orderOut(nil)
            }
            // Let the window and its glass go after a while (memory first).
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                guard self.generation == shown, !self.model.isShown else { return }
                self.panel?.contentView = nil
                self.panel = nil
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    private func animate(_ animation: Animation, _ change: () -> Void) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(still ? nil : animation, change)
    }

    private func makePanel() -> NSPanel {
        if let p = panel { return p }
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isFloatingPanel = true
        p.level = .popUpMenu
        prepareGlassPanel(p)
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.contentView = NSHostingView(rootView: VolumeHUDView(model: model).environment(\.colorScheme, .dark))
        panel = p
        return p
    }

    private func place(_ panel: NSPanel) {
        let size = Self.size
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let frame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.minY + frame.height * 0.14,
                              width: size.width, height: size.height), display: true)
    }
}

private struct VolumeHUDView: View {
    @ObservedObject var model: VolumeHUD.Model
    @Namespace private var glass

    private var symbol: String {
        if model.muted || model.level <= 0 { return "speaker.slash.fill" }
        if model.level < 0.34 { return "speaker.wave.1.fill" }
        if model.level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    var body: some View {
        let level = model.muted ? 0 : CGFloat(model.level)
        // Container spacing = layout gap: apart at rest, melting while they move.
        GlassGroup(spacing: VolumeHUD.gap) {
            HStack(spacing: VolumeHUD.gap) {
                if model.isShown {
                    Image(systemName: symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: VolumeHUD.button, height: VolumeHUD.button)
                        .glassSurface(in: Circle())
                        .glassEntrance(materialize: true)
                        .glassMorph("button", in: glass)
                }
                if model.isShown && model.open {
                    // Like Control Center's slider: a thin track with a white
                    // handle that swells into a see-through bubble while it moves.
                    HStack(spacing: 10) {
                        Image(systemName: "speaker.fill")
                            .font(.system(size: 11, weight: .semibold))
                        GeometryReader { geo in
                            let thumb: CGFloat = 16
                            let x = (geo.size.width - thumb) * level
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.25))
                                    .frame(height: 5)
                                Capsule().fill(Color.white)
                                    .frame(width: x + thumb / 2, height: 5)
                                VolumeThumb(moving: model.moving, stretch: model.stretch)
                                    .frame(width: thumb, height: thumb)
                                    .offset(x: x)
                            }
                            .frame(height: geo.size.height)
                        }
                        .frame(height: 20)
                        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: level)
                        Image(systemName: "speaker.wave.3.fill")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .padding(.horizontal, 18)
                    .frame(width: VolumeHUD.barWidth, height: VolumeHUD.button)
                    .glassSurface(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    // Pulled out of the button: it melts from its neighbour.
                    .glassEntrance(materialize: false)
                    .glassMorph("bar", in: glass)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Volume \(Int((model.level * 100).rounded())) percent")
    }
}

/// The slider's handle: a small white dot at rest. While the level moves
/// it swells into a clear drop of glass, stretched out behind it in the
/// direction it travels like a raindrop, and wobbles round when it stops.
private struct VolumeThumb: View {
    let moving: Bool
    let stretch: CGFloat

    var body: some View {
        let pull = abs(stretch)
        ZStack {
            Circle().fill(Color.white)
                .opacity(moving ? 0 : 1)
            if moving {
                Capsule().fill(Color.white.opacity(0.001))
                    .glassSurface(.clear, dimming: 0, in: Capsule())
                    .transition(.opacity)
            }
        }
        .shadow(color: .black.opacity(moving ? 0 : 0.15), radius: 2, y: 1)
        // Bigger while moving; longer and a little thinner the faster it goes,
        // with the front fixed so the drop trails behind.
        .scaleEffect(x: (moving ? 1.4 : 1) * (1 + pull), y: (moving ? 1.4 : 1) * (1 - pull * 0.25),
                     anchor: stretch > 0 ? .trailing : (stretch < 0 ? .leading : .center))
    }
}
