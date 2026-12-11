import AppKit
import ApplicationServices
import CoreGraphics
import CoreImage
import CoreWLAN
import IOKit
import IOKit.pwr_mgt
import SwiftUI
import SatchelCore

struct MacToolScreen: View {
    let id: ToolID
    var body: some View {
        switch id {
        case .networkSpeed: NetworkTool()
        case .clipboardHistory: ClipboardTool()
        case .storageExplorer: StorageTool()
        case .wifiPassword: WiFiTool()
        case .diskSpeed: DiskSpeedTool()
        case .batteryHealth: BatteryTool()
        case .keepAwake: KeepAwakeTool()
        case .uninstallApp: UninstallTool()
        case .presentationMode: PresentationTool()
        case .cleanKeyboard: CleanKeyboardTool()
        case .deadPixel: DeadPixelTool()
        case .ejectDisks: EjectTool()
        case .loginItems: LoginTool()
        case .fixDamaged: QuarantineTool()
        case .resetPermissions: PermissionTool()
        case .hiddenSettings: HiddenSettingsTool()
        case .mouseFixes: MouseTool()
        case .displayControl: DisplayControlTool()
        default:
            if let tool = ToolRegistry.byID[id] { ComingSoonView(tool: tool) }
        }
    }
}

private struct NetworkTool: View {
    @State private var message = "Uses networkQuality, the test built into macOS."
    @State private var running = false
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.networkSpeed)) {
            Text(message).textSelection(.enabled)
            PrimaryButton(title: running ? "Testing…" : "Run test", enabled: !running) {
                running = true
                let start = Date()
                Task.detached {
                    let result = Commands.run("/usr/bin/networkQuality", [])
                    await MainActor.run {
                        message = result.output.isEmpty ? "The test did not return any text." : result.output
                        running = false
                        SatchelLog.toolRun(id: ToolID.networkSpeed.rawValue, inputs: 1, outcome: result.status == 0 ? "ok" : "failed", seconds: RunLog.stamp(start))
                    }
                }
            }
        }
    }
}

private struct DiskSpeedTool: View {
    @State private var message = "Writes and reads a temporary 64 MB file, then deletes it."
    @State private var running = false
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.diskSpeed)) {
            Text(message)
            PrimaryButton(title: running ? "Testing…" : "Test disk", enabled: !running) {
                running = true
                let start = Date()
                Task.detached {
                    let text = DiskBench.measure()
                    await MainActor.run {
                        message = text
                        running = false
                        SatchelLog.toolRun(id: ToolID.diskSpeed.rawValue, inputs: 1, outcome: "ok", seconds: RunLog.stamp(start))
                    }
                }
            }
        }
    }

}

enum DiskBench {
    static func measure() -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("satchel-disk-\(UUID().uuidString)")
        let chunk = 1024 * 1024
        let count = 64
        var bytes = [UInt8](repeating: 0, count: chunk)
        for index in bytes.indices { bytes[index] = UInt8(truncatingIfNeeded: index &* 31 &+ 17) }
        let data = Data(bytes)
        do {
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let handle = try FileHandle(forWritingTo: url)
            let writeStart = Date()
            for _ in 0..<count { try handle.write(contentsOf: data) }
            try handle.synchronize()
            try handle.close()
            let writeSeconds = Date().timeIntervalSince(writeStart)
            let readStart = Date()
            let read = try Data(contentsOf: url)
            _ = read.count
            let readSeconds = Date().timeIntervalSince(readStart)
            try? FileManager.default.removeItem(at: url)
            let megabytes = Double(count)
            return String(format: "Write %.0f MB/s\nRead %.0f MB/s", megabytes / max(writeSeconds, 0.001), megabytes / max(readSeconds, 0.001))
        } catch {
            try? FileManager.default.removeItem(at: url)
            return error.localizedDescription
        }
    }
}

private struct BatteryTool: View {
    @State private var lines: [String] = ["Press refresh to read the battery."]
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.batteryHealth)) {
            ForEach(lines, id: \.self) { Text($0).frame(maxWidth: .infinity, alignment: .leading) }
            PrimaryButton(title: "Refresh", enabled: true) {
                let start = Date()
                lines = BatteryReader.read()
                SatchelLog.toolRun(id: ToolID.batteryHealth.rawValue, inputs: 1, outcome: "ok", seconds: RunLog.stamp(start))
            }
        }
        .onAppear {
            guard DemoSession.enabled, DemoSession.take(.batteryHealth) else { return }
            lines = BatteryReader.read()
        }
    }
}

