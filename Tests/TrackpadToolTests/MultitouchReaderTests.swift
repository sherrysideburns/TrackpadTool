import Testing
@testable import TrackpadTool

/// A reader whose framework is the test's own lookup and whose log lines
/// are caught. The made-up function addresses are never called: these
/// tests stop before a device list is read.
private final class LogCatcher {
    var lines: [String] = []
}

private func reader(missing: Set<String>, pretend: MultitouchReader.Pretend = .none) -> (MultitouchReader, LogCatcher) {
    let catcher = LogCatcher()
    let fake = UnsafeMutableRawPointer(bitPattern: 0x1000)
    let reader = MultitouchReader(lookup: { name in
        // Only the needed functions "exist"; nothing optional, so nothing gets called.
        MultitouchReader.neededFunctions.contains(name) && !missing.contains(name) ? fake : nil
    }, pretend: pretend)
    reader.log = { _, line in catcher.lines.append(line) }
    return (reader, catcher)
}

@Suite struct MultitouchReaderTests {
    @Test func missingFunctionsAreNamed() {
        let names = MultitouchReader.missingFunctions { $0 == "MTDeviceStart" ? nil : UnsafeMutableRawPointer(bitPattern: 0x1000) }
        #expect(names == ["MTDeviceStart"])
        #expect(MultitouchReader.missingFunctions { _ in nil } == MultitouchReader.neededFunctions)
        #expect(MultitouchReader.missingFunctions { _ in UnsafeMutableRawPointer(bitPattern: 0x1000) }.isEmpty)
    }

    @Test func missingFunctionMeansUnsupportedNotNoTrackpad() {
        let (reader, log) = reader(missing: ["MTDeviceCreateList", "MTDeviceStart"])
        #expect(reader.start() == false)
        #expect(reader.trackpadState == .unsupported)
        #expect(reader.missing == ["MTDeviceCreateList", "MTDeviceStart"])
        #expect(log.lines.count == 1)
        let line = log.lines.first ?? ""
        #expect(line.contains(TrackpadWatch.macOSVersion))
        #expect(line.contains("MTDeviceCreateList") && line.contains("MTDeviceStart"))
        #expect(!line.contains("No trackpad"))
        // Retries, a pause and a resume: still only that one line.
        reader.start()
        reader.refreshDevicesIfNeeded(now: true)
        reader.stop()
        #expect(reader.trackpadState == .notNeeded)
        reader.start()
        reader.restart()
        #expect(reader.trackpadState == .unsupported)
        #expect(log.lines.count == 1)
    }

    @Test func pretendUnsupported() {
        let (reader, log) = reader(missing: [], pretend: .unsupported)
        reader.start()
        #expect(reader.trackpadState == .unsupported)
        #expect(log.lines.count == 1)
        #expect(log.lines.first?.contains("MTDeviceStart") == true)
    }

    @Test func pretendNoTrackpadSaysItOnce() {
        let (reader, log) = reader(missing: [], pretend: .noTrackpad)
        #expect(reader.trackpadState == .notNeeded)
        #expect(reader.start() == false)
        #expect(reader.trackpadState == .noTrackpad)
        #expect(log.lines.count == 1)
        #expect(log.lines.first?.contains("No trackpad found") == true)
        // The checks every 10 s, a menu opening, waking up: nothing more.
        for _ in 0..<6 { reader.refreshDevicesIfNeeded(now: true) }
        reader.restart()
        // Paused: no message; resumed while still missing: no new line.
        reader.stop()
        #expect(reader.trackpadState == .notNeeded)
        reader.start()
        #expect(reader.trackpadState == .noTrackpad)
        #expect(log.lines.count == 1)
    }

    @Test func nothingHappensWhileNotNeeded() {
        let (reader, log) = reader(missing: [], pretend: .noTrackpad)
        reader.refreshDevicesIfNeeded(now: true)
        reader.restart()
        reader.stop()
        #expect(reader.trackpadState == .notNeeded)
        #expect(log.lines.isEmpty)
    }
}
