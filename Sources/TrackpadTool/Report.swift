import AppKit
import SwiftUI
import SystemConfiguration
import UniformTypeIdentifiers

/// "Report a problem": builds a short report about this Mac and the last log
/// lines, with personal details taken out, and lets the person send it by
/// email or as a GitHub issue. Nothing is sent without them seeing it first.
enum ProblemReport {
    /// Where email reports go. Empty: the person types the address.
    static let supportEmail = ""
    static let issuesURL = AppInfo.website.appendingPathComponent("issues/new")

    /// The report text. Settings (which include app identifiers) only when asked.
    static func build(description: String, includeSettings: Bool, logTail: String? = nil) -> String {
        let store = SettingsStore.shared
        let s = store.settings
        let modulesOn = ModuleID.allCases.filter { store.isOn($0) }.map(\.title)
        let usedGestures = Gesture.allCases.filter { store.isUsed($0) }.count
        var lines: [String] = []
        lines.append("TrackpadTool problem report")
        lines.append("")
        lines.append("What happened:")
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        lines.append(text.isEmpty ? "(no description)" : scrub(text))
        lines.append("")
        lines.append("TrackpadTool \(AppInfo.version) (build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
        lines.append("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("Mac model: \(macModel()) · \(NSScreen.screens.count) display(s) · \(MultitouchReader.shared.deviceCount) trackpad(s)")
        lines.append("Accessibility: \(AX.isTrusted ? "allowed" : "not allowed")")
        lines.append("Gestures: \(s.enabled ? "on" : "paused") · Advanced mode: \(s.advancedMode ? "on" : "off")")
        lines.append("Modules on: \(modulesOn.joined(separator: ", "))")
        lines.append("Gestures with an action: \(usedGestures) · per-app setups: \(s.apps.count) · keyboard shortcuts: \(s.keyShortcuts.count)")
        lines.append(TapPauseCounter.reportLine(count: GestureEngine.shared.clickTapPauseCount))
        lines.append("Stopped unexpectedly last time: \(Log.previousSessionEndedUnexpectedly ? "yes" : "no")")
        if includeSettings, let data = try? encoder.encode(s), let json = String(data: data, encoding: .utf8) {
            lines.append("")
            lines.append("Settings:")
            lines.append(scrub(json))
        }
        lines.append("")
        lines.append("Last log lines:")
        lines.append(scrub(logTail ?? Log.tail(lines: 300)))
        return lines.joined(separator: "\n")
    }

    /// A shorter version that fits in a GitHub link.
    static func short(description: String) -> String {
        let full = build(description: description, includeSettings: false)
        let head = full.components(separatedBy: "\nLast log lines:")[0]
        let log = scrub(Log.tail(lines: 40))
        var body = head + "\nLast log lines:\n```\n" + log + "\n```\n\n(Shortened. You can attach the full report file here as well.)"
        if body.count > 6000 { body = String(body.suffix(6000)) }
        return body
    }

    /// Writes the settings part of the report. Slashes stay as they are, so
    /// scrub recognises the folders in it.
    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }

    /// The GitHub issue title: the first line of what was typed, cleaned.
    static func issueTitle(description: String) -> String {
        // Clean first: cutting first could leave half an address behind.
        let firstLine = scrub(description).split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return firstLine.isEmpty ? "Problem report (\(AppInfo.version))" : String(firstLine.prefix(80))
    }

    /// The message of the email; the report itself is attached.
    static func mailText(description: String) -> String {
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "The report is attached." : scrub(text)
    }

    /// Takes out folders, email addresses, the user's account and full name,
    /// and the Mac's name.
    static func scrub(_ text: String, home: String = NSHomeDirectory(), names: [String] = personalWords) -> String {
        // Folders first (the home folder holds the account name), then email
        // addresses, so a name inside one doesn't leave the domain behind.
        var out = hideFolders(in: text, home: home)
        out = out.replacingOccurrences(of: emailPattern, with: "[email]", options: .regularExpression)
        for word in names {
            out = out.replacingOccurrences(of: word, with: "[removed]", options: .caseInsensitive)
        }
        return out
    }

    /// An address needs a domain ending of at least two letters, so "me@home"
    /// and "@ 5 pm" stay.
    private static let emailPattern =
        #"(?!['’])[\p{L}\p{M}\p{N}._%+\-'’!#$&*~^|]+@(?:[\p{L}\p{M}\p{N}_\-]+\.)+(?:xn--[A-Za-z0-9\-]+|\p{L}[\p{L}\p{M}]+)"#

    /// Top folders that make even a one-part path, like "/tmp", a folder.
    private static let topFolders: Set<String> = [
        "volumes", "private", "tmp", "var", "applications", "library", "system", "opt", "etc", "usr",
    ]

    /// Replaces folder and file paths. A folder name may hold spaces, so a
    /// path runs on to the next punctuation: better too much hidden than too
    /// little. Web addresses stay.
    private static func hideFolders(in text: String, home: String) -> String {
        let chars = Array(text)
        let homeChars = Array(home.count > 1 ? home : "")

        func has(_ prefix: [Character], at i: Int) -> Bool {
            guard !prefix.isEmpty, i + prefix.count <= chars.count else { return false }
            return prefix.indices.allSatisfy { chars[i + $0].lowercased() == prefix[$0].lowercased() }
        }
        func isSpace(at i: Int) -> Bool { i >= chars.count || chars[i].isWhitespace }
        /// Punctuation that ends a path without quotes around it.
        func isDelimiter(at i: Int) -> Bool {
            if ",;\"“”)]}>".contains(chars[i]) { return true }
            return chars[i] == ":" && isSpace(at: i + 1)
        }
        /// Whether a folder or file name can start here.
        func hasName(at i: Int) -> Bool {
            !isSpace(at: i) && chars[i] != "/" && !isDelimiter(at: i)
        }
        /// Whether a path that reaches `i` stops there (so the home folder
        /// /Users/sam doesn't match /Users/samantha).
        func endsPath(at i: Int) -> Bool {
            if i >= chars.count || chars[i].isNewline || isDelimiter(at: i) { return true }
            if chars[i] == "." { return isSpace(at: i + 1) }
            guard "'’`".contains(chars[i]) else { return false }
            return i + 1 >= chars.count || !(chars[i + 1].isLetter || chars[i + 1].isNumber)
        }
        /// Where the path that starts at `start` and continues at `from` ends.
        func pathEnd(start: Int, from: Int) -> Int {
            // In quotes: up to the matching quote.
            let quotes: [Character: Character] = ["\"": "\"", "'": "'", "`": "`", "“": "”", "‘": "’", "«": "»"]
            if start > 0, let closer = quotes[chars[start - 1]] {
                var k = from
                while k < chars.count, !chars[k].isNewline {
                    // An apostrophe in "Anna's" doesn't close the quote.
                    let apostrophe = (closer == "'" || closer == "’") && k + 1 < chars.count
                        && (chars[k + 1].isLetter || chars[k + 1].isNumber)
                    if chars[k] == closer, chars[k - 1] != "\\", !apostrophe { return k }
                    k += 1
                }
            }
            var k = from
            var open = 0  // brackets opened inside the path, like "Files (old)"
            while k < chars.count, !chars[k].isNewline {
                if "([{<".contains(chars[k]) {
                    open += 1
                } else if ")]}>".contains(chars[k]), open > 0 {
                    open -= 1
                } else if isDelimiter(at: k) {
                    break
                }
                k += 1
            }
            while k > from, chars[k - 1].isWhitespace { k -= 1 }
            return k
        }
        /// What to write instead of a path starting at `i`, and where it ends.
        func path(at i: Int) -> (String, Int)? {
            var slash = i
            var isFileURL = false
            if has(Array("file:/"), at: i) {
                isFileURL = true
                slash = i + 5
                while slash + 1 < chars.count, chars[slash + 1] == "/" { slash += 1 }
            }
            let boundary = isFileURL || i == 0 || chars[i - 1].isWhitespace
                || "\"'“”‘’«»`()[]{}<>=:".contains(chars[i - 1])
            if chars[slash] == "~" {
                guard boundary, has(Array("~/"), at: slash), hasName(at: slash + 2) else { return nil }
                return ("~/[folder]", pathEnd(start: i, from: slash + 2))
            }
            guard chars[slash] == "/" else { return nil }

            if has(homeChars, at: slash) {
                let after = slash + homeChars.count
                if after < chars.count, chars[after] == "/" {
                    guard hasName(at: after + 1) else { return ("~/", after + 1) }
                    return ("~/[folder]", pathEnd(start: i, from: after + 1))
                }
                if endsPath(at: after) { return ("~", after) }
            }
            let users = Array("/Users/")
            if has(users, at: slash), hasName(at: slash + users.count) {
                return ("/Users/[user]", pathEnd(start: i, from: slash + users.count))
            }

            // "swipe left / right" is not a path: a name doesn't start with a space.
            var first = slash + 1
            while first < chars.count, chars[first] == "/" { first += 1 }
            guard boundary, hasName(at: first) else { return nil }
            let end = pathEnd(start: i, from: first)
            let parts = String(chars[first..<end]).split(separator: "/")
            let top = (parts.first?.prefix { !$0.isWhitespace } ?? "")
                .trimmingCharacters(in: .punctuationCharacters).lowercased()
            guard isFileURL || parts.count >= 2 || topFolders.contains(top) else { return nil }
            return ("[folder]", end)
        }

        var out = ""
        var i = 0
        while i < chars.count {
            if "hH".contains(chars[i]), has(Array("http://"), at: i) || has(Array("https://"), at: i) {
                var end = i
                while end < chars.count, !chars[end].isWhitespace, !"\"<>“”".contains(chars[end]) { end += 1 }
                out += String(chars[i..<end])
                i = end
            } else if "/~fF".contains(chars[i]), let (replacement, end) = path(at: i) {
                out += replacement
                i = end
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return out
    }

    /// Names to take out, looked up once. (Host.current() can wait on the
    /// network; these answer at once.)
    static let personalWords: [String] = {
        let computerName = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? ""
        let localName = SCDynamicStoreCopyLocalHostName(nil) as String? ?? ""
        return [NSFullUserName(), NSUserName(), computerName, localName].filter { $0.count >= 3 }
    }()

    /// The model identifier, like "Mac15,3" (not the serial number).
    private static func macModel() -> String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "unknown" }
        var chars = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &chars, &size, nil, 0)
        return String(cString: chars)
    }

