import XCTest
@testable import SatchelCore

final class QRPreviewTests: XCTestCase {
    @MainActor
    func testChangingTextChangesThePayloadAndDebouncePublishesIt() async {
        let model = QRPreviewModel(text: "")
        model.debounceNanoseconds = 40_000_000
        XCTAssertNil(model.payload)

        model.update("https://en.wikipedia.org", immediate: false)
        model.update("https://en.wikpedia.org", immediate: false)
        try? await Task.sleep(nanoseconds: 120_000_000)
        let typed = model.payload
        XCTAssertEqual(typed?.text, "https://en.wikpedia.org")
        XCTAssertEqual(typed?.bytes, Data("https://en.wikpedia.org".utf8))

        model.update("https://example.com", immediate: true)
        let submitted = model.payload
        XCTAssertEqual(submitted?.text, "https://example.com")
        XCTAssertNotEqual(
            Digests.sha256Hex(submitted?.bytes ?? Data()),
            Digests.sha256Hex(typed?.bytes ?? Data())
        )

        model.update("   ", immediate: false)
        XCTAssertNil(model.payload)
    }

    func testExportScaleReaches512OnAModuleGrid() {
        let modules = 35
        let factor = QRExport.factor(moduleCountIncludingQuietZone: modules)
        let pixels = modules * factor
        XCTAssertGreaterThanOrEqual(pixels, 512)
        XCTAssertEqual(pixels % modules, 0)
        XCTAssertEqual(factor, 15)
        XCTAssertLessThan((factor - 1) * modules, 512)
    }

    func testQRFramesDoNotIntersect() {
        let frames = QRLayout.frames(contentWidth: 664)
        XCTAssertTrue(QRLayout.isSeparated(frames))
        XCTAssertEqual(frames.preview.width, QRLayout.previewMax)
        XCTAssertEqual(frames.preview.width, frames.preview.height)
        XCTAssertGreaterThan(frames.preview.y, frames.field.y + frames.field.height)
        XCTAssertGreaterThan(frames.button.y, frames.preview.y + frames.preview.height)
        XCTAssertGreaterThan(frames.drop.y, frames.button.y + frames.button.height)
        XCTAssertEqual(frames.preview.x, (664 - QRLayout.previewMax) / 2, accuracy: 0.001)
    }
}
