import Foundation
import os
import SatchelCore

enum SatchelLog {
    private static let tools = Logger(subsystem: "com.kevinzheng.satchel", category: "tools")
    private static let navigation = Logger(subsystem: "com.kevinzheng.satchel", category: "navigation")

    static func toolRun(id: String, inputs: Int, outcome: String, seconds: String) {
        tools.info("tool=\(id, privacy: .public) inputs=\(inputs, privacy: .public) outcome=\(outcome, privacy: .public) duration=\(seconds, privacy: .public)")
    }

    static func tab(_ name: String) {
        navigation.info("tab=\(name, privacy: .public)")
    }

    static func opened(_ id: String) {
        navigation.info("opened=\(id, privacy: .public)")
    }

    static func search(length: Int, results: Int) {
        navigation.info("search_len=\(length, privacy: .public) results=\(results, privacy: .public)")
    }
}

enum PhaseTrace {
    private static let poster = OSSignposter(subsystem: "com.kevinzheng.satchel", category: "stall")

    static func measure<T>(_ name: StaticString, _ work: () throws -> T) rethrows -> T {
        let started = Date()
        let state = poster.beginInterval(name)
        defer { finish(name, state, started) }
        return try work()
    }

    static func measure<T>(_ name: StaticString, _ work: () async throws -> T) async rethrows -> T {
        let started = Date()
        let state = poster.beginInterval(name)
        defer { finish(name, state, started) }
        return try await work()
    }

    private static func finish(_ name: StaticString, _ state: OSSignpostIntervalState, _ started: Date) {
        poster.endInterval(name, state)
        let line = String(format: "PHASE %@ %.3f\n", "\(name)", Date().timeIntervalSince(started) * 1000)
        fputs(line, stderr)
        fflush(stderr)
        guard let path = ProcessInfo.processInfo.environment["SATCHEL_PHASE_LOG"], !path.isEmpty else { return }
        if let handle = FileHandle(forWritingAtPath: path) {
            defer { try? handle.close() }
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
        } else {
            try? Data(line.utf8).write(to: URL(fileURLWithPath: path))
        }
    }
}

enum RunLog {
    static func measure<T>(tool: ToolID, inputs: Int, _ work: () async throws -> T) async throws -> T {
        let start = Date()
        do {
            let value = try await work()
            SatchelLog.toolRun(id: tool.rawValue, inputs: inputs, outcome: "ok", seconds: stamp(start))
            return value
        } catch {
            SatchelLog.toolRun(id: tool.rawValue, inputs: inputs, outcome: "failed", seconds: stamp(start))
            throw error
        }
    }

    static func stamp(_ start: Date) -> String {
        String(format: "%.2fs", Date().timeIntervalSince(start))
    }
}