enum BatteryReader {
    static func read() -> [String] {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return ["No internal battery was found. Desktop Macs often have none."] }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let raw = properties?.takeRetainedValue() as? [String: Any] else {
            return ["The battery is present, but its details could not be read."]
        }
        func int(_ key: String) -> Int? {
            if let value = raw[key] as? Int { return value }
            if let number = raw[key] as? NSNumber { return number.intValue }
            return nil
        }
        let current = int("AppleRawCurrentCapacity") ?? int("CurrentCapacity")
        let maxCap = int("AppleRawMaxCapacity") ?? int("MaxCapacity") ?? int("NominalChargeCapacity")
        let design = int("DesignCapacity") ?? int("AppleRawDesignCapacity")
        let cycles = int("CycleCount")
        let tempRaw = int("Temperature")
        let voltage = int("Voltage")
        let amperage = int("Amperage") ?? int("InstantAmperage")
        var lines: [String] = []
        if let current, let maxCap {
            lines.append("Charge: \(current) / \(maxCap) mAh")
        }
        if let maxCap, let design, design > 0 {
            lines.append(String(format: "Maximum capacity: %.0f%%", Double(maxCap) / Double(design) * 100))
        }
        if let cycles { lines.append("Cycle count: \(cycles)") }
        if let tempRaw {
            let celsius = Double(tempRaw) / 10.0 - 273.15
            let shown = (celsius > -20 && celsius < 100) ? celsius : Double(tempRaw) / 100.0 - 273.15
            lines.append(String(format: "Temperature: %.1f °C", shown))
        }
        if let voltage, let amperage {
            let watts = abs(Double(voltage) * Double(amperage)) / 1_000_000
            lines.append(String(format: "Power: %.1f W", watts))
        }
        let charging = (raw["IsCharging"] as? Bool) ?? ((raw["IsCharging"] as? NSNumber)?.boolValue ?? false)
        let external = (raw["ExternalConnected"] as? Bool) ?? ((raw["ExternalConnected"] as? NSNumber)?.boolValue ?? false)
        lines.append(external ? (charging ? "Charger connected, charging" : "Charger connected") : "On battery")
        return lines.isEmpty ? ["Battery keys were present, but none of the usual values were readable."] : lines
    }
}

final class AwakeKeeper: ObservableObject {
    @Published var active = false
    @Published var remaining = ""
    private var assertions: [IOPMAssertionID] = []
    private var timer: Timer?
    private var end: Date?

    func start(minutes: Int?) {
        stop()
        for name in [kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionTypePreventUserIdleSystemSleep] {
            var id: IOPMAssertionID = 0
            let result = IOPMAssertionCreateWithName(name as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Satchel is keeping this Mac awake" as CFString, &id)
            if result == kIOReturnSuccess { assertions.append(id) }
        }
        active = !assertions.isEmpty
        if let minutes {
            end = Date().addingTimeInterval(Double(minutes) * 60)
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.tick()
            }
        } else {
            remaining = "Until you stop it"
        }
        SatchelLog.toolRun(id: ToolID.keepAwake.rawValue, inputs: 1, outcome: active ? "ok" : "failed", seconds: "0s")
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        for id in assertions { IOPMAssertionRelease(id) }
        assertions = []
        active = false
        remaining = ""
        end = nil
    }

    private func tick() {
        guard let end else { return }
        let left = end.timeIntervalSinceNow
        if left <= 0 {
            stop()
            return
        }
        remaining = String(format: "%d:%02d left", Int(left) / 60, Int(left) % 60)
    }
}

private struct KeepAwakeTool: View {
    @StateObject private var keeper = AwakeKeeper()
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.keepAwake)) {
            Text(keeper.active ? keeper.remaining : "Stops the display and the Mac from idle sleep.")
            HStack {
                PrimaryButton(title: "15 min", enabled: !keeper.active) { keeper.start(minutes: 15) }
                PrimaryButton(title: "1 hour", enabled: !keeper.active) { keeper.start(minutes: 60) }
                PrimaryButton(title: "Until I stop", enabled: !keeper.active) { keeper.start(minutes: nil) }
            }
            if keeper.active { PrimaryButton(title: "Stop", enabled: true) { keeper.stop() } }
        }
        .onDisappear { keeper.stop() }
    }
}

private struct ClipboardTool: View {
    @State private var items: [String] = []
    @State private var timer: Timer?
    @State private var change = NSPasteboard.general.changeCount
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.clipboardHistory)) {
            Text("Text you copy while this tool is open is kept here, on this Mac. Concealed clipboard items are skipped.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            ForEach(items, id: \.self) { item in
                Button(item) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item, forType: .string)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(2)
            }
            Button("Clear") { items = [] }
        }
        .onAppear {
            timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { _ in poll() }
        }
        .onDisappear {
            timer?.invalidate()
        }
    }

    private func poll() {
        let board = NSPasteboard.general
        guard board.changeCount != change else { return }
        change = board.changeCount
        let types = board.types ?? []
        if types.contains(where: { $0.rawValue.localizedCaseInsensitiveContains("concealed") }) { return }
        guard let string = board.string(forType: .string), !string.isEmpty else { return }
        let clipped = String(string.prefix(10_000))
        items.removeAll { $0 == clipped }
        items.insert(clipped, at: 0)
        if items.count > 40 { items.removeLast(items.count - 40) }
    }
}

