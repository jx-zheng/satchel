import Foundation

public enum CoverEvent: Equatable, Sendable {
    case keyDown(Int)
    case keyUp(Int)
    case flagsChanged
    case systemDefined(subtype: Int, data1: Int64)
    case other
}

public enum CoverDecision: Equatable, Sendable {
    case block
    case pass
    case leave
}

public struct SystemKey: Equatable, Sendable {
    public var keyCode: Int
    public var isDown: Bool
    /// Subtype 8 is the keyboard aux cluster (brightness, volume, media, Mission Control).
    public var blocks: Bool
}

public struct CoverExit: Equatable, Sendable {
    public static let escapeKey: Int = 53
    public static let escapeHold: TimeInterval = 1.1
    public static let timeout: TimeInterval = 180

    public var escapeDownSince: Date?
    public var activeSince: Date

    public init(activeSince: Date) {
        self.escapeDownSince = nil
        self.activeSince = activeSince
    }

    public static func systemKey(subtype: Int, data1: Int64) -> SystemKey {
        let keyCode = Int((data1 & 0xFFFF0000) >> 16)
        let state = Int((data1 & 0xFF00) >> 8)
        return SystemKey(keyCode: keyCode, isDown: state == 0x0A, blocks: subtype == 8)
    }

    public static func timedOut(activeSince: Date, now: Date) -> Bool {
        now.timeIntervalSince(activeSince) >= timeout
    }

    /// True when the background timer should drop the event tap without waiting for the main thread.
    public static func shouldRelease(activeSince: Date, escapeDownSince: Date?, now: Date) -> Bool {
        if timedOut(activeSince: activeSince, now: now) { return true }
        guard let escapeDownSince else { return false }
        return now.timeIntervalSince(escapeDownSince) > escapeHold
    }

    public mutating func decide(_ event: CoverEvent, now: Date) -> CoverDecision {
        if Self.timedOut(activeSince: activeSince, now: now) { return .leave }
        switch event {
        case .keyDown(let code) where code == Self.escapeKey:
            if escapeDownSince == nil { escapeDownSince = now }
            if let since = escapeDownSince, now.timeIntervalSince(since) > Self.escapeHold {
                return .leave
            }
            return .block
        case .keyUp(let code) where code == Self.escapeKey:
            escapeDownSince = nil
            return .block
        case .keyDown, .keyUp, .flagsChanged:
            return .block
        case .systemDefined(let subtype, let data1):
            return Self.systemKey(subtype: subtype, data1: data1).blocks ? .block : .pass
        case .other:
            return .pass
        }
    }
}

public enum CoverLimits {
    public static let systemBlocked = "System keys blocked"
    public static let typingOnly = "Only typing keys blocked: grant Accessibility to block media and brightness keys"
    public static let blockedAnyway = [
        "Touch ID and the power button still work.",
        "Secure Input fields, such as password prompts, still take typing.",
        "The Fn or Globe key still works on some keyboards."
    ]

    public static func modeLine(systemTap: Bool) -> String {
        systemTap ? systemBlocked : typingOnly
    }
}

public struct PresentationSettings: Equatable, Codable, Sendable {
    public var dockAutohide: Bool
    public var dockAutohideDelay: Double?
    public var finderCreateDesktop: Bool

    public init(dockAutohide: Bool, dockAutohideDelay: Double?, finderCreateDesktop: Bool) {
        self.dockAutohide = dockAutohide
        self.dockAutohideDelay = dockAutohideDelay
        self.finderCreateDesktop = finderCreateDesktop
    }
}

public struct PresentationSession: Equatable, Codable, Sendable {
    public var applied: Bool
    public var saved: PresentationSettings
    /// `NSApplication.PresentationOptions` raw value from before the Dock was hidden.
    public var presentationOptionsRaw: UInt

    public init(applied: Bool, saved: PresentationSettings, presentationOptionsRaw: UInt) {
        self.applied = applied
        self.saved = saved
        self.presentationOptionsRaw = presentationOptionsRaw
    }
}

public enum DockWrite: Equatable, Sendable {
    case autohide(Bool)
    case createDesktop(Bool)
}

public enum PresentationAction: Equatable, Sendable {
    /// Persist the session before any Dock write.
    case persist(PresentationSession)
    case write([DockWrite])
}

public protocol DockSettingsAdapter: AnyObject {
    func read() -> PresentationSettings
    func write(_ changes: [DockWrite])
}

public protocol PresentationStoring: AnyObject {
    func loadSession() -> PresentationSession?
    func saveSession(_ session: PresentationSession)
}

public enum PresentationSequence {
    /// Snapshot first, then hide the Dock for every app by turning auto-hide on.
    public static func turnOn(current: PresentationSettings, existing: PresentationSession?, presentationOptionsRaw: UInt) -> [PresentationAction] {
        let session = PresentationMode.turnOn(current: current, existing: existing, presentationOptionsRaw: presentationOptionsRaw)
        if let existing, existing.applied {
            return [.persist(session)]
        }
        var changes: [DockWrite] = [.autohide(true)]
        if current.finderCreateDesktop {
            changes.append(.createDesktop(false))
        }
        return [.persist(session), .write(changes)]
    }

