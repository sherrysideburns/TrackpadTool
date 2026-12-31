import AppKit
import SwiftUI

/// What a new user starts with: a ready combo, or none.
enum StartingSetup: String, CaseIterable, Identifiable {
    case chill, work, music, noCombo
    var id: String { rawValue }

    var combo: ReadyCombo? { MoveCatalog.combos.first { $0.id == rawValue } }

    var title: String { combo?.name ?? "Start without a combo" }

    var summary: String {
        switch self {
        case .chill:
            return "Hide or switch apps with three fingers, open links in a new tab with a three-finger click, and control music from the corners."
        case .work:
            return "Minimize and switch windows with three fingers, snap them side by side with four, and click with four to see your desktop."
        case .music:
            return "Swipe three fingers for volume and tracks, click with three to play or pause, and use the corners as music buttons."
        case .noCombo:
            return "macOS keeps all its gestures. You can pick a combo later on the Combos page."
        }
    }

    /// The rows the combo uses, for its pictures.
    var rows: [MoveRow] {
        guard let combo = combo else { return [] }
        return MoveRow.allCases.filter { combo.moves[$0] != nil }
    }

    var settings: Settings { .starting(with: combo) }
}

/// The choice on the welcome window, and which page it shows (a class,
/// because the @State macro needs full Xcode).
final class WelcomeModel: ObservableObject {
    @Published var choice: StartingSetup = .chill
    /// Set while the practice page is showing, to the line on what the swipe
    /// does; nil on the first page.
    @Published var practising: String? {
        didSet {
            // A practice starts from scratch.
            swipeWorked = false
            waitedLong = false
            onPracticeChanged?()
        }
    }
    /// The practised swipe was seen with Accessibility allowed.
    @Published var swipeWorked = false
    /// Waited Practice.patience seconds without a swipe.
    @Published var waitedLong = false
    /// Set by the app: practice mode follows whether the practice page is in front.
    var onPracticeChanged: (() -> Void)?
}

/// Shown once, the first time TrackpadTool opens: what it does, the
/// Accessibility permission, and how to start. Then a page to try one gesture.
struct WelcomeView: View {
    @ObservedObject var status: StatusWatcher
    @ObservedObject var model: WelcomeModel
    /// The macOS gestures that clash with the practised one.
    @StateObject private var conflicts = ConflictChecker()
    /// Only on first launch: shown again later, it must not replace your setup.
    let choosesSetup: Bool
    /// "Get started" with a combo: keep it now, before the practice page.
    let onChoose: (StartingSetup) -> Void
    let onDone: (StartingSetup?) -> Void

    init(status: StatusWatcher, choosesSetup: Bool, model: WelcomeModel = WelcomeModel(),
         onChoose: @escaping (StartingSetup) -> Void = { _ in },
         onDone: @escaping (StartingSetup?) -> Void) {
        self.status = status
        self.choosesSetup = choosesSetup
        self.model = model
        self.onChoose = onChoose
        self.onDone = onDone
    }

    var body: some View {
        Group {
            if let resultLine = model.practising {
                practicePage(resultLine)
                    .task(id: status.accessibilityTrusted) {
                        // The wait starts only once Accessibility is allowed, and starts again if it is switched off and on.
                        model.waitedLong = false
                        guard status.accessibilityTrusted else { return }
                        // Ends with the page: the task is cancelled when the page goes away.
                        try? await Task.sleep(nanoseconds: UInt64(Practice.patience * 1_000_000_000))
                        if !Task.isCancelled { model.waitedLong = true }
                    }
            } else {
                startPage
            }
        }
    }

