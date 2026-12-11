import AppKit
import CoreImage
import SwiftUI
import Vision
import SatchelCore

enum QRFrames {
    static let needed = ["field", "preview", "save", "drop"]
    static var latest: [String: CGRect] = [:]
    static var onReady: (() -> Void)?

    static func note(_ frames: [String: CGRect]) {
        latest = frames
        guard needed.allSatisfy({ frames[$0] != nil }) else { return }
        let fire = onReady
        onReady = nil
        fire?()
    }
}

struct QRPicture {
    var image: NSImage
    var sidePoints: CGFloat
    var pixelsPerModule: Int
    var cgImage: CGImage
}

enum QRCodeImage {
    static let quietModules: CGFloat = 4
    private static let context = CIContext()

    /// One pixel per module, plus a 4-module white quiet zone.
    static func moduleBitmap(_ text: String) -> CGImage? {
        guard !text.isEmpty, let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let code = filter.outputImage else { return nil }
        let bounds = code.extent.integral
        let canvas = CGRect(
            x: bounds.minX - quietModules,
            y: bounds.minY - quietModules,
            width: bounds.width + quietModules * 2,
            height: bounds.height + quietModules * 2
        )
        let background = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: canvas)
        let composed = code.composited(over: background)
        return context.createCGImage(composed, from: canvas)
    }

    static func nearestNeighbor(_ image: CGImage, factor: Int) -> CGImage? {
        let scale = max(1, factor)
        let width = image.width * scale
        let height = image.height * scale
        guard let drawing = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        drawing.interpolationQuality = .none
        drawing.setShouldAntialias(false)
        drawing.setAllowsAntialiasing(false)
        drawing.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return drawing.makeImage()
    }

    /// Integer upscale so the saved file is at least 512 px on a side.
    static func exportImage(_ text: String) -> CGImage? {
        guard let modules = moduleBitmap(text) else { return nil }
        let factor = QRExport.factor(moduleCountIncludingQuietZone: modules.width)
        return nearestNeighbor(modules, factor: factor)
    }

    /// Scales so each module is an integer number of device pixels inside `maxPoints`.
    static func picture(text: String, maxPoints: CGFloat, screenScale: CGFloat) -> QRPicture? {
        guard let modules = moduleBitmap(text) else { return nil }
        let scale = max(screenScale, 1)
        let maxPixels = max(CGFloat(modules.width), floor(maxPoints * scale))
        let pixelsPerModule = max(1, Int(maxPixels / CGFloat(modules.width)))
        guard let scaled = nearestNeighbor(modules, factor: pixelsPerModule) else { return nil }
        let points = CGFloat(scaled.width) / scale
        let image = NSImage(cgImage: scaled, size: NSSize(width: points, height: points))
        return QRPicture(image: image, sidePoints: points, pixelsPerModule: pixelsPerModule, cgImage: scaled)
    }

    static func edgeIsHard(_ image: CGImage) -> Bool {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return false }
        let width = image.width
        let height = image.height
        guard width > 4, height > 4 else { return false }
        let row = image.bytesPerRow
        let bits = image.bitsPerPixel / 8
        guard bits >= 3 else { return false }
        let y = height / 2
        func luma(_ x: Int) -> Int {
            let offset = y * row + x * bits
            return (Int(bytes[offset]) + Int(bytes[offset + 1]) + Int(bytes[offset + 2])) / 3
        }
        for x in 1..<width {
            let previous = luma(x - 1)
            let current = luma(x)
            if previous >= 250 && current <= 8 { return true }
            if previous >= 250 && current < 250 && current > 8 { return false }
        }
        return false
    }
}

struct QRCodeView: View {
    var picture: QRPicture
    var accessibilityText: String

    var body: some View {
        Image(nsImage: picture.image)
            .interpolation(.none)
            .antialiased(false)
            .frame(width: picture.sidePoints, height: picture.sidePoints)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white)
                    .shadow(color: Color.black.opacity(0.16), radius: 8, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            )
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("QR code for \(accessibilityText)")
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
            .task { await QRShotter.writeAll(directory: directory) }
    }
}

