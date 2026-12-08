import CryptoKit
import Foundation
import SatchelCore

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

    static func installLatest(progress: @escaping (String) -> Void) async throws -> String {
        progress("Looking up the latest yt-dlp release.")
        let (binary, sums) = try await latestAssets()
        progress("Downloading yt-dlp_macos.")
        let data = try await get(binary)
        progress("Downloading SHA2-256SUMS.")
        let listing = try await get(sums)
        let text = String(data: listing, encoding: .utf8) ?? ""
        let expected = YTDLPSums.sha256(file: "yt-dlp_macos", listing: text)
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let destination = bundledURL()
        let folder = destination.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let incoming = folder.appendingPathComponent("yt-dlp.download")
        try data.write(to: incoming)
        if YTDLPSums.decide(expected: expected, actual: actual) == .rejectAndDelete {
            try? FileManager.default.removeItem(at: incoming)
            throw ToolError(message: "The yt-dlp download did not match SHA2-256SUMS. It was deleted.")
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: incoming, to: destination)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)
        _ = Commands.run("/usr/bin/xattr", ["-d", "com.apple.quarantine", destination.path])
        guard let version = version(of: destination.path) else {
            throw ToolError(message: "yt-dlp is in \(destination.path) but did not print a version.")
        }
        progress("Installed \(version).")
        return version
    }

    private static func latestAssets() async throws -> (URL, URL) {
        let endpoint = URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!
        var request = URLRequest(url: endpoint)
        request.setValue("Satchel", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let assets = json["assets"] as? [[String: Any]] else {
            throw ToolError(message: "Could not read the yt-dlp release list.")
        }
        func url(named name: String) -> URL? {
            assets.first { $0["name"] as? String == name }
                .flatMap { $0["browser_download_url"] as? String }
                .flatMap { URL(string: $0) }
        }
        guard let binary = url(named: "yt-dlp_macos"), let sums = url(named: "SHA2-256SUMS") else {
            throw ToolError(message: "The latest yt-dlp release has no yt-dlp_macos build.")
        }
        return (binary, sums)
    }

    private static func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("Satchel", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), !data.isEmpty else {
            throw ToolError(message: "Could not download \(url.lastPathComponent).")
        }
        return data
    }
}