    private var startPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Welcome to TrackpadTool").font(.title2.weight(.semibold))
                    Text("Choose what your trackpad gestures do: snap and switch windows, switch tabs, copy and paste, take screenshots and more.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            step(1, "Allow Accessibility") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("TrackpadTool needs this to move windows, press shortcuts for you and notice clicks. It doesn't read what you type or what's on screen.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if status.accessibilityTrusted {
                        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        HStack {
                            Button("Open Accessibility settings") {
                                AX.requestTrust()
                                ConflictChecker.openAccessibilitySettings()
                            }
                            Text("Switch TrackpadTool on in the list.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if choosesSetup {
                step(2, "Choose how to start") {
                    VStack(spacing: 6) {
                        ForEach(StartingSetup.allCases) { setup in
                            choiceRow(setup)
                        }
                        Text("You can change every gesture later, or switch combos on the Combos page.")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            step(choosesSetup ? 3 : 2, "Check for clashes") {
                Text("If macOS uses the same gestures, both react. The Combos page shows you which ones to switch off in Trackpad settings.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                // Shown again, the main button leads to the practice page, as
                // "Get started" does on first launch.
                if !choosesSetup {
                    Button("Done") { onDone(nil) }
                        .controlSize(.large)
                }
                Button(choosesSetup ? "Get started" : "Try a gesture") { primaryPressed() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    /// The page for the chosen combo: the picture, the result or what to check, Skip or Done.
    private func practicePage(_ resultLine: String) -> some View {
        PracticeView(
            resultLine: resultLine,
            help: Practice.help(accessibilityTrusted: status.accessibilityTrusted,
                                trackpad: status.trackpad,
                                secondsWaiting: model.waitedLong ? Practice.patience : 0),
            worked: model.swipeWorked,
            clashes: conflicts.macOSIssues(for: Practice.gesture),
            onFixAccessibility: {
                AX.requestTrust()
                ConflictChecker.openAccessibilitySettings()
            },
            onOpenTrackpad: { ConflictChecker.openTrackpadSettings() },
            onDone: { onDone(nil) })
            .onAppear { conflicts.refresh() }
    }

    /// "Get started": a combo is kept at once and the practice page follows; no combo closes as before.
    /// Shown again: "Try a gesture" goes to the practice page and changes nothing.
    private func primaryPressed() {
        let combo = model.choice.combo
        guard Practice.isOffered(firstLaunch: choosesSetup, combo: combo) else { onDone(model.choice); return }
        if choosesSetup, let combo = combo {
            onChoose(model.choice)
            model.practising = Practice.resultLine(for: combo)
        } else {
            let store = SettingsStore.shared
            let action = store.effectiveConfig(for: Practice.gesture, app: nil).kind
            model.practising = Practice.resultLine(action: action, enabled: store.settings.enabled)
        }
    }

    private func step<Content: View>(_ number: Int, _ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.accentColor.opacity(0.18)))
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                content()
            }
        }
    }

    private func choiceRow(_ setup: StartingSetup) -> some View {
        let selected = model.choice == setup
        return Button {
            model.choice = setup
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    // Level with the name, which sits beside the pictures.
                    .frame(height: setup.rows.isEmpty ? nil : 26)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(setup.title).font(.body.weight(.medium))
                        Spacer(minLength: 0)
                        ForEach(setup.rows) { row in
                            GestureArt(row: row).frame(width: 42, height: 26)
                        }
                    }
                    Text(setup.summary).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(selected ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .stroke(selected ? Color.accentColor.opacity(0.6) : Color.clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The practice page: one three-finger swipe left, the moving picture, the
/// success sign or what to check, and Skip, which becomes Done after success.
struct PracticeView: View {
    /// What the swipe does in your setup.
    let resultLine: String
    let help: Practice.Help
    let worked: Bool
    /// macOS's own warnings for the practised swipe.
    let clashes: [String]
    let onFixAccessibility: () -> Void
    let onOpenTrackpad: () -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Try it").font(.title2.weight(.semibold))
                Text("Swipe three fingers to the left on your trackpad.")
                    .foregroundStyle(.secondary)
            }

            PracticeSwipeArt()
                .frame(width: 320, height: 198)
                .frame(maxWidth: .infinity)

            if worked {
                successSign
            } else {
                helpNote
            }

            ForEach(clashes, id: \.self) { line in
                Text(line)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button(worked ? "Done" : "Skip") { onDone() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private var successSign: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(.green)
            Text("It works").font(.title3.weight(.semibold))
            Text(resultLine).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var helpNote: some View {
        switch help {
        case .nothingYet:
            EmptyView()
        case .accessibilityOff:
            note("Allow Accessibility for TrackpadTool first. Without it, gestures can't do anything.",
                 button: "Open Accessibility settings", action: onFixAccessibility)
        case .noTrackpad:
            note("No trackpad found. This needs a Mac trackpad, or one connected to this Mac.",
                 button: nil, action: {})
        case .checkMacOS:
            note("No swipe yet. Check that macOS's own three-finger swipes are off, or set to four fingers, in Trackpad settings.",
                 button: "Open Trackpad settings", action: onOpenTrackpad)
        }
    }

    private func note(_ text: String, button: String?, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(text)
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let button = button {
                Button(button, action: action)
            }
        }
    }
}