    /// Writes the report to a temporary file to attach.
    static func file(_ text: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("TrackpadTool report.txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            Log.error("Couldn’t write the report file: \(error.localizedDescription)")
            return nil
        }
    }
}

/// What's typed and ticked in the report window.
final class ReportModel: ObservableObject {
    @Published var description = ""
    @Published var includeSettings = false
    @Published var showPreview = false
    @Published var message: String?

    /// Read once per window, not on every keystroke; build cleans it.
    private lazy var logTail = Log.tail(lines: 300)

    var report: String {
        ProblemReport.build(description: description, includeSettings: includeSettings, logTail: logTail)
    }
}

struct ReportView: View {
    @StateObject private var model = ReportModel()
    let onClose: () -> Void

    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Report a problem").font(.title2.weight(.semibold))
            Text("What went wrong? The more you tell, the easier it is to fix.")
                .foregroundStyle(.secondary)
            TextEditor(text: $model.description)
                .font(.body)
                .frame(height: 110)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))

            VStack(alignment: .leading, spacing: 6) {
                Text("The report also holds your TrackpadTool and macOS version, Mac model, which modules are on, and the last lines of the error log. Email addresses, folders, your name and your Mac's name are taken out.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Include my settings (which gestures do what, and the apps with their own setup)",
                       isOn: $model.includeSettings)
                    .font(.caption)
                DisclosureGroup("See exactly what's sent", isExpanded: $model.showPreview) {
                    if model.showPreview {
                        ScrollView {
                            Text(model.report)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 180)
                    }
                }
                .font(.caption)
            }

            if let message = model.message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }

            HStack {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.report, forType: .string)
                    model.message = "Report copied. Paste it in a message to the developer."
                }
                Button("Save as file…") { save() }
                Spacer()
                Button("GitHub issue…") { openIssue() }
                    .help("Needs a GitHub account with access to the TrackpadTool repository")
                Button("Email…") { email() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 560)
    }

    private func email() {
        guard let file = ProblemReport.file(model.report),
              let service = NSSharingService(named: .composeEmail) else {
            model.message = "No email app is set up. Use Copy or Save as file instead."
            return
        }
        if !ProblemReport.supportEmail.isEmpty { service.recipients = [ProblemReport.supportEmail] }
        service.subject = "TrackpadTool \(AppInfo.version): problem report"
        service.perform(withItems: [ProblemReport.mailText(description: model.description), file])
        Log.breadcrumb("Problem report: opened in Mail")
        onClose()
    }

    private func openIssue() {
        var parts = URLComponents(url: ProblemReport.issuesURL, resolvingAgainstBaseURL: false)
        parts?.queryItems = [
            URLQueryItem(name: "title", value: ProblemReport.issueTitle(description: model.description)),
            URLQueryItem(name: "body", value: ProblemReport.short(description: model.description)),
        ]
        if let url = parts?.url {
            NSWorkspace.shared.open(url)
            Log.breadcrumb("Problem report: opened a GitHub issue")
            onClose()
        }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "TrackpadTool report.txt"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try model.report.write(to: url, atomically: true, encoding: .utf8)
                model.message = "Saved. Send the file to the developer."
            } catch {
                model.message = "Couldn’t save: \(error.localizedDescription)"
            }
        }
    }
}
