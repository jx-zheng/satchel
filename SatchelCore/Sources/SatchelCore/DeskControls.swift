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

public enum PresentationMode {
    /// Hides the Dock with a process presentation option, not by rewriting auto-hide.
    /// The saved auto-hide value is what turn-off writes back.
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
