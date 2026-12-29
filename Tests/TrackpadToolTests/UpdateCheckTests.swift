import Foundation
import Testing
@testable import TrackpadTool

/// Own preferences and a stand-in for GitHub, so no test goes online or
/// touches the real app's settings.
private final class FakeGitHub {
    let suite = "TrackpadToolTests.update.\(UUID().uuidString)"
    let defaults: UserDefaults
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    var requests: [URLRequest] = []
    private var waiting: [(Data?, URLResponse?, Error?) -> Void] = []
    var shown: [(release: AppRelease, byButton: Bool)] = []

    init() { defaults = UserDefaults(suiteName: suite)! }
    deinit { defaults.removePersistentDomain(forName: suite) }

    var preferences: UpdatePreferences { UpdatePreferences(defaults: defaults) }

    /// A new checker on the same preferences is what a restart looks like.
    func start(version: String = "0.4.0") -> UpdateChecker {
        let checker = UpdateChecker(
            preferences: preferences,
            currentVersion: version,
            fetch: { [unowned self] request, done in
                requests.append(request)
                waiting.append(done)
            },
            now: { [unowned self] in now },
            onMain: { $0() }
        )
        checker.onFound = { [unowned self] release, byButton in shown.append((release, byButton)) }
        return checker
    }

    func answer(_ tag: String = "v0.5.0", status: Int = 200, body: String? = nil) {
        let json = body ?? """
        {"tag_name":"\(tag)","body":"- **New**","html_url":"https://github.com/sherrysideburns/TrackpadTool/releases/tag/\(tag)"}
        """
        let response = HTTPURLResponse(url: AppRelease.latestPage, statusCode: status, httpVersion: nil, headerFields: nil)
        waiting.removeFirst()(Data(json.utf8), response, nil)
    }

    func fail(_ code: URLError.Code = .notConnectedToInternet) {
        waiting.removeFirst()(nil, nil, URLError(code))
    }

    func later(hours: Double) { now += hours * 3600 }
}

@Suite struct UpdateRulesTests {
    @Test func versionsCompareAsNumbers() {
        #expect(UpdateRules.isNewer("0.10.0", than: "0.9.0"))
        #expect(UpdateRules.isNewer("v0.4.1", than: "0.4.0"))
        #expect(UpdateRules.isNewer("1.0", than: "0.9.9"))
        #expect(!UpdateRules.isNewer("v0.4.0", than: "0.4.0"))
        #expect(!UpdateRules.isNewer("0.4", than: "0.4.0"))
        #expect(!UpdateRules.isNewer("0.3.9", than: "0.4.0"))
    }

    @Test func unreadableVersionsAreNeverNewer() {
        for odd in ["", "v", "nightly", "1..0", "1.0-beta", "+1.0"] {
            #expect(!UpdateRules.isNewer(odd, than: "0.4.0"), "\(odd)")
        }
        #expect(!UpdateRules.isNewer("9.0.0", than: "dev"))
    }

    @Test func dueAfterADayOrWhenTheSavedTimeIsInTheFuture() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(UpdateRules.isDue(daily: true, lastAnswer: nil, now: now))
        #expect(!UpdateRules.isDue(daily: true, lastAnswer: now - 23 * 3600, now: now))
        #expect(UpdateRules.isDue(daily: true, lastAnswer: now - 24 * 3600, now: now))
        #expect(UpdateRules.isDue(daily: true, lastAnswer: now + 60, now: now))
        #expect(!UpdateRules.isDue(daily: false, lastAnswer: nil, now: now))
    }

    @Test func readsTagWhatsNewAndPage() {
        let body = "## Install\\r\\n\\r\\nSteps\\r\\n\\r\\n## What's new in 0.5.0\\r\\n\\r\\n- **One:** a\\r\\n- Two\\r\\n\\r\\nEvery version: [CHANGELOG.md](x)"
        let json = """
        {"tag_name":"v0.5.0","body":"\(body)","html_url":"https://github.com/sherrysideburns/TrackpadTool/releases/tag/v0.5.0"}
        """
        let release = AppRelease.read(Data(json.utf8))
        #expect(release?.version == "0.5.0")
        #expect(release?.notes == "- **One:** a\n- Two")
        #expect(release?.page.absoluteString == "https://github.com/sherrysideburns/TrackpadTool/releases/tag/v0.5.0")
    }

    @Test func withoutThatPartTheWholeTextIsUsed() {
        #expect(AppRelease.whatsNew("Just a fix.\n") == "Just a fix.")
        #expect(AppRelease.whatsNew("## What's new in 1\nNo end line") == "## What's new in 1\nNo end line")
        #expect(AppRelease.read(Data(#"{"tag_name":"v1.0.0","body":null}"#.utf8))?.notes == "")
    }

    @Test func unusableAnswersGiveNothing() {
        for json in ["", "<html>", "{}", #"{"tag_name":"latest"}"#,
                     #"{"tag_name":"v9.0.0","draft":true}"#, #"{"tag_name":"v9.0.0","prerelease":true}"#] {
            #expect(AppRelease.read(Data(json.utf8)) == nil, "\(json)")
        }
    }

    @Test func onlyTrackpadToolPagesAreOpened() {
        for address in [nil, "https://example.com/", "http://github.com/sherrysideburns/TrackpadTool/releases",
                        "https://github.com/sherrysideburns/TrackpadToolEvil/x",
                        "https://github.com/sherrysideburns/TrackpadTool/../../other/repo", "file:///Applications"] {
            #expect(AppRelease.safePage(address) == AppRelease.latestPage, "\(address ?? "nil")")
        }
    }

    @Test func notesKeepBulletsHeadingsAndBold() {
        let lines = NoteLine.lines("### Fixes\n\n- **Bold** one\n  wrapped\n  - nested\nPlain [link](https://example.com)")
        #expect(lines.map(\.kind) == [.heading, .gap, .bullet, .bullet, .text])
        #expect(lines[2].text == "**Bold** one wrapped")
        #expect(lines[3].level == 1)
        #expect(String(lines[2].styled.characters) == "Bold one wrapped")
        #expect(lines[4].styled.runs.allSatisfy { $0.link == nil })
    }

    @Test func requestIsPlain() {
        let request = UpdateChecker.request
        #expect(request.url?.absoluteString == "https://api.github.com/repos/sherrysideburns/TrackpadTool/releases/latest")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "TrackpadTool")
        #expect(request.value(forHTTPHeaderField: "Accept-Language") == "en")
        #expect(request.timeoutInterval == 15)
        let session = UpdateChecker.sessionConfiguration
        #expect(session.urlCache == nil)
        #expect(session.httpCookieStorage == nil)
    }
}

