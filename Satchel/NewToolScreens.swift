import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SatchelCore

struct DownloadVideoTool: View {
    @Environment(\.satchelSnapshot) private var snapshot
    @StateObject private var permission = PermissionCoordinator(tool: .downloadVideo)
    @Environment(\.satchelSimulatedPermissionDenied) private var simulatedPermissionDenied
    @State private var link = ""
    @State private var allowPageTool = true
    @State private var running = false
    @State private var progress = 0.0
    @State private var message = ""
    @State private var output: URL?
    @State private var failed = false
    @State private var ytdlp = YTDLPSectionState.notInstalled
    @State private var ytdlpTask: Task<Void, Never>?
    private let frozenYTDLP: Bool

    init(preview: YTDLPSectionState? = nil) {
        frozenYTDLP = preview != nil
        if let preview {
            _ytdlp = State(initialValue: preview)
        }
    }

    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.downloadVideo)) {
            Text(VideoDownload.rights)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.accent.opacity(0.08)))
            TextField("https://…", text: $link)
                .textFieldStyle(.roundedBorder)
            Toggle("Use yt-dlp for a page", isOn: $allowPageTool)
            YTDLPSection(state: ytdlp, onInstall: { install() }, onUpdate: { install() }, onCancel: { cancelInstall() }, onChoice: { choice in
                YTDLPInstaller.remember(choice)
                ytdlp.choice = choice
            })
            PrimaryButton(title: running ? "Downloading…" : "Download", enabled: link.contains("://") && !running) {
                run()
            }
            if permission.issue != nil || simulatedPermissionDenied != nil {
                PermissionBannerSlot(coordinator: permission)
            }
            if running {
                ProgressView(value: progress).progressViewStyle(.linear)
            }
            if !message.isEmpty {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(failed ? Color.red : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let output {
                ResultTray(urls: [output], heading: "Saved in Downloads/Satchel")
            }
        }
        .onAppear {
            guard !snapshot, !frozenYTDLP else { return }
            refreshYTDLP()
        }
    }

    private func refreshYTDLP() {
        ytdlp.checkingVersion = true
        ytdlp.error = ""
        DispatchQueue.global(qos: .utility).async {
            let location = YTDLPInstaller.location()
            let version = location.bundled.flatMap { YTDLPInstaller.version(of: $0) }
            DispatchQueue.main.async {
                ytdlp.checkingVersion = false
                ytdlp.bundledPath = location.bundled
                ytdlp.bundledVersion = version
                ytdlp.systemPath = location.system
                ytdlp.choice = location.choice
            }
        }
    }

    private func install() {
        ytdlp.busy = true
        ytdlp.fraction = nil
        ytdlp.error = ""
        ytdlp.upToDate = false
        ytdlp.status = "Checking the latest release."
        ytdlpTask = Task {
            do {
                let outcome = try await YTDLPInstaller.installOrUpdate { transfer in
                    DispatchQueue.main.async {
                        ytdlp.fraction = transfer.fraction
                        ytdlp.status = transfer.note
                    }
                }
                YTDLPInstaller.remember(.satchel)
                ytdlp.busy = false
                ytdlp.fraction = nil
                switch outcome {
                case .installed(let version):
                    ytdlp.bundledVersion = version
                    ytdlp.bundledPath = YTDLPInstaller.bundledURL().path
                    ytdlp.upToDate = false
                    ytdlp.status = "Installed \(version)."
                case .upToDate(let version):
                    ytdlp.bundledVersion = version
                    ytdlp.upToDate = true
                    ytdlp.status = "Up to date (\(version))"
                }
            } catch is CancellationError {
                ytdlp.busy = false
                ytdlp.fraction = nil
                ytdlp.status = ""
            } catch {
                ytdlp.busy = false
                ytdlp.fraction = nil
                ytdlp.error = error.localizedDescription
                ytdlp.status = ""
            }
        }
    }

    private func cancelInstall() {
        ytdlpTask?.cancel()
    }

    private func run() {
        running = true
        failed = false
        message = ""
        output = nil
        progress = 0
        let current = link
        let pages = allowPageTool
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        Task {
            guard await permission.ensure(.downloadsFolder, retry: { run() }) else {
                running = false
                failed = false
                message = ""
                return
            }
            do {
                let folder = try Outputs.directory(in: .downloadsDirectory, subfolder: "Satchel")
                let saved = try await VideoDownload.save(urlString: current, directory: folder, allowPageTool: pages) { value in
                    progress = value
                }
                permission.clear()
                output = saved
                message = "Saved \(saved.lastPathComponent)."
            } catch {
                if permission.handleError(error, targetURL: downloads, retry: { run() }) {
                    failed = false
                    message = ""
                } else {
                    failed = true
                    message = error.localizedDescription
                }
            }
            running = false
        }
    }
}