private struct StorageTool: View {
    @StateObject private var permission = PermissionCoordinator(tool: .storageExplorer)
    @Environment(\.satchelSimulatedPermissionDenied) private var simulatedPermissionDenied
    @State private var rows: [(String, URL, Int64)] = []
    @State private var message = ""
    @State private var pending: URL?
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.storageExplorer)) {
            PrimaryButton(title: "Scan common space hogs", enabled: true) { scan() }
            if permission.issue != nil || simulatedPermissionDenied != nil {
                PermissionBannerSlot(coordinator: permission)
            }
            ForEach(rows, id: \.1.path) { row in
                HStack {
                    VStack(alignment: .leading) {
                        Text(row.0).font(.system(size: 13, weight: .semibold))
                        Text(row.1.path).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(ByteFormat.string(bytes: row.2))
                    Button("Trash") { pending = row.1 }
                }
            }
            Text("Trash moves the item aside. It is not erased until you empty the Trash.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Text(message).foregroundStyle(.secondary)
        }
        .confirmationDialog("Move this to the Trash?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("Move to Trash", role: .destructive) {
                if let pending {
                    do {
                        try FileManager.default.trashItem(at: pending, resultingItemURL: nil)
                        message = "Moved to the Trash."
                        rows.removeAll { $0.1 == pending }
                    } catch {
                        if !permission.handleError(error, targetURL: pending, retry: { scan() }) {
                            message = error.localizedDescription
                        }
                    }
                }
                pending = nil
            }
            Button("Cancel", role: .cancel) { pending = nil }
        }
    }

    private func scan() {
        Task {
            guard await permission.ensure(.fullDiskAccess, retry: { scan() }) else {
                message = ""
                return
            }
            let start = Date()
            let home = FileManager.default.homeDirectoryForCurrentUser
            let paths: [(String, String)] = [
                ("Xcode DerivedData", "Library/Developer/Xcode/DerivedData"),
                ("iOS Simulators", "Library/Developer/CoreSimulator"),
                ("Xcode archives", "Library/Developer/Xcode/Archives"),
                ("Device support", "Library/Developer/Xcode/iOS DeviceSupport"),
                ("Caches", "Library/Caches"),
                ("Logs", "Library/Logs"),
                ("iPhone backups", "Library/Application Support/MobileSync/Backup"),
                ("Downloads", "Downloads")
            ]
            var denied: (PermissionKind, URL)?
            var collected: [(String, URL, Int64)] = []
            for (label, relative) in paths {
                let url = home.appendingPathComponent(relative)
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                do {
                    _ = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
                    collected.append((label, url, FileSize.directory(url)))
                } catch {
                    if let kind = PermissionClassifier.classify(error: error, targetURL: url) {
                        denied = (kind, url)
                    }
                }
            }
            if let denied {
                permission.presentDenied(denied.0, retry: { scan() })
                if collected.isEmpty { return }
            }
            rows = collected.sorted { $0.2 > $1.2 }
            SatchelLog.toolRun(id: ToolID.storageExplorer.rawValue, inputs: rows.count, outcome: "ok", seconds: RunLog.stamp(start))
        }
    }
}

private struct WiFiTool: View {
    @StateObject private var permission = PermissionCoordinator(tool: .wifiPassword)
    @Environment(\.satchelSimulatedPermissionDenied) private var simulatedPermissionDenied
    @State private var message = "Looks up the current network, then asks the keychain for its saved password."
    @State private var code: String?
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.wifiPassword)) {
            WiFiCodeSample(detail: message, code: code) { load() }
            if permission.issue != nil || simulatedPermissionDenied != nil {
                PermissionBannerSlot(coordinator: permission)
            }
        }
    }

    private func load() {
        Task {
            guard await permission.ensure(.location, retry: { load() }) else {
                return
            }
            let start = Date()
            let ssid = CWWiFiClient.shared().interface()?.ssid()
                ?? parseSSID(Commands.run("/usr/sbin/networksetup", ["-getairportnetwork", "en0"]).output)
            guard let ssid, !ssid.isEmpty else {
                message = "No Wi-Fi network is connected, or Wi-Fi is turned off."
                return
            }
            let result = await Task.detached(priority: .userInitiated) {
                Commands.run("/usr/bin/security", ["find-generic-password", "-D", "AirPort network password", "-a", ssid, "-w"])
            }.value
            if result.status != 0 {
                if PermissionClassifier.isKeychainDenied(status: result.status, output: result.output) {
                    permission.presentDenied(.keychain, retry: { load() })
                } else {
                    message = "Network: \(ssid)\nThe password was not found, or the keychain prompt was cancelled.\n\(result.output)"
                }
                SatchelLog.toolRun(id: ToolID.wifiPassword.rawValue, inputs: 1, outcome: "failed", seconds: RunLog.stamp(start))
                return
            }
            let password = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
            message = "Network: \(ssid)\nPassword: \(password)"
            code = "WIFI:T:WPA;S:\(ssid);P:\(password);;"
            SatchelLog.toolRun(id: ToolID.wifiPassword.rawValue, inputs: 1, outcome: "ok", seconds: RunLog.stamp(start))
        }
    }

    private func parseSSID(_ text: String) -> String? {
        guard let range = text.range(of: ":") else { return nil }
        let name = text[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

}

struct WiFiCodeSample: View {
    var detail: String
    var code: String?
    var onShow: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat(QRLayout.spacing)) {
            Text(detail)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let code, let picture = QRCodeImage.picture(text: code, maxPoints: CGFloat(QRLayout.previewMax), screenScale: NSScreen.main?.backingScaleFactor ?? 2) {
                QRCodeView(picture: picture, accessibilityText: code)
            }
            HStack(spacing: 12) {
                Spacer(minLength: 0)
                PrimaryButton(title: "Show password", enabled: true, registersRun: false, action: onShow)
                Spacer(minLength: 0)
            }
        }
    }
}

