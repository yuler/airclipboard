import XCTest
@testable import AirClipboard

final class ImagePreviewOpenerTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("airclipboard-preview-tests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    func testResolvedFilenamePreservesExistingExtension() {
        XCTAssertEqual(
            ImagePreviewOpener.resolvedFilename(filename: "diagram.webp", mime: "image/png"),
            "diagram.webp"
        )
    }

    func testResolvedFilenameAppendsExtensionWhenMissing() {
        XCTAssertEqual(
            ImagePreviewOpener.resolvedFilename(filename: "clipboard-shot", mime: "image/jpeg"),
            "clipboard-shot.jpg"
        )
    }

    func testResolvedFilenameFallsBackToTimestampedName() {
        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let name = ImagePreviewOpener.resolvedFilename(filename: nil, mime: "image/png", date: fixedDate)
        XCTAssertTrue(name.hasPrefix("airclipboard-"))
        XCTAssertTrue(name.hasSuffix(".png"))
    }

    func testWriteTemporaryPreviewFileCreatesUniqueFilesWithExactBytes() throws {
        let data1 = Data([0x89, 0x50, 0x4E, 0x47, 0x01])
        let data2 = Data([0x89, 0x50, 0x4E, 0x47, 0x02])

        let first = try ImagePreviewOpener.writeTemporaryPreviewFile(
            data: data1,
            filename: "photo.png",
            mime: "image/png",
            directory: tempDir
        )
        let second = try ImagePreviewOpener.writeTemporaryPreviewFile(
            data: data2,
            filename: "photo.png",
            mime: "image/png",
            directory: tempDir
        )

        XCTAssertEqual(first.lastPathComponent, "photo.png")
        XCTAssertEqual(second.lastPathComponent, "photo (2).png")
        XCTAssertEqual(try Data(contentsOf: first), data1)
        XCTAssertEqual(try Data(contentsOf: second), data2)
    }
}
