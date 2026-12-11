import AppKit
import CoreGraphics
import Foundation
import PDFKit
import ScreenCaptureKit
import SwiftUI
import WebKit
import Translation

struct SkipSignal: Error {
    var reason: String
}

enum BundleFixture {
    static func copy(name: String, ext: String, to folder: URL) throws -> URL {
        let source = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: name, withExtension: ext)
        guard let source else { throw ToolError(message: "missing bundled \(name).\(ext)") }
        let dest = folder.appendingPathComponent("\(name).\(ext)")
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        try FileManager.default.copyItem(at: source, to: dest)
        return dest
    }
}

enum ColorSample {
    static func hex(image: CGImage, x: Int, y: Int) -> String {
        guard let pixels = bitmap(image) else { return "" }
        guard x >= 0, y >= 0, x < pixels.width, y < pixels.height else { return "" }
        let offset = (y * pixels.width + x) * 4
        return String(format: "#%02X%02X%02X", pixels.bytes[offset], pixels.bytes[offset + 1], pixels.bytes[offset + 2])
    }

    static func contains(image: CGImage, red: UInt8, green: UInt8, blue: UInt8) -> Bool {
        guard let pixels = bitmap(image) else { return false }
        for y in stride(from: 0, to: pixels.height, by: 4) {
            for x in stride(from: 0, to: pixels.width, by: 4) {
                let offset = (y * pixels.width + x) * 4
                let samples = [pixels.bytes[offset], pixels.bytes[offset + 1], pixels.bytes[offset + 2]]
                if abs(Int(samples[0]) - Int(red)) < 48,
                   abs(Int(samples[1]) - Int(green)) < 48,
                   abs(Int(samples[2]) - Int(blue)) < 48 {
                    return true
                }
            }
        }
        return false
    }

    private static func bitmap(_ image: CGImage) -> (width: Int, height: Int, bytes: [UInt8])? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: info
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (width, height, bytes)
    }

    static func swatch(color: (UInt8, UInt8, UInt8), to url: URL) throws {
        let width = 64
        let height = 64
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw ToolError(message: "could not draw a color swatch") }
        context.setFillColor(CGColor(red: CGFloat(color.0) / 255, green: CGFloat(color.1) / 255, blue: CGFloat(color.2) / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { throw ToolError(message: "could not draw a color swatch") }
        try ImageFiles.write(image, to: url, type: .png, quality: nil)
    }
}

enum DefaultsLab {
    static let domain = "com.kevinzheng.satchel.selftest"

    static func roundTrip() throws {
        let write = Commands.run("/usr/bin/defaults", ["write", domain, "probe", "-bool", "true"])
        if write.status != 0 { throw ToolError(message: write.output.isEmpty ? "defaults write failed" : write.output) }
        let read = Commands.run("/usr/bin/defaults", ["read", domain, "probe"])
        if !read.output.contains("1") { throw ToolError(message: "defaults did not keep the probe value") }
        let speed = Commands.run("/usr/bin/defaults", ["write", domain, "pointer-speed", "-float", "1.25"])
        if speed.status != 0 { throw ToolError(message: speed.output.isEmpty ? "defaults float write failed" : speed.output) }
        let speedRead = Commands.run("/usr/bin/defaults", ["read", domain, "pointer-speed"])
        if !speedRead.output.contains("1.25") { throw ToolError(message: "defaults did not keep the pointer speed") }
        _ = Commands.run("/usr/bin/defaults", ["delete", domain])
    }
}