private struct UninstallTool: View {
    @StateObject private var permission = PermissionCoordinator(tool: .uninstallApp)
    @Environment(\.satchelSimulatedPermissionDenied) private var simulatedPermissionDenied
    @State private var app: URL?
    @State private var extras: [URL] = []
    @State private var message = ""
    @State private var confirm = false
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.uninstallApp)) {
            PrimaryButton(title: "Choose an app", enabled: true) { choose() }
            if permission.issue != nil || simulatedPermissionDenied != nil {
                PermissionBannerSlot(coordinator: permission)
            }
            if let app { Text(app.path).font(.system(size: 12)) }
            ForEach(extras, id: \.path) { Text($0.path).font(.system(size: 11)).lineLimit(1) }
            PrimaryButton(title: "Move to Trash", enabled: app != nil) { confirm = true }
            Text(message).foregroundStyle(.secondary)
        }
        .confirmationDialog("Move the app and the files listed above to the Trash?", isPresented: $confirm) {
            Button("Move to Trash", role: .destructive) { trash() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func choose() {
        Task {
            guard await permission.ensure(.fullDiskAccess, retry: { choose() }) else {
                return
            }
            let panel = NSOpenPanel()
            panel.allowedContentTypes = MediaTypes.apps
            panel.canChooseDirectories = false
            guard panel.runModal() == .OK, let url = panel.url else { return }
            if url.lastPathComponent == "Satchel.app" {
                message = "Satchel will not uninstall itself."
                return
            }
            if url.path.hasPrefix("/System") {
                message = "System apps are left alone."
                return
            }
            app = url
            let bundle = Bundle(url: url)?.bundleIdentifier
            extras = related(bundle: bundle, name: url.deletingPathExtension().lastPathComponent)
        }
    }

    private func related(bundle: String?, name: String) -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = ["Library/Caches", "Library/Preferences", "Library/Application Support", "Library/Containers", "Library/Logs", "Library/Saved Application State"]
        var found: [URL] = []
        for root in roots {
            let folder = home.appendingPathComponent(root)
            guard FileManager.default.fileExists(atPath: folder.path) else { continue }
            do {
                let items = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                for item in items {
                    let itemName = item.lastPathComponent
                    if let bundle, itemName.contains(bundle) { found.append(item) }
                    else if itemName == name || itemName == "\(name).plist" { found.append(item) }
                }
            } catch {
                _ = permission.handleError(error, targetURL: folder, retry: {
                    if let app {
                        let b = Bundle(url: app)?.bundleIdentifier
                        extras = related(bundle: b, name: app.deletingPathExtension().lastPathComponent)
                    }
                })
            }
        }
        return found
    }

    private func trash() {
        guard let app else { return }
        var count = 0
        for url in [app] + extras {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                count += 1
            } catch {
                if !permission.handleError(error, targetURL: url, retry: { trash() }) {
                    message = error.localizedDescription
                }
                return
            }
        }
        message = "Moved \(count) items to the Trash."
        SatchelLog.toolRun(id: ToolID.uninstallApp.rawValue, inputs: count, outcome: "ok", seconds: "0s")
        self.app = nil
        extras = []
    }
}

struct PresentationPreview: View {
    var on: Bool
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.presentationMode)) {
            Toggle("Presentation mode", isOn: .constant(on))
            Text(on ? PresentationController.onMessage : PresentationController.offMessage)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct PresentationTool: View {
    @State private var on = false
    @State private var message = PresentationController.offMessage
    @StateObject private var keeper = AwakeKeeper()
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.presentationMode)) {
            Toggle("Presentation mode", isOn: $on)
                .onChange(of: on) { _, value in apply(value) }
            Text(message).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onDisappear { if on { apply(false) } }
    }

    private func apply(_ enabled: Bool) {
        if enabled {
            PresentationController.turnOn()
            keeper.start(minutes: nil)
            message = PresentationController.onMessage
        } else {
            PresentationController.turnOff()
            keeper.stop()
            message = PresentationController.offMessage
        }
        SatchelLog.toolRun(id: ToolID.presentationMode.rawValue, inputs: 1, outcome: "ok", seconds: "0s")
    }
}

struct CleanKeyboardTool: View {
    var systemTap: Bool? = nil
    @State private var trusted = false

