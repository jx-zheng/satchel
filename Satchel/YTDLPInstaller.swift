import CryptoKit
import Foundation
import SatchelCore

struct YTDLPTransfer: Equatable, Sendable {
    var fraction: Double?
    var note: String
}

enum YTDLPInstallOutcome: Equatable {
    case installed(String)
    case upToDate(String)
}

enum YTDLPInstaller {
    private static let choiceKey = "satchel.ytdlp.choice"

    static func savedChoice() -> YTDLPChoice {
        guard let raw = UserDefaults.standard.string(forKey: choiceKey),
              let choice = YTDLPChoice(rawValue: raw) else { return .satchel }
        return choice
    }

    static func remember(_ choice: YTDLPChoice) {
        UserDefaults.standard.set(choice.rawValue, forKey: choiceKey)
    }

    static func applicationSupport() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
    }

    static func bundledURL() -> URL {
        URL(fileURLWithPath: YTDLPPaths.binary(applicationSupport: applicationSupport().path))
    }

    static func systemBinary() -> String? {
        let candidates = ["/opt/homebrew/bin/yt-dlp", "/usr/local/bin/yt-dlp", "/usr/bin/yt-dlp"]
        if let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return found
        }
        let which = Commands.run("/usr/bin/which", ["yt-dlp"])
        let path = which.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard which.status == 0, path.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: path) else { return nil }
        if path == bundledURL().path { return nil }
        return path
    }

    static func location() -> YTDLPLocation {
        let bundled = bundledURL()
        let bundledPath = FileManager.default.isExecutableFile(atPath: bundled.path) ? bundled.path : nil
        return YTDLPLocation(bundled: bundledPath, system: systemBinary(), choice: savedChoice())
    }

    static func version(of path: String) -> String? {
        let result = Commands.run(path, ["--version"])
        let text = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.status == 0, !text.isEmpty else { return nil }
        return text.split(whereSeparator: \.isNewline).first.map(String.init)
    }

    static func installOrUpdate(progress: @escaping @Sendable (YTDLPTransfer) -> Void) async throws -> YTDLPInstallOutcome {
        progress(YTDLPTransfer(fraction: nil, note: "Checking the latest release."))
        let release = try await latestRelease()
        let installed = await Task.detached(priority: .utility) {
            version(of: bundledURL().path)
        }.value
        if case .upToDate(let version) = YTDLPUpdate.decide(installedVersion: installed, releaseTag: release.tag) {
            return .upToDate(version)
        }
        try Task.checkCancellation()
        progress(YTDLPTransfer(fraction: nil, note: "Downloading."))
        let binary = try await fetch(release.binary) { fraction in
            progress(YTDLPTransfer(fraction: fraction, note: "Downloading."))
        }
        try Task.checkCancellation()
        progress(YTDLPTransfer(fraction: nil, note: "Checking the download."))
        let sumsFile = try await fetch(release.sums) { _ in }
        let listing = (try? String(contentsOf: sumsFile, encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(at: sumsFile)
        let expected = YTDLPSums.sha256(file: "yt-dlp_macos", listing: listing)
        let data = try Data(contentsOf: binary)
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let destination = bundledURL()
        let folder = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let incoming = folder.appendingPathComponent("yt-dlp.incoming")
        if FileManager.default.fileExists(atPath: incoming.path) {
            try FileManager.default.removeItem(at: incoming)
        }
        try FileManager.default.moveItem(at: binary, to: incoming)
        if YTDLPSums.decide(expected: expected, actual: actual) == .rejectAndDelete {
            try? FileManager.default.removeItem(at: incoming)
            throw ToolError(message: "The download did not match the published checksum. The copy already on this Mac was left in place.")
        }
        try Task.checkCancellation()
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: incoming.path)
        _ = Commands.run("/usr/bin/xattr", ["-d", "com.apple.quarantine", incoming.path])
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: incoming)
        } else {
            try FileManager.default.moveItem(at: incoming, to: destination)
        }
        guard let version = await Task.detached(priority: .utility, operation: { version(of: destination.path) }).value else {
            throw ToolError(message: "The file is installed, but it did not print a version.")
        }
        progress(YTDLPTransfer(fraction: 1, note: "Installed \(version)."))
        return .installed(version)
    }

    private static func latestRelease() async throws -> (tag: String, binary: URL, sums: URL) {
        let endpoint = URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!
        var request = URLRequest(url: endpoint)
        request.setValue("Satchel", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let assets = json["assets"] as? [[String: Any]] else {
            throw ToolError(message: "Could not reach GitHub. Check the connection and try again.")
        }
        func url(named name: String) -> URL? {
            assets.first { $0["name"] as? String == name }
                .flatMap { $0["browser_download_url"] as? String }
                .flatMap { URL(string: $0) }
        }
        guard let binary = url(named: "yt-dlp_macos"), let sums = url(named: "SHA2-256SUMS") else {
            throw ToolError(message: "The latest release has no macOS build.")
        }
        return (tag, binary, sums)
    }

    private static func fetch(_ url: URL, progress: @escaping (Double?) -> Void) async throws -> URL {
        let grab = Grab()
        grab.onProgress = progress
        return try await withTaskCancellationHandler {
            try await grab.start(url)
        } onCancel: {
            grab.cancel()
        }
    }
}

private final class Grab: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    var onProgress: (Double?) -> Void = { _ in }
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var file: URL?
    private var failed: Error?

    func start(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
            self.session = session
            var request = URLRequest(url: url)
            request.setValue("Satchel", forHTTPHeaderField: "User-Agent")
            let task = session.downloadTask(with: request)
            self.task = task
            task.resume()
        }
    }

    func cancel() {
        task?.cancel()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 {
            onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        } else {
            onProgress(nil)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("yt-dlp-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            file = dest
        } catch {
            failed = error
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        if let error {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                continuation?.resume(throwing: CancellationError())
            } else {
                continuation?.resume(throwing: error)
            }
        } else if let file {
            continuation?.resume(returning: file)
        } else {
            continuation?.resume(throwing: failed ?? ToolError(message: "The download stopped."))
        }
        continuation = nil
    }
}