enum AppLab {
    static func dummyApp(in folder: URL) throws -> URL {
        let app = folder.appendingPathComponent("SatchelProbe.app", isDirectory: true)
        let macos = app.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macos, withIntermediateDirectories: true)
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>CFBundleIdentifier</key><string>com.kevinzheng.satchel.probe</string>
        <key>CFBundleName</key><string>Satchel Probe</string>
        <key>CFBundleExecutable</key><string>probe</string>
        <key>CFBundlePackageType</key><string>APPL</string>
        </dict></plist>
        """
        try plist.write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true, encoding: .utf8)
        let executable = macos.appendingPathComponent("probe")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        return app
    }

    static func trash(_ url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    static func clearQuarantine(_ url: URL) throws {
        let stamp = Commands.run("/usr/bin/xattr", ["-w", "com.apple.quarantine", "0083;00000000;Satchel;selftest", url.path])
        if stamp.status != 0 { throw ToolError(message: stamp.output.isEmpty ? "could not set a quarantine flag" : stamp.output) }
        let cleared = Commands.run("/usr/bin/xattr", ["-d", "com.apple.quarantine", url.path])
        if cleared.status != 0 { throw ToolError(message: cleared.output.isEmpty ? "could not clear quarantine" : cleared.output) }
    }
}

enum SpeechFixture {
    static func say(_ text: String, to url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        process.arguments = ["-o", url.path, text]
        try process.run()
        let deadline = Date().addingTimeInterval(12)
        while process.isRunning {
            if Date() > deadline {
                process.terminate()
                kill(process.processIdentifier, SIGKILL)
                throw SkipSignal(reason: "speech synthesis timed out")
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        guard process.terminationStatus == 0, FileManager.default.fileExists(atPath: url.path) else {
            throw SkipSignal(reason: "speech synthesis is unavailable")
        }
    }
}

enum ScreenGrab {
    static func capture(to folder: URL) async throws -> URL {
        let image = try await Task.detached(priority: .userInitiated) { () async throws -> CGImage in
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first else { throw ToolError(message: "No display.") }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = display.width
            config.height = display.height
            config.showsCursor = false
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        }.value
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("screenshot-\(Int(Date().timeIntervalSince1970)).png")
        try ImageFiles.write(image, to: url, type: .png, quality: nil)
        return url
    }
}

enum PhotoPDF {
    static func write(to url: URL, pages: Int, width: Int = 1400, height: Int = 900) throws {
        let document = PDFDocument()
        for index in 0..<pages {
            let image = try page(index: index, width: width, height: height)
            let size = NSSize(width: CGFloat(image.width), height: CGFloat(image.height))
            if let pdfPage = PDFPage(image: NSImage(cgImage: image, size: size)) {
                document.insert(pdfPage, at: document.pageCount)
            }
        }
        guard document.pageCount > 0, document.write(to: url) else {
            throw ToolError(message: "Could not write the photo PDF.")
        }
    }

    private static func page(index: Int, width: Int, height: Int) throws -> CGImage {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw ToolError(message: "could not draw a photo page") }
        var pixel = [UInt8](repeating: 255, count: width * 4)
        for x in 0..<width {
            let wave = UInt8((x * 17 + index * 40) % 220)
            pixel[x * 4] = wave
            pixel[x * 4 + 1] = UInt8((x * 9 + index * 13) % 200)
            pixel[x * 4 + 2] = UInt8(80 + (index * 20) % 140)
            pixel[x * 4 + 3] = 255
        }
        if let data = context.data {
            let rowBytes = context.bytesPerRow
            let base = data.bindMemory(to: UInt8.self, capacity: rowBytes * height)
            for y in 0..<height {
                pixel.withUnsafeBytes { raw in
                    base.advanced(by: y * rowBytes).update(from: raw.bindMemory(to: UInt8.self).baseAddress!, count: width * 4)
                }
            }
        }
        let line = "Satchel page \(index + 1)" as NSString
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        line.draw(at: NSPoint(x: 48, y: 48), withAttributes: [
            .font: NSFont.systemFont(ofSize: 42, weight: .bold),
            .foregroundColor: NSColor.white
        ])
        NSGraphicsContext.restoreGraphicsState()
        guard let image = context.makeImage() else { throw ToolError(message: "could not finish a photo page") }
        return image
    }
}

@MainActor
enum TranslateProbe {
    static func tryPhrase() async throws -> String {
        let availability = LanguageAvailability()
        let status = await availability.status(from: Locale.Language(identifier: "en"), to: Locale.Language(identifier: "es"))
        switch status {
        case .installed:
            break
        case .unsupported:
            throw SkipSignal(reason: "translation between English and Spanish is not supported")
        case .supported:
            throw SkipSignal(reason: "no translation model is installed")
        @unknown default:
            throw SkipSignal(reason: "no translation model is installed")
        }
        return try await withCheckedThrowingContinuation { continuation in
            let host = ProbeHost { continuation.resume(with: $0) }
            host.show()
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
                host.finish(.failure(SkipSignal(reason: "translation did not finish")))
            }
        }
    }
}

private final class ProbeHost: NSObject {
    let done: (Result<String, Error>) -> Void
    var window: NSWindow?
    var finished = false

    init(done: @escaping (Result<String, Error>) -> Void) {
        self.done = done
    }

    func show() {
        let view = TranslateProbeView { [weak self] result in
            self?.finish(result)
        }
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 20, height: 20), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        self.window = window
    }

    func finish(_ result: Result<String, Error>) {
        guard !finished else { return }
        finished = true
        window?.close()
        done(result)
    }
}

private struct TranslateProbeView: View {
    var done: (Result<String, Error>) -> Void
    @State private var configuration: TranslationSession.Configuration?

    var body: some View {
        Color.clear
            .task {
                configuration = TranslationSession.Configuration(
                    source: Locale.Language(identifier: "en"),
                    target: Locale.Language(identifier: "es")
                )
            }
            .translationTask(configuration) { session in
                do {
                    let response = try await session.translate("Hello")
                    done(.success(response.targetText))
                } catch {
                    done(.failure(error))
                }
            }
    }
}

@MainActor
final class WebPDFSession: NSObject, WKNavigationDelegate {
    static let shared = WebPDFSession()
    private var webView: WKWebView?
    private var window: NSWindow?
    private var navigationWait: CheckedContinuation<Void, Error>?
    private var loadGeneration = 0
    private var warmed = false

    func prewarm() async {
        guard !warmed else { return }
        _ = ensureView()
        do {
            try await load("<html><head><meta charset=\"utf-8\"></head><body></body></html>")
            warmed = true
        } catch {
            warmed = webView != nil
        }
    }

    func render(html: String) async throws -> Data {
        _ = ensureView()
        try await load(html)
        return try await pdfData()
    }

    private func ensureView() -> WKWebView {
        if let webView { return webView }
        let configuration = WKWebViewConfiguration()
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 1200), configuration: configuration)
        view.navigationDelegate = self
        let window = NSWindow(
            contentRect: NSRect(x: -10000, y: -10000, width: 900, height: 700),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.ignoresMouseEvents = true
        window.alphaValue = 0
        window.collectionBehavior = [.ignoresCycle, .transient, .stationary]
        window.contentView = view
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        // Ordered in so WKWebView can paint, but off-screen and fully transparent.
        window.orderFrontRegardless()
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        self.window = window
        self.webView = view
        return view
    }

    private func load(_ html: String) async throws {
        loadGeneration += 1
        let generation = loadGeneration
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            navigationWait = continuation
            webView?.loadHTMLString(html, baseURL: URL(string: "about:blank"))
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                guard generation == self.loadGeneration, let wait = self.navigationWait else { return }
                self.navigationWait = nil
                wait.resume(throwing: ToolError(message: "the local page did not load"))
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let wait = navigationWait else { return }
        navigationWait = nil
        wait.resume(returning: ())
    }

    private func pdfData() async throws -> Data {
        guard let webView else { throw ToolError(message: "the local page did not load") }
        return try await withCheckedThrowingContinuation { continuation in
            webView.createPDF(configuration: WKPDFConfiguration()) { result in
                continuation.resume(with: result)
            }
        }
    }
}

enum WebProbe {
    static func pdf(html: String, in folder: URL) async throws -> URL {
        let data = try await WebPDFSession.shared.render(html: html)
        guard data.count > 100 else { throw ToolError(message: "the web page PDF was empty") }
        let output = folder.appendingPathComponent("page.pdf")
        if FileManager.default.fileExists(atPath: output.path) {
            try FileManager.default.removeItem(at: output)
        }
        try data.write(to: output)
        return output
    }
}
