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

/// The choice on the welcome window (a class, because the @State macro
/// needs full Xcode).
final class WelcomeModel: ObservableObject {
    @Published var choice: StartingSetup = .chill
}

/// Shown once, the first time TrackpadTool opens: what it does, the
/// Accessibility permission, and how to start.
struct WelcomeView: View {
    @ObservedObject var status: StatusWatcher
    @StateObject private var model = WelcomeModel()
    /// Only on first launch: shown again later, it must not replace your setup.
    let choosesSetup: Bool
    let onDone: (StartingSetup?) -> Void

    init(status: StatusWatcher, choosesSetup: Bool, onDone: @escaping (StartingSetup?) -> Void) {
        self.status = status
        self.choosesSetup = choosesSetup
        self.onDone = onDone
    }

    var body: some View {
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
                Button(choosesSetup ? "Get started" : "Done") { onDone(choosesSetup ? model.choice : nil) }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(20)
        .frame(width: 560)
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
