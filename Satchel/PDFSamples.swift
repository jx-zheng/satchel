import AppKit
import PDFKit

enum PDFSamples {
    @MainActor
    static func write(to directory: URL) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        await WebPDFSession.shared.prewarm()

        let book = directory.appendingPathComponent("sheet.xlsx")
        try OfficeDocs.makeWorkbook(cells: [["Revenue", "42"]], to: book)
        let excel = try await OfficeDocs.excel(url: book, progress: { _ in })
        try replaceItem(at: directory.appendingPathComponent("excel.pdf"), with: excel)

        let notes = directory.appendingPathComponent("notes.txt")
        try "Hello from a text file.\n".write(to: notes, atomically: true, encoding: .utf8)
        let markdown = try await PDFJobs.markdown("# Hello\n\nA note about Satchel.", nextTo: notes)
        try replaceItem(at: directory.appendingPathComponent("markdown.pdf"), with: markdown)

        let webFolder = directory.appendingPathComponent("web", isDirectory: true)
        try FileManager.default.createDirectory(at: webFolder, withIntermediateDirectories: true)
        let webpage = try await WebProbe.pdf(
            html: "<html><body><h1>Satchel page</h1><p>local only</p></body></html>",
            in: webFolder
        )
        try replaceItem(at: directory.appendingPathComponent("webpage.pdf"), with: webpage)
    }

    @MainActor
    static func compare(baseline: URL, current: URL, reportDirectory: URL) throws {
        try FileManager.default.createDirectory(at: reportDirectory, withIntermediateDirectories: true)
        let names = ["excel", "markdown", "webpage"]
        var lines: [String] = []
        var failed = false
        for name in names {
            let left = baseline.appendingPathComponent("\(name).pdf")
            let right = current.appendingPathComponent("\(name).pdf")
            let outcome = try compareOne(name: name, left: left, right: right, directory: reportDirectory)
            lines.append(outcome.line)
            if !outcome.passed { failed = true }
        }
        let report = lines.joined(separator: "\n") + "\n"
        try report.write(to: reportDirectory.appendingPathComponent("pdf-equiv.txt"), atomically: true, encoding: .utf8)
        fputs(report, stderr)
        if failed {
            throw ToolError(message: "PDF output differs from the permission-branch renderer")
        }
    }

    private struct Outcome {
        var passed: Bool
        var line: String
    }

    private static func compareOne(name: String, left: URL, right: URL, directory: URL) throws -> Outcome {
        guard let baseDoc = PDFDocument(url: left), let newDoc = PDFDocument(url: right) else {
            return Outcome(passed: false, line: "\(name) FAIL missing pdf")
        }
        let baseBytes = (try? Data(contentsOf: left).count) ?? 0
        let newBytes = (try? Data(contentsOf: right).count) ?? 0
        guard baseDoc.pageCount == newDoc.pageCount, baseDoc.pageCount > 0 else {
            return Outcome(
                passed: false,
                line: "\(name) FAIL pages \(baseDoc.pageCount) vs \(newDoc.pageCount) bytes \(baseBytes) vs \(newBytes)"
            )
        }
        var worstMean = 0.0
        var worstMax = 0
        for index in 0..<baseDoc.pageCount {
            guard let basePage = baseDoc.page(at: index), let newPage = newDoc.page(at: index) else {
                return Outcome(passed: false, line: "\(name) FAIL missing page \(index)")
            }
            let baseBox = basePage.bounds(for: .mediaBox)
            let newBox = newPage.bounds(for: .mediaBox)
            guard abs(baseBox.width - newBox.width) < 0.5, abs(baseBox.height - newBox.height) < 0.5 else {
                return Outcome(
                    passed: false,
                    line: "\(name) FAIL page size \(baseBox.width)x\(baseBox.height) vs \(newBox.width)x\(newBox.height)"
                )
            }
            let baseImage = try raster(basePage, box: baseBox)
            let newImage = try raster(newPage, box: newBox)
            try writePNG(baseImage, to: directory.appendingPathComponent("\(name)-pr3-page\(index).png"))
            try writePNG(newImage, to: directory.appendingPathComponent("\(name)-current-page\(index).png"))
            let delta = pixelDelta(baseImage, newImage)
            let ink = darkPixelFraction(baseImage)
            if ink < 0.002 {
                return Outcome(passed: false, line: "\(name) FAIL page \(index) raster is blank")
            }
            worstMean = max(worstMean, delta.mean)
            worstMax = max(worstMax, delta.max)
        }
        let passed = worstMean <= 4.0 && worstMax <= 48
        let mark = passed ? "PASS" : "FAIL"
        return Outcome(
            passed: passed,
            line: "\(name) \(mark) pages \(baseDoc.pageCount) bytes \(baseBytes) vs \(newBytes) meanDelta \(String(format: "%.3f", worstMean)) maxDelta \(worstMax)"
        )
    }

    private static func raster(_ page: PDFPage, box: CGRect) throws -> NSBitmapImageRep {
        let scale: CGFloat = 2
        let width = max(1, Int((box.width * scale).rounded()))
        let height = max(1, Int((box.height * scale).rounded()))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw ToolError(message: "Could not allocate a PDF raster.")
        }
        rep.size = NSSize(width: box.width, height: box.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: rep.size).fill()
        page.draw(with: .mediaBox, to: NSGraphicsContext.current!.cgContext)
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func pixelDelta(_ left: NSBitmapImageRep, _ right: NSBitmapImageRep) -> (mean: Double, max: Int) {
        guard left.pixelsWide == right.pixelsWide,
              left.pixelsHigh == right.pixelsHigh,
              let a = left.bitmapData,
              let b = right.bitmapData else {
            return (999, 255)
        }
        let count = left.pixelsWide * left.pixelsHigh
        let stride = left.samplesPerPixel
        var total = 0.0
        var peak = 0
        for index in 0..<count {
            let offset = index * stride
            for channel in 0..<min(3, stride) {
                let delta = abs(Int(a[offset + channel]) - Int(b[offset + channel]))
                total += Double(delta)
                peak = max(peak, delta)
            }
        }
        let channels = Double(count * min(3, stride))
        return (channels > 0 ? total / channels : 999, peak)
    }

    private static func darkPixelFraction(_ image: NSBitmapImageRep) -> Double {
        guard let data = image.bitmapData else { return 0 }
        let count = image.pixelsWide * image.pixelsHigh
        let stride = image.samplesPerPixel
        var dark = 0
        for index in 0..<count {
            let offset = index * stride
            let red = Int(data[offset])
            let green = stride > 1 ? Int(data[offset + 1]) : red
            let blue = stride > 2 ? Int(data[offset + 2]) : red
            if red < 245 || green < 245 || blue < 245 { dark += 1 }
        }
        return count > 0 ? Double(dark) / Double(count) : 0
    }

    private static func writePNG(_ rep: NSBitmapImageRep, to url: URL) throws {
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw ToolError(message: "Could not encode \(url.lastPathComponent).")
        }
        try data.write(to: url)
    }

    private static func replaceItem(at destination: URL, with source: URL) throws {
        if source.standardizedFileURL == destination.standardizedFileURL { return }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: source, to: destination)
    }
}
