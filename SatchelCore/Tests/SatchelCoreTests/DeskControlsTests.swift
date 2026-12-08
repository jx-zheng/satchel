import XCTest
@testable import SatchelCore

final class DeskControlsTests: XCTestCase {
    func testEscapeChordAndTimeout() {
        let start = Date(timeIntervalSince1970: 1_000)
        var exit = CoverExit(activeSince: start)
        XCTAssertEqual(exit.decide(.keyDown(53), now: start.addingTimeInterval(0.2)), .block)
        XCTAssertEqual(exit.decide(.keyDown(53), now: start.addingTimeInterval(1.4)), .leave)
        exit = CoverExit(activeSince: start)
        XCTAssertEqual(exit.decide(.keyUp(53), now: start.addingTimeInterval(0.4)), .block)
        XCTAssertNil(exit.escapeDownSince)
        XCTAssertEqual(exit.decide(.keyDown(12), now: start), .block)
        XCTAssertEqual(exit.decide(.flagsChanged, now: start), .block)
        XCTAssertTrue(CoverExit.timedOut(activeSince: start, now: start.addingTimeInterval(180)))
        XCTAssertFalse(CoverExit.timedOut(activeSince: start, now: start.addingTimeInterval(179)))
    }

    func testSystemDefinedSubtype8IsBlockedAndSubtype7IsNot() {
        let brightness = CoverExit.systemKey(subtype: 8, data1: (Int64(144) << 16) | (0x0A << 8))
        XCTAssertEqual(brightness.keyCode, 144)
        XCTAssertTrue(brightness.isDown)
        XCTAssertTrue(brightness.blocks)
        let released = CoverExit.systemKey(subtype: 8, data1: (Int64(144) << 16) | (0x0B << 8))
        XCTAssertFalse(released.isDown)
        var exit = CoverExit(activeSince: Date(timeIntervalSince1970: 10))
        XCTAssertEqual(exit.decide(.systemDefined(subtype: 8, data1: Int64(144) << 16), now: Date(timeIntervalSince1970: 11)), .block)
        XCTAssertEqual(exit.decide(.systemDefined(subtype: 7, data1: Int64(1) << 16), now: Date(timeIntervalSince1970: 11)), .pass)
        XCTAssertEqual(exit.decide(.systemDefined(subtype: 1, data1: 0), now: Date(timeIntervalSince1970: 11)), .pass)
        XCTAssertEqual(exit.decide(.other, now: Date(timeIntervalSince1970: 11)), .pass)
    }

    func testPresentationRestoresTheSavedDockSetting() {
        let original = PresentationSettings(dockAutohide: true, dockAutohideDelay: nil, finderCreateDesktop: true)
        let on = PresentationMode.turnOn(current: original, existing: nil, presentationOptionsRaw: 0)
        XCTAssertTrue(on.applied)
        XCTAssertEqual(on.saved.dockAutohide, true)
        let again = PresentationMode.turnOn(current: PresentationSettings(dockAutohide: false, dockAutohideDelay: 0, finderCreateDesktop: false), existing: on, presentationOptionsRaw: 4)
        XCTAssertEqual(again, on)
        let off = PresentationMode.turnOff(on)
        XCTAssertFalse(off.applied)
        XCTAssertEqual(PresentationMode.restore(off).dockAutohide, true)
        XCTAssertNil(PresentationMode.restore(off).dockAutohideDelay)
        XCTAssertTrue(PresentationMode.needsRecovery(on))
        XCTAssertFalse(PresentationMode.needsRecovery(off))
        XCTAssertTrue(PresentationMode.needsRecovery(on))
    }

    func testYTDLPChecksumChoiceAndPath() {
        let listing = """
        abcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcd  yt-dlp_macos
        0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef *yt-dlp.exe
        """
        XCTAssertEqual(
            YTDLPSums.sha256(file: "yt-dlp_macos", listing: listing),
            "abcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcdefabcd"
        )
        XCTAssertEqual(YTDLPSums.decide(expected: YTDLPSums.sha256(file: "yt-dlp_macos", listing: listing), actual: "ABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCDEFABCD"), .install)
        XCTAssertEqual(YTDLPSums.decide(expected: "aa", actual: "aa"), .rejectAndDelete)
        XCTAssertEqual(YTDLPSums.decide(expected: nil, actual: "abc"), .rejectAndDelete)
        XCTAssertEqual(
            YTDLPPaths.binary(applicationSupport: "/Users/me/Library/Application Support"),
            "/Users/me/Library/Application Support/Satchel/bin/yt-dlp"
        )
        let system = YTDLPLocation(bundled: "/tmp/Satchel/bin/yt-dlp", system: "/opt/homebrew/bin/yt-dlp", choice: .system)
        XCTAssertEqual(YTDLPResolver.selectedPath(system), "/opt/homebrew/bin/yt-dlp")
        let satchel = YTDLPLocation(bundled: "/tmp/Satchel/bin/yt-dlp", system: "/usr/local/bin/yt-dlp", choice: .satchel)
        XCTAssertEqual(YTDLPResolver.selectedPath(satchel), "/tmp/Satchel/bin/yt-dlp")
        let fallback = YTDLPLocation(bundled: nil, system: "/usr/local/bin/yt-dlp", choice: .satchel)
        XCTAssertEqual(YTDLPResolver.selectedPath(fallback), "/usr/local/bin/yt-dlp")
    }
}
