import Foundation

public struct QRPayload: Equatable, Sendable {
    public var text: String
    public var bytes: Data

    public init(_ text: String) {
        self.text = text
        self.bytes = Data(text.utf8)
    }
}

/// Holds the QR payload for the current text. Typing waits out a short
/// debounce. Submit, paste, and an empty field update immediately.
@MainActor
public final class QRPreviewModel {
    public private(set) var text: String
    public private(set) var payload: QRPayload?
    public var debounceNanoseconds: UInt64 = 200_000_000
    public var onPublish: (@MainActor (QRPayload?) -> Void)?
    private var task: Task<Void, Never>?

    public init(text: String = "https://") {
        self.text = text
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            payload = nil
        } else {
            payload = QRPayload(text)
        }
    }

    public func update(_ text: String, immediate: Bool) {
        task?.cancel()
        task = nil
        self.text = text
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            publish(nil)
            return
        }
        if immediate {
            publish(QRPayload(text))
            return
        }
        let snapshot = text
        task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: debounceNanoseconds)
            guard !Task.isCancelled else { return }
            publish(QRPayload(snapshot))
        }
    }

    private func publish(_ value: QRPayload?) {
        payload = value
        onPublish?(value)
    }
}

public struct QRFrame: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public func intersects(_ other: QRFrame) -> Bool {
        x < other.x + other.width
            && other.x < x + width
            && y < other.y + other.height
            && other.y < y + height
    }
}

public enum QRExport {
    /// Smallest integer scale that makes `moduleCount` pixels at least `minimumPixels` wide.
    public static func factor(moduleCountIncludingQuietZone: Int, minimumPixels: Int = 512) -> Int {
        let side = max(1, moduleCountIncludingQuietZone)
        return max(1, (minimumPixels + side - 1) / side)
    }
}

public enum QRLayout {
    public static let spacing = 16.0
    public static let previewMax = 280.0
    public static let fieldHeight = 28.0
    public static let buttonHeight = 32.0
    public static let dropHeight = 168.0

    public static func frames(contentWidth: Double) -> (field: QRFrame, preview: QRFrame, button: QRFrame, drop: QRFrame) {
        let side = min(previewMax, max(0, contentWidth))
        var y = 0.0
        let field = QRFrame(x: 0, y: y, width: contentWidth, height: fieldHeight)
        y += fieldHeight + spacing
        let preview = QRFrame(x: (contentWidth - side) / 2, y: y, width: side, height: side)
        y += side + spacing
        let buttonWidth = min(140.0, contentWidth)
        let button = QRFrame(x: (contentWidth - buttonWidth) / 2, y: y, width: buttonWidth, height: buttonHeight)
        y += buttonHeight + spacing
        let drop = QRFrame(x: 0, y: y, width: contentWidth, height: dropHeight)
        return (field, preview, button, drop)
    }

    public static func isSeparated(_ frames: (field: QRFrame, preview: QRFrame, button: QRFrame, drop: QRFrame)) -> Bool {
        let parts = [frames.field, frames.preview, frames.button, frames.drop]
        for index in parts.indices {
            for later in parts.indices where later > index {
                if parts[index].intersects(parts[later]) { return false }
            }
        }
        return true
    }
}
