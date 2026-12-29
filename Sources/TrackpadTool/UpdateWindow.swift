import AppKit
import SwiftUI

/// The small "there's a new version" window.
struct UpdateView: View {
    let release: AppRelease
    let currentVersion: String
    let onSkip: () -> Void
    let onLater: () -> Void
    let onDownload: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                Text("Version \(release.version) is available. You have \(currentVersion).")
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("What's new").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                ScrollView {
                    ReleaseNotesView(notes: release.notes)
                        .padding(10)
                }
                .frame(height: 220)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
            }

            HStack {
                Button("Skip this version", action: onSkip)
                Spacer()
                Button("Later", action: onLater)
                    .keyboardShortcut(.cancelAction)
                Button("Download…", action: onDownload)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 460)
    }
}

struct ReleaseNotesView: View {
    let notes: String

    var body: some View {
        let lines = NoteLine.lines(notes)
        VStack(alignment: .leading, spacing: 5) {
            if lines.isEmpty {
                Text("See the download page for what's new.").foregroundStyle(.secondary)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                row(line)
            }
        }
        .font(.callout)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ line: NoteLine) -> some View {
        switch line.kind {
        case .gap:
            Color.clear.frame(height: 2)
        case .heading:
            Text(line.styled).fontWeight(.semibold)
                .fixedSize(horizontal: false, vertical: true)
        case .text:
            Text(line.styled)
                .fixedSize(horizontal: false, vertical: true)
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•")
                Text(line.styled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(line.level) * 14)
        }
    }
}