    var body: some View {
        let tap = systemTap ?? trusted
        ToolPage(tool: ToolRegistry.definition(.cleanKeyboard)) {
            Text(CoverLimits.modeLine(systemTap: tap))
                .font(.body.weight(.semibold))
            if !tap {
                Button("Open Accessibility") {
                    if let url = URL(string: PermissionKind.accessibility.settingsURLString) {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            Text("These still work while the cover is up:")
            VStack(alignment: .leading, spacing: 4) {
                ForEach(CoverLimits.blockedAnyway, id: \.self) { line in
                    Text(line)
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            Text("Hold Escape, click Done, or wait 3 minutes. The mouse is not blocked.")
                .font(.callout)
                .foregroundStyle(.secondary)
            PrimaryButton(title: "Start cleaning", enabled: true) {
                let blocked = KeyboardCover.shared.show { tapActive in
                    trusted = tapActive
                }
                if !blocked { trusted = false }
                SatchelLog.toolRun(id: ToolID.cleanKeyboard.rawValue, inputs: 1, outcome: "ok", seconds: "0s")
            }
        }
        .onAppear {
            if systemTap == nil {
                trusted = AXIsProcessTrusted()
            }
        }
    }
}

private func keyboardCoverTap(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let cover = Unmanaged<KeyboardCover>.fromOpaque(refcon).takeUnretainedValue()
    return cover.handleTap(type: type, event: event)
}

final class KeyboardCover {
    static let shared = KeyboardCover()
    static let hint = "Wipe the keys. Hold Escape, click Done, or wait 3 minutes."
    private var panel: NSPanel?
    private var monitor: Any?
    private var exit = CoverExit(activeSince: Date())
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private let clockQueue = DispatchQueue(label: "satchel.cover.clock")
    private var timeoutSource: DispatchSourceTimer?
    private var escapeSource: DispatchSourceTimer?
    private let stateLock = NSLock()
    private let doneTarget = CoverDoneTarget()

    @discardableResult
    func show(onTapReady: ((Bool) -> Void)? = nil) -> Bool {
        guard let screen = NSScreen.main else { return false }
        hide()
        stateLock.lock()
        exit = CoverExit(activeSince: Date())
        stateLock.unlock()
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        panel.level = .screenSaver
        panel.backgroundColor = NSColor.black.withAlphaComponent(0.92)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.appearance = NSApp.effectiveAppearance
        panel.contentView = coverContent(size: screen.frame.size, appearance: NSApp.effectiveAppearance)
        self.panel = panel
        DispatchQueue.main.async { [weak self, weak panel] in
            guard let self, let panel, self.panel === panel else { return }
            panel.makeKeyAndOrderFront(nil)
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { event in
            self.handleLocal(event)
        }
        installTap(for: panel, onReady: onTapReady)
        armClock()
        return true
    }

    private func armClock() {
        timeoutSource?.cancel()
        let source = DispatchSource.makeTimerSource(queue: clockQueue)
        source.schedule(deadline: .now() + CoverExit.timeout, repeating: .never)
        source.setEventHandler { [weak self] in
            self?.releaseIfNeeded()
        }
        source.resume()
        timeoutSource = source
    }

    private func armEscapeClock() {
        escapeSource?.cancel()
        let source = DispatchSource.makeTimerSource(queue: clockQueue)
        source.schedule(deadline: .now() + CoverExit.escapeHold + 0.05, repeating: .never)
        source.setEventHandler { [weak self] in
            self?.releaseIfNeeded()
        }
        source.resume()
        escapeSource = source
    }

    private func releaseIfNeeded() {
        let now = Date()
        stateLock.lock()
        let active = exit.activeSince
        let escapeDown = exit.escapeDownSince
        stateLock.unlock()
        guard CoverExit.shouldRelease(activeSince: active, escapeDownSince: escapeDown, now: now) else { return }
        disableTapFromAnyThread()
        DispatchQueue.main.async { [weak self] in self?.hide() }
    }

    private func disableTapFromAnyThread() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
    }

    func systemKeysPaused() -> Bool { tap != nil }

    private func installTap(for panel: NSPanel, onReady: ((Bool) -> Void)?) {
        func bit(_ raw: UInt32) -> CGEventMask { CGEventMask(1) << CGEventMask(raw) }
        let mask = bit(CGEventType.keyDown.rawValue)
            | bit(CGEventType.keyUp.rawValue)
            | bit(CGEventType.flagsChanged.rawValue)
            | bit(14)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        clockQueue.async { [weak self, weak panel] in
            guard let self else { return }
            guard let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: keyboardCoverTap,
                userInfo: refcon
            ) else {
                DispatchQueue.main.async { onReady?(false) }
                return
            }
            DispatchQueue.main.async { [weak self, weak panel] in
                guard let self, let panel, self.panel === panel else {
                    CFMachPortInvalidate(port)
                    return
                }
                if let monitor = self.monitor {
                    NSEvent.removeMonitor(monitor)
                    self.monitor = nil
                }
                self.tap = port
                let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
                self.tapSource = source
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
                CGEvent.tapEnable(tap: port, enable: true)
                onReady?(true)
            }
        }
    }

    private func handleLocal(_ event: NSEvent) -> NSEvent? {
        let kind: CoverEvent
        switch event.type {
        case .keyDown: kind = .keyDown(Int(event.keyCode))
        case .keyUp: kind = .keyUp(Int(event.keyCode))
        case .flagsChanged: kind = .flagsChanged
        default: kind = .other
        }
        note(kind)
        return Self.swallows(kind) ? nil : event
    }

    fileprivate func handleTap(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let kind = coverEvent(type: type, event: event)
        DispatchQueue.main.async { [weak self] in self?.note(kind) }
        return Self.swallows(kind) ? nil : Unmanaged.passUnretained(event)
    }

    private static func swallows(_ kind: CoverEvent) -> Bool {
        switch kind {
        case .keyDown, .keyUp, .flagsChanged:
            return true
        case .systemDefined(let subtype, let data1):
            return CoverExit.systemKey(subtype: subtype, data1: data1).blocks
        case .other:
            return false
        }
    }

    private func note(_ kind: CoverEvent) {
        stateLock.lock()
        let decision = exit.decide(kind, now: Date())
        let holdingEscape = exit.escapeDownSince != nil
        stateLock.unlock()
        if case .keyUp(CoverExit.escapeKey) = kind {
            escapeSource?.cancel()
            escapeSource = nil
        } else if case .keyDown(CoverExit.escapeKey) = kind, holdingEscape {
            armEscapeClock()
        }
        if decision == .leave { hide() }
    }

    private func coverEvent(type: CGEventType, event: CGEvent) -> CoverEvent {
        if type == .keyDown || type == .keyUp {
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            return type == .keyDown ? .keyDown(code) : .keyUp(code)
        }
        if type == .flagsChanged { return .flagsChanged }
        if type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.type == .systemDefined {
            return .systemDefined(subtype: Int(ns.subtype.rawValue), data1: Int64(ns.data1))
        }
        return .other
    }

    func writeSnapshot(to url: URL, size: NSSize, appearance: NSAppearance.Name) throws {
        let named = NSAppearance(named: appearance)
        let view = coverContent(size: size, appearance: named)
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.92).cgColor
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = true
        window.appearance = named
        view.appearance = named
        window.backgroundColor = NSColor.black.withAlphaComponent(0.92)
        window.contentView = view
        window.orderFrontRegardless()
        view.layoutSubtreeIfNeeded()
        let previousAppearance = NSAppearance.current
        NSAppearance.current = named
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            NSAppearance.current = previousAppearance
            window.close()
            throw ToolError(message: "No bitmap for the keyboard cover.")
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        NSAppearance.current = previousAppearance
        guard let png = rep.representation(using: .png, properties: [:]) else {
            window.close()
            throw ToolError(message: "Could not encode the keyboard cover.")
        }
        try png.write(to: url)
        window.close()
    }

    private func coverContent(size: NSSize, appearance: NSAppearance?) -> NSView {
        let content = NSView(frame: NSRect(origin: .zero, size: size))
        content.appearance = appearance
        let title = NSTextField(labelWithString: "Keyboard paused")
        title.font = .systemFont(ofSize: 36, weight: .bold)
        title.textColor = .white
        title.alignment = .center
        title.appearance = appearance
        let detail = NSTextField(labelWithString: KeyboardCover.hint)
        detail.font = .systemFont(ofSize: 13)
        detail.textColor = NSColor.white.withAlphaComponent(0.8)
        detail.alignment = .center
        detail.appearance = appearance
        doneTarget.onPress = { [weak self] in self?.hide() }
        let button = NSButton(title: "Done", target: doneTarget, action: #selector(CoverDoneTarget.press))
        button.bezelStyle = .rounded
        button.appearance = appearance
        let stack = NSStackView(views: [title, detail, button])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 16
        stack.appearance = appearance
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor, constant: 1)
        ])
        return content
    }

    func hide() {
        timeoutSource?.cancel()
        timeoutSource = nil
        escapeSource?.cancel()
        escapeSource = nil
        disableTapFromAnyThread()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let source = tapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        tapSource = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        tap = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

private final class CoverDoneTarget: NSObject {
    var onPress: () -> Void = {}
    @objc func press() { onPress() }
}

private struct DeadPixelTool: View {
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.deadPixel)) {
            Text("Fills the screen with solid colors. Click to move through them, or press Escape to leave.")
            PrimaryButton(title: "Start test", enabled: true) {
                DeadPixelCover.shared.show()
                SatchelLog.toolRun(id: ToolID.deadPixel.rawValue, inputs: 1, outcome: "ok", seconds: "0s")
            }
        }
    }
}

