import AppKit
import Foundation
import SatchelCore

enum PresentationController {
    static let offMessage = "Hides desktop icons and the Dock on this Mac, including while another app is in front, and keeps the Mac awake. Dock auto-hide returns to the value it had before."
    static let onMessage = "Desktop icons are hidden. The Dock is hidden on this Mac, including while another app is in front. Turn this off, or quit Satchel, to restore both."
    private static let defaultsKey = "satchel.presentation.session"
    private static let dock = SystemDockAdapter()
    private static let store = DefaultsPresentationStore()

    static func recoverIfNeeded() {
        guard PresentationMode.needsRecovery(store.loadSession()) else { return }
        turnOff()
    }

    static func turnOn() {
        let raw = onMain { NSApp.presentationOptions.rawValue }
        PresentationDriver.turnOn(dock: dock, store: store, presentationOptionsRaw: raw)
        onMain {
            guard let session = store.loadSession(), session.applied else { return }
            var options = NSApplication.PresentationOptions(rawValue: session.presentationOptionsRaw)
            options.insert(.hideDock)
            NSApp.presentationOptions = options
        }
    }

    static func turnOff() {
        guard let session = store.loadSession(), session.applied else { return }
        let raw = session.presentationOptionsRaw
        PresentationDriver.turnOff(dock: dock, store: store)
        onMain {
            NSApp.presentationOptions = NSApplication.PresentationOptions(rawValue: raw)
        }
    }

    static func verifyRoundTrip() throws {
        let before = dock.read().dockAutohide
        turnOn()
        let during = readBool("com.apple.dock", "autohide", missing: false)
        turnOff()
        let after = readBool("com.apple.dock", "autohide", missing: false)
        if !during {
            throw ToolError(message: "Dock auto-hide stayed off")
        }
        if after != before {
            throw ToolError(message: "Dock auto-hide did not return to the saved value")
        }
    }

    static func probeLine() -> String {
        let before = dock.read().dockAutohide
        turnOn()
        let during = readBool("com.apple.dock", "autohide", missing: false)
        turnOff()
        let after = readBool("com.apple.dock", "autohide", missing: false)
        return """
        autohide before \(before ? 1 : 0)
        autohide during \(during ? 1 : 0)
        autohide after \(after ? 1 : 0)
        """
    }

    private static func onMain<T>(_ body: () -> T) -> T {
        if Thread.isMainThread {
            return body()
        }
        return DispatchQueue.main.sync(execute: body)
    }

    fileprivate static func readSettings() -> PresentationSettings {
        PresentationSettings(
            dockAutohide: readBool("com.apple.dock", "autohide", missing: false),
            dockAutohideDelay: readDouble("com.apple.dock", "autohide-delay"),
            finderCreateDesktop: readBool("com.apple.finder", "CreateDesktop", missing: true)
        )
    }

    fileprivate static func readBool(_ domain: String, _ key: String, missing: Bool) -> Bool {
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

    fileprivate static func pushAutohide(_ value: Bool) {
        let flag = value ? "true" : "false"
        let script = "tell application \"System Events\" to set autohide of dock preferences to \(flag)"
        let told = Commands.run("/usr/bin/osascript", ["-e", script], timeout: 3)
        if told.status == 0 { return }
        _ = Commands.run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide", "-bool", flag])
        _ = Commands.run("/usr/bin/killall", ["Dock"])
    }

    fileprivate static func pushDesktop(_ shown: Bool) {
        _ = Commands.run("/usr/bin/defaults", ["write", "com.apple.finder", "CreateDesktop", "-bool", shown ? "true" : "false"])
        _ = Commands.run("/usr/bin/killall", ["Finder"])
    }
}

private final class SystemDockAdapter: DockSettingsAdapter {
    func read() -> PresentationSettings { PresentationController.readSettings() }

    func write(_ changes: [DockWrite]) {
        for change in changes {
            switch change {
            case .autohide(let value):
                PresentationController.pushAutohide(value)
            case .createDesktop(let shown):
                PresentationController.pushDesktop(shown)
            }
        }
    }
}

private final class DefaultsPresentationStore: PresentationStoring {
    private let key = "satchel.presentation.session"

    func loadSession() -> PresentationSession? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PresentationSession.self, from: data)
    }

    func saveSession(_ session: PresentationSession) {
        if let data = try? JSONEncoder().encode(session) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