enum QRShotter {
    @MainActor
    static func writeAll(directory: String) async {
        CrashTrace.install()
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            fputs("Could not create QR shot directory: \(error)\n", stderr)
            exit(1)
        }
        let wikipedia = "https://en.wikipedia.org"
        guard let saved = QRCodeImage.exportImage(wikipedia) else {
            fputs("could not export the wikipedia QR\n", stderr)
            exit(1)
        }
        let savedURL = folder.appendingPathComponent("wikipedia-saved.png")
        do {
            try ImageFiles.write(saved, to: savedURL, type: .png, quality: nil)
        } catch {
            fputs("could not write wikipedia-saved.png: \(error)\n", stderr)
            exit(1)
        }
        guard saved.width >= 512, saved.height >= 512, saved.width == saved.height else {
            fputs("saved wikipedia png is \(saved.width)x\(saved.height)\n", stderr)
            exit(1)
        }
        guard let modules = QRCodeImage.moduleBitmap(wikipedia), saved.width % modules.width == 0 else {
            fputs("saved wikipedia png is not an integer module scale\n", stderr)
            exit(1)
        }
        guard QRCodeImage.edgeIsHard(saved) else {
            fputs("saved wikipedia png has a soft module edge\n", stderr)
            exit(1)
        }
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: saved, options: [:])
        do {
            try handler.perform([request])
        } catch {
            fputs("could not decode the saved QR: \(error)\n", stderr)
            exit(1)
        }
        let decoded = (request.results ?? []).compactMap(\.payloadStringValue)
        guard decoded.contains(wikipedia) else {
            fputs("saved QR decoded \(decoded) instead of \(wikipedia)\n", stderr)
            exit(1)
        }
        fputs("saved wikipedia png \(saved.width)x\(saved.height)\n", stderr)

        guard let crisp = QRCodeImage.picture(text: wikipedia, maxPoints: CGFloat(QRLayout.previewMax), screenScale: 2),
              QRCodeImage.edgeIsHard(crisp.cgImage) else {
            fputs("2x QR preview has a soft module edge\n", stderr)
            exit(1)
        }
        let crispURL = folder.appendingPathComponent("qr-modules-2x.png")
        do {
            try ImageFiles.write(crisp.cgImage, to: crispURL, type: .png, quality: nil)
        } catch {
            fputs("could not write the 2x module capture: \(error)\n", stderr)
            exit(1)
        }
        fputs("2x preview \(crisp.cgImage.width) px, \(crisp.pixelsPerModule) px per module\n", stderr)

        let qrSamples = [
            ("before", wikipedia),
            ("after", "https://en.wikpedia.org")
        ]
        let wifiSamples = [
            ("before", "WIFI:T:WPA;S:Home;P:secret;;"),
            ("after", "WIFI:T:WPA;S:Cafe;P:other;;")
        ]
        let schemes: [(String, ColorScheme, NSAppearance.Name)] = [
            ("light", .light, .aqua),
            ("dark", .dark, .darkAqua)
        ]
        for (schemeName, scheme, appearance) in schemes {
            for (name, text) in qrSamples {
                let url = folder.appendingPathComponent("qr-\(name)-\(schemeName).png")
                QRFrames.latest = [:]
                let view = QRTool(text: text)
                    .environmentObject(AppModel(persists: false))
                    .environment(\.colorScheme, scheme)
                    .environment(\.satchelSnapshot, true)
                    .frame(width: 980, height: 820)
                    .background(Color(nsColor: .windowBackgroundColor))
                do {
                    try await render(view, appearance: appearance, to: url, waitForQRFrames: true)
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
                        fputs("QR layout overlap \(url.lastPathComponent)\n", stderr)
                        exit(1)
                    }
                }
                fputs("qr shot \(url.lastPathComponent) frames ok\n", stderr)
            }
            for (name, text) in wifiSamples {
                let url = folder.appendingPathComponent("wifi-\(name)-\(schemeName).png")
                let network = name == "before" ? "Home" : "Cafe"
                let password = name == "before" ? "secret" : "other"
                let view = ToolPage(tool: ToolRegistry.definition(.wifiPassword)) {
                    WiFiCodeSample(detail: "Network: \(network)\nPassword: \(password)", code: text)
                }
                .environmentObject(AppModel(persists: false))
                .environment(\.colorScheme, scheme)
                .frame(width: 980, height: 820)
                .background(Color(nsColor: .windowBackgroundColor))
                do {
                    try await render(view, appearance: appearance, to: url, waitForQRFrames: false)
                } catch {
                    fputs("Wi-Fi shot \(url.lastPathComponent) failed: \(error)\n", stderr)
                    exit(1)
                }
                fputs("wifi shot \(url.lastPathComponent)\n", stderr)
            }
            let keyboardPage = folder.appendingPathComponent("clean-keyboard-page-\(schemeName).png")
            let keyboardView = CleanKeyboardTool(systemTap: false)
                .environmentObject(AppModel(persists: false))
                .environment(\.colorScheme, scheme)
                .frame(width: 980, height: 820)
                .background(Color(nsColor: .windowBackgroundColor))
            do {
                try await render(keyboardView, appearance: appearance, to: keyboardPage, waitForQRFrames: false)
            } catch {
                fputs("Keyboard page shot failed: \(error)\n", stderr)
                exit(1)
            }
            let keyboard = folder.appendingPathComponent("clean-keyboard-active-\(schemeName).png")
            do {
                try KeyboardCover.shared.writeSnapshot(to: keyboard, size: NSSize(width: 800, height: 500), appearance: appearance)
            } catch {
                fputs("Keyboard shot failed: \(error)\n", stderr)
                exit(1)
            }
            let presentation = folder.appendingPathComponent("presentation-on-\(schemeName).png")
            let presentationView = PresentationPreview(on: true)
                .environmentObject(AppModel(persists: false))
                .environment(\.colorScheme, scheme)
                .frame(width: 980, height: 820)
                .background(Color(nsColor: .windowBackgroundColor))
            do {
                try await render(presentationView, appearance: appearance, to: presentation, waitForQRFrames: false)
            } catch {
                fputs("Presentation shot failed: \(error)\n", stderr)
                exit(1)
            }
            let ytdlpStates: [(String, YTDLPSectionState)] = [
                ("missing", .notInstalled),
                ("downloading", .downloading(fraction: 0.45)),
                ("installed", .installed(version: "2025.10.14")),
                ("uptodate", .installed(version: "2025.10.14", upToDate: true)),
                ("system", .systemDetected(path: "/opt/homebrew/bin/yt-dlp"))
            ]
            for (name, status) in ytdlpStates {
                let url = folder.appendingPathComponent("ytdlp-\(name)-\(schemeName).png")
                let view = DownloadVideoTool(preview: status)
                    .environmentObject(AppModel(persists: false))
                    .environment(\.colorScheme, scheme)
                    .environment(\.satchelSnapshot, true)
                    .frame(width: 980, height: 820)
                    .background(Color(nsColor: .windowBackgroundColor))
                do {
                    try await render(view, appearance: appearance, to: url, waitForQRFrames: false)
                } catch {
                    fputs("yt-dlp shot failed: \(error)\n", stderr)
                    exit(1)
                }
            }
        }
        exit(0)
    }

    @MainActor
    private static func render<V: View>(_ view: V, appearance: NSAppearance.Name, to url: URL, waitForQRFrames: Bool, size: NSSize = NSSize(width: 980, height: 820)) async throws {
        fputs("render \(url.lastPathComponent)\n", stderr)
        let named = NSAppearance(named: appearance)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        host.appearance = named
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = true
        window.appearance = named
        let previousAppearance = NSAppearance.current
        NSAppearance.current = named
        let background = NSColor.windowBackgroundColor
        NSAppearance.current = previousAppearance
        window.backgroundColor = background
        host.wantsLayer = true
        host.layer?.backgroundColor = background.cgColor
        window.contentView = host
        let gate = FrameGate()
        if waitForQRFrames {
            QRFrames.latest = [:]
            QRFrames.onReady = { gate.succeed() }
        }
        window.orderFrontRegardless()
        if waitForQRFrames {
            do {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    gate.store(continuation)
                    QRFrames.note(QRFrames.latest)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                        gate.fail(ToolError(message: "The QR image was not published in time."))
                    }
                }
            } catch {
                QRFrames.onReady = nil
                release(window, host)
                throw error
            }
            QRFrames.onReady = nil
        } else {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
        }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            release(window, host)
            throw ToolError(message: "Could not render \(url.lastPathComponent).")
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let encoded = rep.representation(using: .png, properties: [:]) else {
            release(window, host)
            throw ToolError(message: "Could not encode \(url.lastPathComponent).")
        }
        try encoded.write(to: url)
        release(window, host)
    }

    /// The shot windows stay alive until the process exits. Tearing a hosting view down while
    /// SwiftUI still has updates queued for it is the crash class this avoids.
    private static var retained: [AnyObject] = []

    private static func release(_ window: NSWindow, _ host: NSView) {
        QRFrames.onReady = nil
        window.orderOut(nil)
        retained.append(window)
        retained.append(host)
    }
}