final class DeadPixelCover: NSObject {
    static let shared = DeadPixelCover()
    private var panel: NSPanel?
    private var monitor: Any?
    private let colors: [NSColor] = [.black, .white, .red, .green, .blue, .gray]
    private var index = 0

    @discardableResult
    func show() -> Bool {
        guard let screen = NSScreen.main else { return false }
        index = 0
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.backgroundColor = colors[0]
        panel.makeKeyAndOrderFront(nil)
        let click = NSClickGestureRecognizer(target: self, action: #selector(cycle))
        panel.contentView?.addGestureRecognizer(click)
        self.panel = panel
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { self.hide(); return nil }
            self.cycle()
            return nil
        }
        return true
    }

    @objc func cycle() {
        index = (index + 1) % colors.count
        panel?.backgroundColor = colors[index]
    }

    func hide() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct EjectTool: View {
    @StateObject private var permission = PermissionCoordinator(tool: .ejectDisks)
    @Environment(\.satchelSimulatedPermissionDenied) private var simulatedPermissionDenied
    @State private var names: [String] = []
    @State private var urls: [URL] = []
    @State private var message = ""
    @State private var confirm = false
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.ejectDisks)) {
            PrimaryButton(title: "List removable disks", enabled: true) { refresh() }
            ForEach(names, id: \.self) { Text($0) }
            PrimaryButton(title: "Eject all", enabled: !urls.isEmpty) { confirm = true }
            if permission.issue != nil || simulatedPermissionDenied != nil {
                PermissionBannerSlot(coordinator: permission)
            }
            Text(message).foregroundStyle(.secondary)
        }
        .confirmationDialog("Eject \(names.joined(separator: ", "))?", isPresented: $confirm) {
            Button("Eject", role: .destructive) { eject() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func refresh() {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsInternalKey, .volumeIsEjectableKey, .volumeIsRemovableKey]
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        urls = volumes.filter { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return values?.volumeIsInternal == false && (values?.volumeIsEjectable == true || values?.volumeIsRemovable == true)
        }
        names = urls.map { (try? $0.resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? $0.lastPathComponent }
        message = names.isEmpty ? "No removable disks are mounted." : ""
    }

    private func eject() {
        var ejected = 0
        for url in urls {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
                ejected += 1
            } catch {
                if PermissionClassifier.isPermissionError(error) {
                    permission.presentDenied(.removableVolumes, retry: { eject() })
                    return
                }
                message = error.localizedDescription
            }
        }
        message = "Ejected \(ejected)."
        SatchelLog.toolRun(id: ToolID.ejectDisks.rawValue, inputs: ejected, outcome: "ok", seconds: "0s")
        refresh()
    }
}

