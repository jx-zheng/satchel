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
        XCTAssertTrue(CoverExit.shouldRelease(activeSince: start, escapeDownSince: nil, now: start.addingTimeInterval(180)))
        XCTAssertFalse(CoverExit.shouldRelease(activeSince: start, escapeDownSince: nil, now: start.addingTimeInterval(179)))
        XCTAssertTrue(CoverExit.shouldRelease(activeSince: start, escapeDownSince: start, now: start.addingTimeInterval(1.2)))
        XCTAssertFalse(CoverExit.shouldRelease(activeSince: start, escapeDownSince: start, now: start.addingTimeInterval(1.0)))
        XCTAssertFalse(CoverExit.shouldRelease(activeSince: start, escapeDownSince: nil, now: start.addingTimeInterval(1.2)))
        XCTAssertEqual(CoverLimits.modeLine(systemTap: true), CoverLimits.systemBlocked)
        XCTAssertEqual(CoverLimits.modeLine(systemTap: false), CoverLimits.typingOnly)
        XCTAssertTrue(CoverLimits.blockedAnyway.contains { $0.contains("Touch ID") && $0.contains("power") })
        XCTAssertTrue(CoverLimits.blockedAnyway.contains { $0.contains("Secure Input") })
        XCTAssertTrue(CoverLimits.blockedAnyway.contains { $0.contains("Globe") })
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

    func testPresentationDockSequencePersistsBeforeWriting() {
        let dock = FakeDock(settings: PresentationSettings(dockAutohide: false, dockAutohideDelay: 0.2, finderCreateDesktop: true))
        let store = FakePresentationStore()
        PresentationDriver.turnOn(dock: dock, store: store, presentationOptionsRaw: 0)
        XCTAssertEqual(store.log, ["save:true:false"])
        XCTAssertEqual(dock.log, ["autohide:true", "createDesktop:false"])
        XCTAssertEqual(store.session?.saved.dockAutohideDelay, 0.2)
        XCTAssertFalse(dock.log.contains { $0.contains("delay") })

        dock.log.removeAll()
        store.log.removeAll()
        PresentationDriver.turnOn(dock: dock, store: store, presentationOptionsRaw: 9)
        XCTAssertEqual(dock.log, [])
        XCTAssertEqual(store.session?.saved.dockAutohide, false)

        PresentationDriver.turnOff(dock: dock, store: store)
        XCTAssertEqual(store.log.last, "save:false:false")
        XCTAssertEqual(dock.log, ["autohide:false", "createDesktop:true"])
        XCTAssertFalse(store.session?.applied ?? true)
    }

    func testPresentationLeavesAutohideOnWhenItStartedOn() {
        let dock = FakeDock(settings: PresentationSettings(dockAutohide: true, dockAutohideDelay: nil, finderCreateDesktop: false))
        let store = FakePresentationStore()
        PresentationDriver.turnOn(dock: dock, store: store, presentationOptionsRaw: 0)
        XCTAssertEqual(dock.log, ["autohide:true"])
        PresentationDriver.turnOff(dock: dock, store: store)
        XCTAssertEqual(dock.log.filter { $0.hasPrefix("autohide") }.last, "autohide:true")
        XCTAssertEqual(dock.log.last, "createDesktop:false")
    }

    func testPresentationQuitAndCrashRecoveryMatchTurnOff() {
        let original = PresentationSettings(dockAutohide: false, dockAutohideDelay: nil, finderCreateDesktop: true)
        let on = PresentationSequence.turnOn(current: original, existing: nil, presentationOptionsRaw: 0)
        guard case .persist(let session) = on.first else {
            return XCTFail("missing snapshot")
        }
        let quit = PresentationSequence.turnOff(session: session)
        let crash = PresentationSequence.recover(session)
        XCTAssertEqual(quit, crash)
        XCTAssertEqual(quit.first, .persist(PresentationMode.turnOff(session)))
        if case .write(let changes) = quit.last {
            XCTAssertEqual(changes, [.autohide(false), .createDesktop(true)])
        } else {
            XCTFail("restore did not write the snapshot")
        }
        XCTAssertTrue(PresentationSequence.recover(PresentationMode.turnOff(session)).isEmpty)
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
        XCTAssertEqual(YTDLPUpdate.decide(installedVersion: nil, releaseTag: "2025.10.14"), .install)
        XCTAssertEqual(YTDLPUpdate.decide(installedVersion: "2025.10.14", releaseTag: "v2025.10.14"), .upToDate("2025.10.14"))
        XCTAssertEqual(YTDLPUpdate.decide(installedVersion: "2024.01.01", releaseTag: "2025.10.14"), .install)
    }
}

private final class FakeDock: DockSettingsAdapter {
    var settings: PresentationSettings
    var log: [String] = []

    init(settings: PresentationSettings) {
        self.settings = settings
    }

    func read() -> PresentationSettings { settings }

    func write(_ changes: [DockWrite]) {
        for change in changes {
            switch change {
            case .autohide(let value):
                log.append("autohide:\(value)")
                settings.dockAutohide = value
            case .createDesktop(let value):
                log.append("createDesktop:\(value)")
                settings.finderCreateDesktop = value
            }
        }
    }
}

private final class FakePresentationStore: PresentationStoring {
    var session: PresentationSession?
    var log: [String] = []

    func loadSession() -> PresentationSession? { session }

    func saveSession(_ session: PresentationSession) {
        self.session = session
        log.append("save:\(session.applied):\(session.saved.dockAutohide)")
    }
}