    /// Restore only the snapshotted Dock and desktop values.
    public static func turnOff(session: PresentationSession) -> [PresentationAction] {
        let finished = PresentationMode.turnOff(session)
        let changes: [DockWrite] = [
            .autohide(session.saved.dockAutohide),
            .createDesktop(session.saved.finderCreateDesktop)
        ]
        return [.persist(finished), .write(changes)]
    }

    public static func recover(_ session: PresentationSession?) -> [PresentationAction] {
        guard let session, PresentationMode.needsRecovery(session) else { return [] }
        return turnOff(session: session)
    }
}

public enum PresentationDriver {
    public static func turnOn(dock: DockSettingsAdapter, store: PresentationStoring, presentationOptionsRaw: UInt) {
        let actions = PresentationSequence.turnOn(
            current: dock.read(),
            existing: store.loadSession(),
            presentationOptionsRaw: presentationOptionsRaw
        )
        apply(actions, dock: dock, store: store)
    }

    public static func turnOff(dock: DockSettingsAdapter, store: PresentationStoring) {
        guard let session = store.loadSession(), session.applied else { return }
        apply(PresentationSequence.turnOff(session: session), dock: dock, store: store)
    }

    public static func recover(dock: DockSettingsAdapter, store: PresentationStoring) {
        apply(PresentationSequence.recover(store.loadSession()), dock: dock, store: store)
    }

    private static func apply(_ actions: [PresentationAction], dock: DockSettingsAdapter, store: PresentationStoring) {
        for action in actions {
            switch action {
            case .persist(let session):
                store.saveSession(session)
            case .write(let changes):
                dock.write(changes)
            }
        }
    }
}

public enum PresentationMode {
    /// Saves the Dock and desktop values, then the app turns auto-hide on system-wide.
    public static func turnOn(current: PresentationSettings, existing: PresentationSession?, presentationOptionsRaw: UInt) -> PresentationSession {
        if let existing, existing.applied { return existing }
        return PresentationSession(applied: true, saved: current, presentationOptionsRaw: presentationOptionsRaw)
    }

    public static func turnOff(_ session: PresentationSession) -> PresentationSession {
        PresentationSession(applied: false, saved: session.saved, presentationOptionsRaw: session.presentationOptionsRaw)
    }

    public static func needsRecovery(_ session: PresentationSession?) -> Bool {
        session?.applied == true
    }

    public static func restore(_ session: PresentationSession) -> PresentationSettings {
        session.saved
    }
}

public enum YTDLPChoice: String, Codable, Equatable, Sendable {
    case satchel
    case system
}

public struct YTDLPLocation: Equatable, Sendable {
    public var bundled: String?
    public var system: String?
    public var choice: YTDLPChoice

    public init(bundled: String?, system: String?, choice: YTDLPChoice) {
        self.bundled = bundled
        self.system = system
        self.choice = choice
    }
}

public enum YTDLPPaths {
    public static func binary(applicationSupport: String) -> String {
        let root = applicationSupport.hasSuffix("/") ? String(applicationSupport.dropLast()) : applicationSupport
        return root + "/Satchel/bin/yt-dlp"
    }
}

public enum YTDLPResolver {
    public static func selectedPath(_ location: YTDLPLocation) -> String? {
        switch location.choice {
        case .satchel:
            return location.bundled ?? location.system
        case .system:
            return location.system ?? location.bundled
        }
    }
}

public enum YTDLPInstallDecision: Equatable, Sendable {
    case install
    case rejectAndDelete
}

public enum YTDLPUpdate: Equatable, Sendable {
    case install
    case upToDate(String)

    public static func decide(installedVersion: String?, releaseTag: String) -> YTDLPUpdate {
        let tag = normalize(releaseTag)
        guard !tag.isEmpty else { return .install }
        guard let installedVersion else { return .install }
        let installed = normalize(installedVersion)
        guard !installed.isEmpty else { return .install }
        if installed == tag { return .upToDate(installed) }
        return .install
    }

    public static func normalize(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > 1, text.first == "v" || text.first == "V", text.dropFirst().first?.isNumber == true {
            text.removeFirst()
        }
        return text
    }
}

public enum YTDLPSums {
    public static func sha256(file: String, listing: String) -> String? {
        for line in listing.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 2 else { continue }
            var name = String(parts[1])
            if name.hasPrefix("*") { name.removeFirst() }
            guard name == file else { continue }
            let hash = String(parts[0])
            guard hash.count == 64, hash.allSatisfy(\.isHexDigit) else { return nil }
            return hash.lowercased()
        }
        return nil
    }

    public static func decide(expected: String?, actual: String) -> YTDLPInstallDecision {
        guard let expected else { return .rejectAndDelete }
        let left = expected.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let right = actual.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard left.count == 64, left == right else { return .rejectAndDelete }
        return .install
    }
}