private struct LoginTool: View {
    @StateObject private var permission = PermissionCoordinator(tool: .loginItems)
    @Environment(\.satchelSimulatedPermissionDenied) private var simulatedPermissionDenied
    @State private var files: [URL] = []
    @State private var pending: URL?
    @State private var message = ""
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.loginItems)) {
            PrimaryButton(title: "Refresh", enabled: true) { load() }
            if permission.issue != nil || simulatedPermissionDenied != nil {
                PermissionBannerSlot(coordinator: permission)
            }
            ForEach(files, id: \.path) { url in
                HStack {
                    Text(url.deletingPathExtension().lastPathComponent).lineLimit(1)
                    Spacer()
                    Button("Trash") { pending = url }
                }
            }
            if !message.isEmpty {
                Text(message).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Text("These are the property lists in your user LaunchAgents folder. Trashing one stops it from loading at login.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .onAppear { load() }
        .confirmationDialog("Move this launch agent to the Trash?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("Move to Trash", role: .destructive) {
                if let pending {
                    do {
                        try FileManager.default.trashItem(at: pending, resultingItemURL: nil)
                        SatchelLog.toolRun(id: ToolID.loginItems.rawValue, inputs: 1, outcome: "ok", seconds: "0s")
                    } catch {
                        if !permission.handleError(error, targetURL: pending, retry: { load() }) {
                            message = error.localizedDescription
                        }
                    }
                }
                pending = nil
                load()
            }
            Button("Cancel", role: .cancel) { pending = nil }
        }
    }

    private func load() {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
        guard FileManager.default.fileExists(atPath: folder.path) else {
            files = []
            return
        }
        do {
            files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "plist" }
            permission.clear()
        } catch {
            files = []
            if !permission.handleError(error, targetURL: folder, retry: { load() }) {
                message = error.localizedDescription
            }
        }
    }
}

private struct QuarantineTool: View {
    @StateObject private var permission = PermissionCoordinator(tool: .fixDamaged)
    @Environment(\.satchelSimulatedPermissionDenied) private var simulatedPermissionDenied
    @State private var app: URL?
    @State private var info = ""
    @State private var confirm = false
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.fixDamaged)) {
            PrimaryButton(title: "Choose an app", enabled: true) { choose() }
            Text(info).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
            PrimaryButton(title: "Clear quarantine", enabled: app != nil) { confirm = true }
            if permission.issue != nil || simulatedPermissionDenied != nil {
                PermissionBannerSlot(coordinator: permission)
            }
        }
        .confirmationDialog("Remove the quarantine flag so macOS will try to open this app?", isPresented: $confirm) {
            Button("Clear quarantine", role: .destructive) { clear() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = MediaTypes.apps
        guard panel.runModal() == .OK, let url = panel.url else { return }
        app = url
        info = Commands.run("/usr/bin/codesign", ["-dv", "--verbose=4", url.path]).output
        if info.isEmpty { info = "codesign did not print a signature summary." }
    }

    private func clear() {
        guard let app else { return }
        let result = Commands.run("/usr/bin/xattr", ["-d", "com.apple.quarantine", app.path])
        if result.status != 0 && (result.output.localizedCaseInsensitiveContains("operation not permitted") || result.output.localizedCaseInsensitiveContains("permission denied")) {
            permission.presentDenied(.appManagement, retry: { clear() })
            info = ""
        } else {
            info = result.status == 0 ? "Quarantine flag removed." : result.output
        }
        SatchelLog.toolRun(id: ToolID.fixDamaged.rawValue, inputs: 1, outcome: result.status == 0 ? "ok" : "failed", seconds: "0s")
    }
}