private final class FrameGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var finished = false

    func store(_ continuation: CheckedContinuation<Void, Error>) {
        lock.lock()
        if finished {
            lock.unlock()
            DispatchQueue.main.async {
                continuation.resume()
            }
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func succeed() {
        finish(.success(()))
    }

    func fail(_ error: Error) {
        finish(.failure(error))
    }

    private func finish(_ result: Result<Void, Error>) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        guard let continuation else { return }
        DispatchQueue.main.async {
            continuation.resume(with: result)
        }
    }
}

/// Prints the stack to stderr when a QR shot run crashes, so CI logs show where.
/// Only `--qr-shots` installs it.
private var crashFrames = [UnsafeMutableRawPointer?](repeating: nil, count: 128)

private let crashHandler: @convention(c) (Int32) -> Void = { signalNumber in
    let banner: StaticString = "\nSATCHEL CRASH STACK\n"
    _ = write(2, banner.utf8Start, banner.utf8CodeUnitCount)
    let count = backtrace(&crashFrames, 128)
    backtrace_symbols_fd(&crashFrames, count, 2)
    signal(signalNumber, SIG_DFL)
    raise(signalNumber)
}

enum CrashTrace {
    static func install() {
        let size = 128 * 1024
        var altStack = stack_t(ss_sp: malloc(size), ss_size: size, ss_flags: 0)
        sigaltstack(&altStack, nil)
        var action = sigaction()
        action.__sigaction_u.__sa_handler = crashHandler
        action.sa_flags = SA_ONSTACK
        sigemptyset(&action.sa_mask)
        for number in [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT] {
            sigaction(number, &action, nil)
        }
    }
}