struct YTDLPSectionState: Equatable {
    var bundledPath: String?
    var bundledVersion: String?
    var systemPath: String?
    var choice: YTDLPChoice = .satchel
    var checkingVersion = false
    var busy = false
    var fraction: Double?
    var status = ""
    var upToDate = false
    var error = ""

    static let notInstalled = YTDLPSectionState()

    static func downloading(fraction: Double?) -> YTDLPSectionState {
        var state = YTDLPSectionState()
        state.busy = true
        state.fraction = fraction
        state.status = "Downloading."
        return state
    }

    static func installed(version: String, upToDate: Bool = false) -> YTDLPSectionState {
        var state = YTDLPSectionState()
        state.bundledVersion = version
        state.bundledPath = "~/Library/Application Support/Satchel/bin/yt-dlp"
        state.upToDate = upToDate
        if upToDate { state.status = "Up to date (\(version))" }
        return state
    }

    static func systemDetected(path: String) -> YTDLPSectionState {
        var state = YTDLPSectionState()
        state.systemPath = path
        state.choice = .system
        return state
    }
}

struct YTDLPSection: View {
    var state: YTDLPSectionState
    var onInstall: () -> Void = {}
    var onUpdate: () -> Void = {}
    var onCancel: () -> Void = {}
    var onChoice: (YTDLPChoice) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if state.checkingVersion {
                ProgressView()
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                Text("Checking the installed version.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if state.bundledVersion == nil && !state.busy {
                Text("Satchel needs yt-dlp to download videos.")
                    .font(.body.weight(.semibold))
                Text("Downloads the official release from GitHub and checks it before use.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                PrimaryButton(title: "Install yt-dlp", enabled: true, registersRun: false, action: onInstall)
            } else if let version = state.bundledVersion, !state.busy {
                Text(state.upToDate ? "Up to date (\(version))" : "Version \(version)")
                    .font(.body.weight(.semibold))
                PrimaryButton(title: "Update yt-dlp", enabled: true, registersRun: false, action: onUpdate)
            }
            if let system = state.systemPath {
                Text(state.bundledVersion == nil ? "A copy is already on this Mac." : "Another copy is on this Mac.")
                    .font(.callout)
                Picker("Which copy", selection: Binding(
                    get: { state.choice },
                    set: { onChoice($0) }
                )) {
                    Text("Use the copy on this Mac").tag(YTDLPChoice.system)
                    Text("Use Satchel's copy").tag(YTDLPChoice.satchel)
                }
                .pickerStyle(.radioGroup)
                Text(system)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if state.busy {
                if let fraction = state.fraction {
                    ProgressView(value: fraction).progressViewStyle(.linear)
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
                Text(state.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Cancel", action: onCancel)
            } else if !state.status.isEmpty && state.bundledVersion != nil && !state.upToDate {
                Text(state.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !state.error.isEmpty {
                Text(state.error)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                PrimaryButton(title: "Retry", enabled: true, registersRun: false, action: onInstall)
            }
            DisclosureGroup("Details") {
                Text("The file comes from the yt-dlp releases on GitHub. Satchel checks the published checksum, saves it in Application Support, and clears the download quarantine so this Mac can run it. Nothing is fetched until you press Install or Update.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BurnSubtitlesTool: View {
    @State private var video: URL?
    @State private var srt: URL?
    @State private var running = false
    @State private var progress = 0.0
    @State private var message = ""
    @State private var output: URL?

    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.burnSubtitles)) {
            DropZone(prompt: "Drop a video", types: MediaTypes.movies, multiple: false) { video = $0.first; output = nil; message = "" }
            if let video {
                Text(video.lastPathComponent).font(.callout).lineLimit(1).truncationMode(.middle)
            }
            DropZone(prompt: "Drop an SRT file", types: [UTType(filenameExtension: "srt") ?? .plainText], multiple: false) { srt = $0.first; output = nil; message = "" }
            if let srt {
                Text(srt.lastPathComponent).font(.callout).lineLimit(1)
            }
            Text("Captions are drawn onto a copy. The original video is left alone. No external converter is used.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            PrimaryButton(title: running ? "Burning…" : "Burn in", enabled: video != nil && srt != nil && !running) {
                run()
            }
            if running { ProgressView(value: progress).progressViewStyle(.linear) }
            if !message.isEmpty {
                Text(message).font(.callout).foregroundStyle(output == nil ? Color.red : Color.secondary)
            }
            if let output { ResultTray(urls: [output]) }
        }
        .onAppear {
            guard DemoSession.enabled, DemoSession.take(.burnSubtitles),
                  let files = DemoSession.files[.burnSubtitles], files.count >= 2 else { return }
            video = files[0]
            srt = files[1]
            run()
        }
    }

    private func run() {
        guard let video, let srt else { return }
        running = true
        message = ""
        output = nil
        Task {
            do {
                let made = try await SubtitleBurn.burn(video: video, srt: srt) { progress = $0 }
                output = made
                message = "Saved \(made.lastPathComponent)."
            } catch {
                message = error.localizedDescription
            }
            running = false
        }
    }
}

struct CleanAudioTool: View {
    var body: some View {
        FileJobView(tool: .cleanAudio, types: MediaTypes.audio, prompt: "Drop a voice recording", actionTitle: "Clean", multiple: false) {
            Text("Steady hiss is reduced on this Mac. The cleaned copy is a mono WAV, and the original is kept.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } perform: { urls, progress in
            try await AudioCleanup.clean(urls: urls, progress: progress)
        }
    }
}

struct PDFToWordTool: View {
    var body: some View {
        FileJobView(tool: .pdfToWord, types: MediaTypes.pdfs, prompt: "Drop a PDF", actionTitle: "Make Word", multiple: false) {
            Text(OfficeDocs.wordNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } perform: { urls, _ in
            guard let url = urls.first else { return [] }
            return [try OfficeDocs.pdfToWord(url: url)]
        }
    }
}

struct ConvertDocumentsTool: View {
    @State private var format = "docx"
    var body: some View {
        FileJobView(tool: .convertDocuments, types: [.plainText, .rtf, .html, UTType(filenameExtension: "docx") ?? .data], prompt: "Drop a text, RTF, HTML, or Word file", actionTitle: "Convert", multiple: false) {
            Picker("Save as", selection: $format) {
                Text("Word").tag("docx")
                Text("RTF").tag("rtf")
                Text("HTML").tag("html")
                Text("Plain text").tag("txt")
            }
            .pickerStyle(.segmented)
            Text(OfficeDocs.convertNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } perform: { urls, _ in
            guard let url = urls.first else { return [] }
            return [try OfficeDocs.convert(url: url, ext: format)]
        }
    }
}

struct PowerPointPDFTool: View {
    var body: some View {
        FileJobView(tool: .powerpointToPDF, types: [UTType(filenameExtension: "pptx") ?? .data], prompt: "Drop a PowerPoint file", actionTitle: "Make PDF", multiple: false) {
            Text(OfficeDocs.powerpointNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } perform: { urls, progress in
            guard let url = urls.first else { return [] }
            return [try await OfficeDocs.powerpoint(url: url, progress: progress)]
        }
    }
}

struct ExcelPDFTool: View {
    var body: some View {
        FileJobView(tool: .excelToPDF, types: [UTType(filenameExtension: "xlsx") ?? .data], prompt: "Drop an Excel file", actionTitle: "Make PDF", multiple: false) {
            Text(OfficeDocs.excelNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } perform: { urls, progress in
            guard let url = urls.first else { return [] }
            return [try await OfficeDocs.excel(url: url, progress: progress)]
        }
    }
}

struct SummarizeTool: View {
    @EnvironmentObject private var model: AppModel
    @State private var summary = ""
    @State private var running = false

    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.summarize)) {
            TextEditor(text: model.binding(for: .summarize))
                .font(.body)
                .frame(minHeight: 180)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.3)))
            Text("Apple Intelligence is used when it is turned on. Otherwise Satchel keeps the most repeated sentences. Nothing is uploaded.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            PrimaryButton(title: running ? "Summarizing…" : "Summarize", enabled: !model.draft(for: .summarize).isEmpty && !running) {
                run()
            }
            if running { ProgressView().controlSize(.small) }
            if !summary.isEmpty {
                Text(summary)
                    .font(.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(summary, forType: .string)
                }
                .buttonStyle(.borderless)
            }
        }
        .onAppear {
            guard DemoSession.enabled, DemoSession.take(.summarize), !model.draft(for: .summarize).isEmpty else { return }
            run()
        }
    }

    private func run() {
        let text = model.draft(for: .summarize)
        running = true
        Task {
            summary = await Summaries.make(text)
            running = false
        }
    }
}

struct AskDocumentTool: View {
    @EnvironmentObject private var model: AppModel
    @State private var question = ""
    @State private var answer = ""
    @State private var running = false

    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.askDocument)) {
            Text("Document")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            TextEditor(text: model.binding(for: .askDocument))
                .font(.body)
                .frame(minHeight: 160)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.3)))
            TextField("Question", text: $question)
                .textFieldStyle(.roundedBorder)
            Text("The answer comes from this document on your Mac. A passage is chosen by overlap, or by the on-device model when it is available.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            PrimaryButton(title: running ? "Looking…" : "Ask", enabled: !question.isEmpty && !model.draft(for: .askDocument).isEmpty && !running) {
                run()
            }
            if !answer.isEmpty {
                Text(answer)
                    .font(.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(answer, forType: .string)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func run() {
        let document = model.draft(for: .askDocument)
        let asked = question
        running = true
        Task {
            answer = await DocumentQA.answer(question: asked, document: document)
            running = false
        }
    }
}

struct DisplayControlTool: View {
    @Environment(\.satchelSnapshot) private var snapshot
    @State private var lines: [DisplayModeLine] = []
    @State private var brightness: Float?
    @State private var original: Float?
    @State private var slider: Double = 0.5
    @State private var message = "Reading this display…"
    @State private var changed = false

    var body: some View {
        ToolPage(tool: ToolRegistry.definition(.displayControl)) {
            Text("Modes are listed so you can see what the Mac reports. Resolution stays in System Settings, so a click here cannot blank the screen. Brightness changes only when the display exposes a control, and Restore puts the previous value back.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if lines.isEmpty {
                Text(message).font(.callout).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(lines) { line in
                        HStack {
                            Text(line.text)
                                .font(.body)
                                .lineLimit(1)
                            Spacer()
                            if line.current {
                                Text("Current")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Palette.accent)
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
            }
            if brightness != nil {
                HStack {
                    Text("Brightness")
                    Slider(value: $slider, in: 0...1)
                }
                HStack {
                    PrimaryButton(title: "Apply", enabled: true) { apply() }
                    Button("Restore") { restore() }
                        .buttonStyle(.borderless)
                        .disabled(!changed)
                }
            } else if !lines.isEmpty {
                Text("This display did not expose a brightness control.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !message.isEmpty, !lines.isEmpty {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear {
            if !snapshot { refresh() }
        }
        .onDisappear { restore() }
    }

    private func refresh() {
        do {
            let reading = try DisplayDesk.read()
            lines = reading.modes
            brightness = reading.brightness
            if let brightness {
                slider = Double(brightness)
                if original == nil { original = brightness }
            }
            message = ""
        } catch {
            message = error.localizedDescription
        }
    }

    private func apply() {
        do {
            if original == nil { original = brightness }
            try DisplayDesk.setBrightness(Float(slider))
            changed = true
            message = "Brightness updated."
            refresh()
        } catch {
            message = error.localizedDescription
        }
    }

    private func restore() {
        guard changed, let original else { return }
        try? DisplayDesk.setBrightness(original)
        changed = false
        slider = Double(original)
    }
}