private struct PermissionTool: View {
    @State private var service = "Microphone"
    @State private var bundle = ""
    @State private var message = ""
    @State private var confirm = false
    private let services = ["Camera", "Microphone", "ScreenCapture", "SpeechRecognition", "AppleEvents", "Photos"]
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.resetPermissions)) {
            Picker("Permission", selection: $service) {
                ForEach(services, id: \.self) { Text($0).tag($0) }
            }
            TextField("Bundle id, optional", text: $bundle)
            PrimaryButton(title: "Reset", enabled: true) { confirm = true }
            Text(message).font(.system(size: 12)).textSelection(.enabled)
        }
        .confirmationDialog("Reset \(service) permission\(bundle.isEmpty ? "" : " for \(bundle)")?", isPresented: $confirm) {
            Button("Reset", role: .destructive) { reset() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func reset() {
        var args = ["reset", service]
        if !bundle.trimmingCharacters(in: .whitespaces).isEmpty { args.append(bundle) }
        let result = Commands.run("/usr/bin/tccutil", args)
        message = result.output.isEmpty ? "tccutil exited \(result.status)." : result.output
        SatchelLog.toolRun(id: ToolID.resetPermissions.rawValue, inputs: 1, outcome: result.status == 0 ? "ok" : "failed", seconds: "0s")
    }
}

private struct HiddenSettingsTool: View {
    @State private var hidden = false
    @State private var pathBar = false
    @State private var dockDelay = false
    @State private var message = "Read the current values, change the switches, then apply. Finder or the Dock restarts so the change shows up."
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.hiddenSettings)) {
            Toggle("Show hidden files in Finder", isOn: $hidden)
            Toggle("Show the path bar", isOn: $pathBar)
            Toggle("Remove the Dock show delay", isOn: $dockDelay)
            PrimaryButton(title: "Apply", enabled: true) { apply() }
            Text(message).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .onAppear { read() }
    }

    private func apply() {
        write("com.apple.finder", "AppleShowAllFiles", hidden)
        write("com.apple.finder", "ShowPathbar", pathBar)
        if dockDelay {
            _ = Commands.run("/usr/bin/defaults", ["write", "com.apple.dock", "autohide-delay", "-float", "0"])
        } else {
            _ = Commands.run("/usr/bin/defaults", ["delete", "com.apple.dock", "autohide-delay"])
        }
        _ = Commands.run("/usr/bin/killall", ["Finder"])
        _ = Commands.run("/usr/bin/killall", ["Dock"])
        message = "Applied. Finder and the Dock will reopen."
        SatchelLog.toolRun(id: ToolID.hiddenSettings.rawValue, inputs: 1, outcome: "ok", seconds: "0s")
    }

    private func read() {
        hidden = Commands.run("/usr/bin/defaults", ["read", "com.apple.finder", "AppleShowAllFiles"]).output.contains("1")
        pathBar = Commands.run("/usr/bin/defaults", ["read", "com.apple.finder", "ShowPathbar"]).output.contains("1")
    }

    private func write(_ domain: String, _ key: String, _ value: Bool) {
        _ = Commands.run("/usr/bin/defaults", ["write", domain, key, "-bool", value ? "true" : "false"])
        SatchelLog.toolRun(id: ToolID.hiddenSettings.rawValue, inputs: 1, outcome: "ok", seconds: "0s")
    }
}

private struct MouseTool: View {
    @State private var natural = true
    @State private var speed = 1.5
    @State private var message = "These write the same settings System Settings uses, and can be put back."
    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.mouseFixes)) {
            Toggle("Natural scrolling", isOn: $natural).onChange(of: natural) { _, value in
                _ = Commands.run("/usr/bin/defaults", ["write", "-g", "com.apple.swipescrolldirection", "-bool", value ? "true" : "false"])
                message = "Scroll direction updated. Some apps notice it after they relaunch."
                SatchelLog.toolRun(id: ToolID.mouseFixes.rawValue, inputs: 1, outcome: "ok", seconds: "0s")
            }
            HStack {
                Text("Pointer speed")
                Slider(value: $speed, in: 0.5...3)
            }
            PrimaryButton(title: "Apply pointer speed", enabled: true) {
                _ = Commands.run("/usr/bin/defaults", ["write", "-g", "com.apple.mouse.scaling", "-float", String(format: "%.2f", speed)])
                message = "Pointer speed written."
                SatchelLog.toolRun(id: ToolID.mouseFixes.rawValue, inputs: 1, outcome: "ok", seconds: "0s")
            }
            Text(message).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}
