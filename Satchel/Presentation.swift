import AppKit
import Foundation
import SatchelCore

enum PresentationController {
    static let offMessage = "Hides desktop icons and the Dock while this is on, and keeps the Mac awake. Dock auto-hide is restored to the value it had before."
    static let onMessage = "Desktop icons are hidden. The Dock is hidden for this app session. Turn this off, or quit Satchel, to restore both."
    private static let defaultsKey = "satchel.presentation.session"

    static func recoverIfNeeded() {
        guard PresentationMode.needsRecovery(load()) else { return }
        turnOff()
    }

    static func turnOn() {
        let current = readSettings()
        let existing = load()
        let session = PresentationMode.turnOn(
            current: current,
            existing: existing,
            presentationOptionsRaw: NSApp.presentationOptions.rawValue
        )
        store(session)
        var options = NSApplication.PresentationOptions(rawValue: session.presentationOptionsRaw)
        options.insert(.hideDock)
        NSApp.presentationOptions = options
        if current.finderCreateDesktop {
            writeFinderDesktop(false)
            _ = Commands.run("/usr/bin/killall", ["Finder"])
        }
    }

    static func turnOff() {
        guard let session = load(), session.applied else { return }
        let finished = PresentationMode.turnOff(session)
        NSApp.presentationOptions = NSApplication.PresentationOptions(rawValue: finished.presentationOptionsRaw)
        let saved = PresentationMode.restore(finished)
        writeDock(saved)
        if readSettings().finderCreateDesktop != saved.finderCreateDesktop {
            writeFinderDesktop(saved.finderCreateDesktop)
            _ = Commands.run("/usr/bin/killall", ["Finder"])
        }
        store(finished)
    }

    private static func readSettings() -> PresentationSettings {
        PresentationSettings(
            dockAutohide: readBool("com.apple.dock", "autohide", missing: false),
            dockAutohideDelay: readDouble("com.apple.dock", "autohide-delay"),
            finderCreateDesktop: readBool("com.apple.finder", "CreateDesktop", missing: true)
        )
    }

    private static func readBool(_ domain: String, _ key: String, missing: Bool) -> Bool {
        let result = Commands.run("/usr/bin/defaults", ["read", domain, key])
        if result.status != 0 { return missing }
        let text = result.output.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text == "1" || text == "true" { return true }
        if text == "0" || text == "false" { return false }
        return missing
    }

    private static func readDouble(_ domain: String, _ key: String) -> Double? {
        let result = Commands.run("/usr/bin/defaults", ["read", domain, key])
        if result.status != 0 { return nil }
        return Double(result.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func writeDock(_ saved: PresentationSettings) {
        let flag = saved.dockAutohide ? "true" : "false"
        var lines = ["tell application \"System Events\" to tell dock preferences", "set autohide to \(flag)"]
        if let delay = saved.dockAutohideDelay {
            lines.append("set autohide delay to \(delay)")
        }
        lines.append("end tell")
        let told = Commands.run("/usr/bin/osascript", ["-e", lines.joined(separator: "\n")])
        if told.status == 0 { return }
        _ = Commands.run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", flag])
        if let delay = saved.dockAutohideDelay {
            _ = Commands.run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide-delay", "-float", String(delay)])
        }
        // The plist can already say autohide is on while the Dock process still shows.
        // Restart it only when System Events could not update the running Dock.
        _ = Commands.run("/usr/bin/killall", ["Dock"])
    }

    private static func writeFinderDesktop(_ shown: Bool) {
        _ = Commands.run("/usr/bin/defaults", ["write", "com.apple.finder", "CreateDesktop", "-bool", shown ? "true" : "false"])
    }

    private static func load() -> PresentationSession? {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(PresentationSession.self, from: data)
    }

    private static func store(_ session: PresentationSession) {
        if let data = try? JSONEncoder().encode(session) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}
