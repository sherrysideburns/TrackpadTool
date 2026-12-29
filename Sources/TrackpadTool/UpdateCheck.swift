import Foundation

/// "Is there a new version?": asks GitHub for the newest release. The rules
/// (which version is newer, when to ask, what to show) are kept apart from the
/// screens, so they can be tested.
enum UpdateRules {
    static let dayInterval: TimeInterval = 24 * 60 * 60

    /// "v0.10.0" → [0, 10, 0]. Nil when it isn't a version number.
    static func parts(_ version: String) -> [Int]? {
        var text = Substring(version)
        if text.first == "v" || text.first == "V" { text = text.dropFirst() }
        let pieces = text.split(separator: ".", omittingEmptySubsequences: false)
        var numbers: [Int] = []
        for piece in pieces {
            guard !piece.isEmpty, piece.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(piece) else { return nil }
            numbers.append(n)
        }
        return numbers
    }

    /// Part by part, as numbers. Anything unreadable (also "dev") is not newer.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard var a = parts(candidate), var b = parts(current) else { return false }
        let count = max(a.count, b.count)
        a += Array(repeating: 0, count: count - a.count)
        b += Array(repeating: 0, count: count - b.count)
        return b.lexicographicallyPrecedes(a)
    }

    /// A daily check is due 24 hours after GitHub last answered. A saved time
    /// in the future (the clock was changed) counts as due.
    static func isDue(daily: Bool, lastAnswer: Date?, now: Date) -> Bool {
        guard daily else { return false }
        guard let last = lastAnswer else { return true }
        return last > now || now.timeIntervalSince(last) >= dayInterval
    }

    /// A skipped version only comes back when you ask with the button.
    static func shouldShow(_ version: String, current: String, skipped: String?, byButton: Bool) -> Bool {
        isNewer(version, than: current) && (byButton || version != skipped)
    }
}

/// The newest release, as far as TrackpadTool uses it.
struct AppRelease: Equatable {
    /// Without the leading "v".
    let version: String
    /// The "What's new" part of the release text; empty when there's none.
    let notes: String
    /// Always a page of TrackpadTool on GitHub.
    let page: URL

    static let latestPage = URL(string: "https://github.com/sherrysideburns/TrackpadTool/releases/latest")!
    private static let allowedStart = "https://github.com/sherrysideburns/TrackpadTool/"

    private struct Answer: Decodable {
        let tag_name: String
        let body: String?
        let html_url: String?
        let draft: Bool?
        let prerelease: Bool?
    }

    /// Reads GitHub's answer; nil when it can't be used.
    static func read(_ data: Data) -> AppRelease? {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
              answer.draft != true, answer.prerelease != true,
              UpdateRules.parts(answer.tag_name) != nil else { return nil }
        var version = answer.tag_name
        if version.first == "v" || version.first == "V" { version.removeFirst() }
        return AppRelease(version: version, notes: whatsNew(answer.body ?? ""), page: safePage(answer.html_url))
    }

    /// The text between the "## What's new in …" heading and the
    /// "Every version:" line; without both, the whole text.
    static func whatsNew(_ text: String) -> String {
        let whole = text.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = whole.components(separatedBy: "\n")
        var part = lines[...]
        if let start = lines.firstIndex(where: { $0.hasPrefix("## What's new in") }),
           let end = lines[(start + 1)...].firstIndex(where: { $0.hasPrefix("Every version:") }) {
            part = lines[(start + 1)..<end]
        }
        return part.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Only TrackpadTool's own pages are ever opened.
    static func safePage(_ address: String?) -> URL {
        guard let address = address, address.hasPrefix(allowedStart), !address.contains(".."),
              let url = URL(string: address) else { return latestPage }
        return url
    }
}

/// One line of "What's new", so bullets and headings can be drawn properly.
struct NoteLine: Equatable {
    enum Kind: Equatable { case text, heading, bullet, gap }
    var kind: Kind
    /// Still holds inline markdown, like **bold**.
    var text: String
    /// How deep a bullet is nested.
    var level = 0

    static func lines(_ notes: String) -> [NoteLine] {
        var out: [NoteLine] = []
        for raw in notes.components(separatedBy: "\n") {
            let spaces = raw.prefix { $0 == " " || $0 == "\t" }.count
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if let last = out.last, last.kind != .gap { out.append(NoteLine(kind: .gap, text: "")) }
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                out.append(NoteLine(kind: .bullet, text: String(line.dropFirst(2)), level: min(spaces / 2, 3)))
            } else if line.hasPrefix("#") {
                let title = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                out.append(NoteLine(kind: .heading, text: title))
            } else if let last = out.last, last.kind == .text || (last.kind == .bullet && spaces > 0) {
                // A wrapped line belongs to the one above.
                out[out.count - 1].text += " " + line
            } else {
                out.append(NoteLine(kind: .text, text: line))
            }
        }
        return out
    }

    /// The text with bold, italics and code; links are left as plain words.
    var styled: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var result = try? AttributedString(markdown: text, options: options) else { return AttributedString(text) }
        for run in result.runs where run.link != nil { result[run.range].link = nil }
        return result
    }
}