@Suite struct UpdateCheckerTests {
    @Test func asksAtMostOnceADayAlsoAfterARestart() {
        let github = FakeGitHub()
        github.start().checkIfDue()
        #expect(github.requests.count == 1)
        github.answer()
        github.later(hours: 23)
        let restarted = github.start()
        restarted.checkIfDue()
        #expect(github.requests.count == 1)
        github.later(hours: 1)
        restarted.checkIfDue()
        #expect(github.requests.count == 2)
    }

    @Test func noConnectionIsSilentAndTriedAgain() {
        for code in [URLError.Code.notConnectedToInternet, .timedOut] {
            let github = FakeGitHub()
            let checker = github.start()
            checker.checkIfDue()
            github.fail(code)
            #expect(checker.status == .idle)
            #expect(github.shown.isEmpty)
            #expect(github.preferences.lastAnswer == nil)
            github.later(hours: 1)
            checker.checkIfDue()
            #expect(github.requests.count == 2)
        }
    }

    @Test func anyAnswerCountsButBadOnesAreIgnored() {
        for (status, body) in [(403, "{}"), (404, "{}"), (200, "<html>")] {
            let github = FakeGitHub()
            let checker = github.start()
            checker.checkIfDue()
            github.answer(status: status, body: body)
            #expect(checker.status == .idle)
            #expect(github.shown.isEmpty)
            #expect(github.preferences.lastAnswer == github.now)
            checker.checkNow()
            github.answer(status: status, body: body)
            #expect(checker.status == .failed)
        }
    }

    @Test func buttonSaysNewestOrCouldNotCheck() {
        let github = FakeGitHub()
        let checker = github.start()
        for tag in ["v0.4.0", "v0.3.0"] {
            checker.checkNow()
            #expect(checker.status == .checking)
            github.answer(tag)
            #expect(checker.status == .newest)
        }
        checker.checkNow()
        github.fail()
        #expect(checker.status.text == "Couldn't check right now")
        #expect(github.shown.isEmpty)
    }

    @Test func sameOrOlderVersionShowsNoWindow() {
        for tag in ["v0.4.0", "v0.3.0"] {
            let github = FakeGitHub()
            github.start().checkIfDue()
            github.answer(tag)
            #expect(github.preferences.lastAnswer == github.now)
            #expect(github.shown.isEmpty)
        }
    }

    @Test func skippedVersionStaysAwayUntilTheNextOne() {
        let github = FakeGitHub()
        let checker = github.start()
        checker.checkIfDue()
        github.answer("v0.5.0")
        #expect(github.shown.count == 1)
        checker.skip("0.5.0")

        github.later(hours: 24)
        let restarted = github.start()
        restarted.checkIfDue()
        github.answer("v0.5.0")
        #expect(github.shown.count == 1)

        restarted.checkNow()
        github.answer("v0.5.0")
        #expect(github.shown.count == 2)
        #expect(github.shown.last?.byButton == true)

        github.later(hours: 24)
        restarted.checkIfDue()
        github.answer("v0.6.0")
        #expect(github.shown.last?.release.version == "0.6.0")
    }

    @Test func notSkippedComesBackAtTheNextDailyCheck() {
        let github = FakeGitHub()
        let checker = github.start()
        checker.checkIfDue()
        github.answer()
        github.later(hours: 24)
        checker.checkIfDue()
        github.answer()
        #expect(github.shown.count == 2)
    }

    @Test func switchedOffNeverAsksByItselfButTheButtonWorks() {
        let github = FakeGitHub()
        #expect(github.start().daily)
        github.start().daily = false
        let restarted = github.start()
        #expect(!restarted.daily)
        restarted.checkIfDue()
        #expect(github.requests.isEmpty)
        restarted.checkNow()
        github.answer()
        #expect(github.shown.count == 1)
    }

    @Test func switchedOffWhileAskingShowsNothing() {
        let github = FakeGitHub()
        let checker = github.start()
        checker.checkIfDue()
        checker.daily = false
        github.answer()
        #expect(github.shown.isEmpty)
    }

    @Test func oneRequestAtATimeAndItsResultGoesToTheButton() {
        let github = FakeGitHub()
        let checker = github.start()
        checker.checkIfDue()
        checker.checkNow()
        checker.checkIfDue()
        #expect(github.requests.count == 1)
        #expect(checker.status == .checking)
        github.answer("v0.4.0")
        #expect(checker.status == .newest)
    }
}
