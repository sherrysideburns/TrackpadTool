import Foundation
import Testing
@testable import TrackpadTool

/// Made-up names and home folder, so the tests don't depend on this Mac.
@Suite struct ReportScrubTests {
    let home = "/Users/sam"
    let names = ["Sam Jansen", "sam", "Studio Mac", "Studio-Mac"]

    func scrub(_ text: String) -> String {
        ProblemReport.scrub(text, home: home, names: names)
    }

    // MARK: Home folder and names

    @Test func homeFolderAloneBecomesTilde() {
        #expect(scrub("/Users/sam") == "~")
        #expect(scrub("home is /Users/sam, ok") == "home is ~, ok")
        #expect(scrub("It is in /Users/sam.") == "It is in ~.")
        #expect(scrub("'/Users/sam'") == "'~'")
        #expect(scrub("/Users/sam/") == "~/")
        #expect(scrub("a plain ~ stays, ~/ too") == "a plain ~ stays, ~/ too")
    }

    @Test func namesAreRemoved() {
        #expect(scrub("Sam Jansen on Studio-Mac (SAM)") == "[removed] on [removed] ([removed])")
    }

    // MARK: Folders

    @Test(arguments: [
        ("/Users/sam/Documents/Client X", "~/[folder]"),
        ("~/Documents/Client X", "~/[folder]"),
        ("open ~/Desktop: failed", "open ~/[folder]: failed"),
        ("file:///Users/sam/Library/Application%20Support/x.json", "~/[folder]"),
    ])
    func foldersInsideHome(input: String, expected: String) {
        #expect(scrub(input) == expected)
    }

    @Test(arguments: [
        ("/Users/anna/Desktop/photo.png", "/Users/[user]"),
        ("/Users/anna", "/Users/[user]"),
        ("/Users/Shared/Client/a.txt", "/Users/[user]"),
        ("/Users/samantha/Secret", "/Users/[user]"),
        ("file:///Users/anna/Desktop/a.png", "/Users/[user]"),
        ("saw /Users/anna/Desktop, then quit", "saw /Users/[user], then quit"),
    ])
    func otherUsers(input: String, expected: String) {
        #expect(scrub(input) == expected)
    }

    @Test(arguments: [
        ("/Volumes/Backup Disk/Client Files/plan.pdf", "[folder]"),
        ("see /Volumes/Anna's Disk/Bob's files/x", "see [folder]"),
        ("/Volumes/Disk/Files (old)/Client/x.pdf", "[folder]"),
        ("(in /Volumes/Disk/Secret) after", "(in [folder]) after"),
        ("'/Volumes/Anna's Disk/a, b/x' failed", "'[folder]' failed"),
        ("\"/Volumes/Foo, Inc/x\" failed", "\"[folder]\" failed"),
        ("“/Volumes/Foo; Inc/x” failed", "“[folder]” failed"),
        ("path=/private/var/folders/ab/T/x.txt; code 2", "path=[folder]; code 2"),
        ("file:///Volumes/Backup%20Disk/plan.pdf", "[folder]"),
        ("file:///secret", "[folder]"),
        ("/Applications/Safari.app", "[folder]"),
        ("/tmp is full", "[folder]"),
        ("the /etc.", "the [folder]"),
        ("/Clients/Acme/plan.pdf", "[folder]"),
        ("//server/share/plan.pdf", "[folder]"),
        ("Couldn’t read /Volumes/Disk/a b: no such file", "Couldn’t read [folder]: no such file"),
        ("/Volumes/a/b\nnext line", "[folder]\nnext line"),
        ("/System/Volumes/Data/Users/sam/x", "[folder]"),
    ])
    func foldersOutsideHome(input: String, expected: String) {
        #expect(scrub(input) == expected)
    }

    @Test func realLookingLogLine() {
        let line = "2026-12-29 10:00:00 ERROR Code=260 UserInfo={NSFilePath=/Users/sam/Library/Application Support/TrackpadTool/settings.json, NSURL=file:///Volumes/Client%20Disk/x}"
        #expect(scrub(line) == "2026-12-29 10:00:00 ERROR Code=260 UserInfo={NSFilePath=~/[folder], NSURL=[folder]}")
    }

    @Test func cleaningTwiceChangesNothing() {
        let once = scrub("~/a/b, /Users/anna/c: /Volumes/d/e \"/opt/f\" a@b.nl")
        #expect(scrub(once) == once)
    }

    // MARK: Email addresses

    @Test(arguments: [
        ("mail me at jan.de-vries+test@example.co.uk", "mail me at [email]"),
        ("mail me at sam@example.com", "mail me at [email]"),
        ("jan.sam+x@sam.example.com.", "[email]."),
        ("<o'brien@example.org>", "<[email]>"),
        ("'jan@example.nl'", "'[email]'"),
        ("mailto:jörg@müller.de", "mailto:[email]"),
        ("https://example.com/?u=jan@example.com", "https://example.com/?u=[email]"),
    ])
    func emailAddresses(input: String, expected: String) {
        #expect(scrub(input) == expected)
    }

    @Test(arguments: [
        "me@home", "2 fingers @ 5 pm", "a@b.c",
        "and/or", "swipe left / right", "left / right / up", "3/4 of the time",
        "https://github.com/sherrysideburns/TrackpadTool", "http://example.com/Users/anna/x",
        "(and)/or", "type /help",
    ])
    func ordinaryTextStays(text: String) {
        #expect(scrub(text) == text)
    }

    // MARK: Settings, title and email

    @Test func foldersInTheSettingsPart() throws {
        let settings = [
            "app": "/Applications/Safari.app",
            "own": "/Users/sam/Apps/My Tool.app",
            "disk": "/Volumes/Client Disk/Secret \"A\", Inc/Tool.app",
        ]
        let data = try ProblemReport.encoder.encode(settings)
        let json = try #require(String(data: data, encoding: .utf8))
        let out = scrub(json)
        #expect(out.contains("\"app\" : \"[folder]\","))
        #expect(out.contains("\"own\" : \"~/[folder]\""))
        #expect(out.contains("\"disk\" : \"[folder]"))
        for word in ["Safari", "My Tool", "Client", "Secret", "Inc", "Tool.app"] {
            #expect(!out.contains(word), "\(word) got through")
        }
    }

    // These two use this Mac's own names, so they only type made-up things.
    @Test func issueTitleIsCleanedBeforeItIsCut() {
        let typed = String(repeating: "x ", count: 36) + "jan@example.com\nsecond line"
        let title = ProblemReport.issueTitle(description: typed)
        #expect(title.count <= 80)
        #expect(!title.contains("@"))
        #expect(!title.contains("second"))
        #expect(ProblemReport.issueTitle(description: "").hasPrefix("Problem report ("))
    }

    @Test func emailMessageIsCleaned() {
        #expect(ProblemReport.mailText(description: " write jan@example.com \n") == "write [email]")
        #expect(ProblemReport.mailText(description: "in /Volumes/Disk/x") == "in [folder]")
        #expect(ProblemReport.mailText(description: "  ") == "The report is attached.")
    }
}
