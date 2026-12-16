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

    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    private static var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    /// 0…1, or nil when the output has no volume of its own (some HDMI and
    /// digital outputs).
    static func get() -> Float? {
        guard let device = outputDevice(), AudioObjectHasProperty(device, &volumeAddress) else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &volumeAddress, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    /// Whether the volume of the current output can be changed.
    static var canSet: Bool {
        guard let device = outputDevice(), AudioObjectHasProperty(device, &volumeAddress) else { return false }
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(device, &volumeAddress, &settable) == noErr && settable.boolValue
    }

    static func set(_ level: Float, on given: AudioDeviceID? = nil) {
        guard let device = given ?? outputDevice() else { return }
        var value = Float32(min(max(level, 0), 1))
        let size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectSetPropertyData(device, &volumeAddress, 0, nil, size, &value)
        if status != noErr { Log.warn("Volume couldn't be set (CoreAudio \(status))") }
    }

    static var isMuted: Bool {
        guard let device = outputDevice(), AudioObjectHasProperty(device, &muteAddress) else { return false }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &muteAddress, 0, nil, &size, &value) == noErr else { return false }
        return value != 0
    }

    static func setMuted(_ muted: Bool, on given: AudioDeviceID? = nil) {
        guard let device = given ?? outputDevice(), AudioObjectHasProperty(device, &muteAddress) else { return }
        var value = UInt32(muted ? 1 : 0)
        AudioObjectSetPropertyData(device, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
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
        SystemVolume.set(level, on: device)
        if muted && level > 0 {
            // Turning the volume up unmutes, as the volume keys do.
            SystemVolume.setMuted(false, on: device)
            muted = false
        }
        VolumeHUD.shared.show(level: level, muted: muted)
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

/// A tile of dark glass with a volume bar, like Control Center's Sound
/// tile, near the bottom of the screen with the pointer. The glass forms
/// first, then the bar; while you slide it updates in place.
final class VolumeHUD {
    static let shared = VolumeHUD()

    final class Model: ObservableObject {
        @Published var level: Float = 0
        @Published var muted = false
        @Published var isShown = false
        @Published var contentShown = false
    }

    private let model = Model()
    private var panel: NSPanel?
    /// Counts shows, so a hide that finishes after a new show doesn't hide it.
    private var generation = 0
    private var hideWork: DispatchWorkItem?
    private static let size = NSSize(width: 320 + glassMargin * 2, height: 84 + glassMargin * 2)

    private init() {}

    func show(level: Float, muted: Bool) {
        if model.level != level { model.level = level }
        if model.muted != muted { model.muted = muted }
        hideWork?.cancel()
        hideWork = nil
        let panel = makePanel()
        if !panel.isVisible || !model.isShown {
            generation += 1
            let shown = generation
            if !panel.isVisible { place(panel) }
            panel.orderFrontRegardless()
            animate(GlassMotion.appear) { self.model.isShown = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                guard let self = self, self.generation == shown, self.model.isShown else { return }
                self.animate(.easeOut(duration: 0.2)) { self.model.contentShown = true }
            }
        } else if !model.contentShown {
            model.contentShown = true
        }
    }

    func hideSoon() {
        hideWork?.cancel()
        let shown = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.animate(.easeIn(duration: 0.1)) { self.model.contentShown = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                guard self.generation == shown else { return }
                self.animate(GlassMotion.close) { self.model.isShown = false }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                // Only if nothing showed it again meanwhile.
                guard self.generation == shown, !self.model.isShown else { return }
                self.panel?.orderOut(nil)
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

    private var symbol: String {
        if model.muted || model.level <= 0 { return "speaker.slash.fill" }
        if model.level < 0.34 { return "speaker.wave.1.fill" }
        if model.level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    var body: some View {
        let level = model.muted ? 0 : CGFloat(model.level)
        GlassGroup {
            if model.isShown {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Sound").font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 12) {
                        Image(systemName: symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 22)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.22))
                                Capsule().fill(Color.white)
                                    .frame(width: max(22, geo.size.width * level))
                                    .opacity(level > 0 ? 1 : 0)
                            }
                        }
                        .frame(height: 22)
                        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: level)
                        Text("\(Int((model.level * 100).rounded())) %")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .contentTransition(.numericText())
                            .frame(width: 46, alignment: .trailing)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(width: 320)
                .opacity(model.contentShown ? 1 : 0)
                .glassSurface(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .glassEntrance(materialize: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Volume \(Int((model.level * 100).rounded())) percent")
    }
}