/// The update settings, kept in the standard app preferences (not in the
/// settings file, so "Restore the default setup" leaves them alone).
struct UpdatePreferences {
    let defaults: UserDefaults

    private let dailyKey = "updateCheckDaily"
    private let skippedKey = "updateSkippedVersion"
    private let answerKey = "updateLastAnswer"

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// On to start with.
    var daily: Bool {
        get { defaults.object(forKey: dailyKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: dailyKey) }
    }

    var skippedVersion: String? {
        get { defaults.string(forKey: skippedKey) }
        nonmutating set { defaults.set(newValue, forKey: skippedKey) }
    }

    /// When GitHub last answered.
    var lastAnswer: Date? {
        get { defaults.object(forKey: answerKey) as? Date }
        nonmutating set { defaults.set(newValue, forKey: answerKey) }
    }
}

/// Asks GitHub, one request at a time. Used on the main thread only. Never
/// writes to the log: without internet the daily check stays silent.
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker(
        preferences: UpdatePreferences(defaults: .standard),
        currentVersion: AppInfo.version
    )

    /// What's shown next to the "Check now" button.
    enum Status: Equatable {
        case idle, checking, newest, failed

        var text: String? {
            switch self {
            case .idle: return nil
            case .checking: return "Checking…"
            case .newest: return "You have the newest version"
            case .failed: return "Couldn't check right now"
            }
        }
    }

    typealias Fetch = (URLRequest, @escaping (Data?, URLResponse?, Error?) -> Void) -> Void

    static let timeLimit: TimeInterval = 15

    /// The request: nothing about you or your Mac goes with it.
    static var request: URLRequest {
        var r = URLRequest(url: URL(string: "https://api.github.com/repos/sherrysideburns/TrackpadTool/releases/latest")!,
                           cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeLimit)
        r.setValue("TrackpadTool", forHTTPHeaderField: "User-Agent")
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        // macOS would otherwise send the languages you use.
        r.setValue("en", forHTTPHeaderField: "Accept-Language")
        return r
    }

    /// A temporary session: no cookies, no cache.
    static var sessionConfiguration: URLSessionConfiguration {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.timeoutIntervalForRequest = timeLimit
        c.timeoutIntervalForResource = timeLimit
        return c
    }

    private static let download: Fetch = { request, done in
        let session = URLSession(configuration: sessionConfiguration)
        session.dataTask(with: request, completionHandler: done).resume()
        session.finishTasksAndInvalidate()
    }

    @Published private(set) var status = Status.idle
    /// The "Check for a new version once a day" switch.
    @Published var daily: Bool {
        didSet { preferences.daily = daily }
    }

    /// A version to show; the flag says whether the button asked for it.
    var onFound: ((AppRelease, _ byButton: Bool) -> Void)?

    let currentVersion: String
    private let preferences: UpdatePreferences
    private let fetch: Fetch
    private let now: () -> Date
    private let onMain: (@escaping () -> Void) -> Void
    private var running = false
    /// The button was pressed for the request that's running.
    private var buttonWaiting = false

    init(preferences: UpdatePreferences,
         currentVersion: String,
         fetch: @escaping Fetch = UpdateChecker.download,
         now: @escaping () -> Date = { Date() },
         onMain: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }) {
        self.preferences = preferences
        self.currentVersion = currentVersion
        self.fetch = fetch
        self.now = now
        self.onMain = onMain
        daily = preferences.daily
    }

    /// The daily check: asks only when it's due.
    func checkIfDue() {
        guard UpdateRules.isDue(daily: preferences.daily, lastAnswer: preferences.lastAnswer, now: now()) else { return }
        start()
    }

    /// "Check now": always asks, and shows a skipped version too.
    func checkNow() {
        buttonWaiting = true
        status = .checking
        start()
    }

    func skip(_ version: String) {
        preferences.skippedVersion = version
    }

    /// Forgets an old answer next to the button.
    func clearStatus() {
        if status != .checking && status != .idle { status = .idle }
    }

    private func start() {
        guard !running else { return }
        running = true
        // Held until the answer is in, so it's never dropped.
        fetch(Self.request) { data, response, error in
            self.onMain { self.finish(data: data, response: response, error: error) }
        }
    }

    private func finish(data: Data?, response: URLResponse?, error: Error?) {
        running = false
        let byButton = buttonWaiting
        buttonWaiting = false

        var release: AppRelease?
        // Any answer from GitHub counts as a check; no connection doesn't.
        if error == nil, let http = response as? HTTPURLResponse {
            preferences.lastAnswer = now()
            if http.statusCode == 200, let data = data { release = AppRelease.read(data) }
        }
        guard let found = release else {
            if byButton { status = .failed }
            return
        }
        // Switched off while the daily check was on its way: stay quiet.
        let wanted = byButton || preferences.daily
        if wanted && UpdateRules.shouldShow(found.version, current: currentVersion,
                                            skipped: preferences.skippedVersion, byButton: byButton) {
            status = .idle
            onFound?(found, byButton)
        } else if byButton {
            status = .newest
        }
    }
}
