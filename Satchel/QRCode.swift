import AppKit
import CoreImage
import SwiftUI
import SatchelCore

enum QRFrames {
    static var latest: [String: CGRect] = [:]
}

enum QRCodeImage {
    /// Renders one pixel per module, plus a quiet zone of 4 modules.
    static func make(_ text: String) -> NSImage? {
        guard !text.isEmpty, let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let code = filter.outputImage else { return nil }
        let bounds = code.extent.integral
        let quiet: CGFloat = 4
        let canvas = CGRect(
            x: bounds.minX - quiet,
            y: bounds.minY - quiet,
            width: bounds.width + quiet * 2,
            height: bounds.height + quiet * 2
        )
        let background = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: canvas)
        let composed = code.composited(over: background)
        guard let cg = CIContext().createCGImage(composed, from: canvas) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: canvas.width, height: canvas.height))
    }
}

struct QRCodeView: View {
    var image: NSImage
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.none)
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: CGFloat(QRLayout.previewMax), maxHeight: CGFloat(QRLayout.previewMax))
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Palette.card(scheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Palette.hairline(scheme, strong: false))
            )
            .frame(maxWidth: .infinity)
    }
}

struct QRFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

extension View {
    func qrMark(_ name: String) -> some View {
        background(GeometryReader { geo in
            Color.clear.preference(key: QRFrameKey.self, value: [name: geo.frame(in: .named("qr-tool"))])
        })
    }
}

struct QRShotDriver: View {
    let directory: String

    var body: some View {
        Color.clear
            .frame(width: 4, height: 4)
            .task { QRShotter.writeAll(directory: directory) }
    }
}

enum QRShotter {
    @MainActor
    static func writeAll(directory: String) {
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            fputs("Could not create QR shot directory: \(error)\n", stderr)
            exit(1)
        }
        let samples = [
            ("before", "https://en.wikipedia.org"),
            ("after", "https://en.wikpedia.org")
        ]
        let schemes: [(String, ColorScheme, NSAppearance.Name)] = [
            ("light", .light, .aqua),
            ("dark", .dark, .darkAqua)
        ]
        for (schemeName, scheme, appearance) in schemes {
            for (name, text) in samples {
                let url = folder.appendingPathComponent("qr-\(name)-\(schemeName).png")
                let view = QRTool(text: text)
                    .environmentObject(AppModel(persists: false))
                    .environment(\.colorScheme, scheme)
                    .environment(\.satchelSnapshot, true)
                    .frame(width: 980, height: 820)
                    .background(Color(nsColor: .windowBackgroundColor))
                do {
                    try render(view, appearance: appearance, to: url)
                } catch {
                    fputs("QR shot \(url.lastPathComponent) failed: \(error)\n", stderr)
                    exit(1)
                }
                guard let field = QRFrames.latest["field"],
                      let preview = QRFrames.latest["preview"],
                      let save = QRFrames.latest["save"],
                      let drop = QRFrames.latest["drop"] else {
                    fputs("QR shot \(url.lastPathComponent) did not report frames \(QRFrames.latest.keys)\n", stderr)
                    exit(1)
                }
                let boxes = [field, preview, save, drop]
                for index in boxes.indices {
                    for later in boxes.indices where later > index && boxes[index].intersects(boxes[later]) {
                        fputs("QR layout overlap \(url.lastPathComponent) \(boxes[index]) and \(boxes[later])\n", stderr)
                        exit(1)
                    }
                }
                fputs("qr shot \(url.lastPathComponent) frames ok\n", stderr)
            }
        }
        exit(0)
    }

    @MainActor
    private static func render<V: View>(_ view: V, appearance: NSAppearance.Name, to url: URL) throws {
        let size = NSSize(width: 980, height: 820)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = NSAppearance(named: appearance)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = true
        window.backgroundColor = .windowBackgroundColor
        window.contentView = host
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            window.close()
            throw ToolError(message: "Could not render \(url.lastPathComponent).")
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let encoded = rep.representation(using: .png, properties: [:]) else {
            window.close()
            throw ToolError(message: "Could not encode \(url.lastPathComponent).")
        }
        try encoded.write(to: url)
        window.close()
    }
}
