import XCTest
@testable import AirClipboard

final class SecurityHardeningTests: XCTestCase {
    func testUnixHTTPDechunkRejectsNegativeAndOverflowSizesWithoutCrashing() {
        XCTAssertThrowsError(try UnixHTTP.dechunk(Data("-1\r\nabc\r\n0\r\n\r\n".utf8)))
        XCTAssertThrowsError(try UnixHTTP.dechunk(Data("7fffffffffffffff\r\nabc\r\n0\r\n\r\n".utf8)))
        XCTAssertThrowsError(try UnixHTTP.dechunk(Data("3\r\nabcXX0\r\n\r\n".utf8)))
        XCTAssertEqual(try UnixHTTP.dechunk(Data("5;ext=1\r\nhello\r\n0\r\n\r\n".utf8)), Data("hello".utf8))
    }

    func testImagePreviewOpenerNeutralizesDangerousExtensions() {
        XCTAssertEqual(
            ImagePreviewOpener.resolvedFilename(filename: "clip.terminal", mime: "image/png"),
            "clip.terminal.png"
        )
        XCTAssertEqual(
            ImagePreviewOpener.resolvedFilename(filename: "trap.inetloc", mime: "image/jpeg"),
            "trap.inetloc.jpg"
        )
    }

    func testFileMetadataHelperRejectsSpoofedVideoExtension() {
        XCTAssertFalse(FileMetadataHelper.isVideo(mime: "video/mp4", filename: "clip.terminal"))
        XCTAssertFalse(FileMetadataHelper.isVideo(mime: "video/quicktime", filename: "run.command"))
        XCTAssertTrue(FileMetadataHelper.isVideo(mime: "video/mp4", filename: "clip.mp4"))

        XCTAssertFalse(FileMetadataHelper.isSafeOpenableFileExtension(for: "payload.terminal"))
        XCTAssertFalse(FileMetadataHelper.isSafeOpenableFileExtension(for: "payload.command"))
        XCTAssertFalse(FileMetadataHelper.isSafeOpenableFileExtension(for: "payload.inetloc"))
        XCTAssertTrue(FileMetadataHelper.isSafeOpenableFileExtension(for: "document.pdf"))
    }

    func testSuggestedFilenameStripsDotfilesTraversalAndBiDiOverrides() {
        XCTAssertEqual(MediaFormatters.suggestedFilename(filename: " .zshrc", mime: "text/plain"), "zshrc")
        XCTAssertEqual(MediaFormatters.suggestedFilename(filename: "../../evil.txt", mime: "text/plain"), "evil.txt")
        let bidi = "report\u{202E}gpj.command"
        XCTAssertFalse(MediaFormatters.suggestedFilename(filename: bidi, mime: "text/plain").contains("\u{202E}"))
        let slashFallback = MediaFormatters.suggestedFilename(filename: "///", mime: "image/png")
        XCTAssertTrue(slashFallback.hasPrefix("airclipboard-"))
    }

    func testPrivateAtomicWriteUses0600Permissions() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ac-priv-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dest = dir.appendingPathComponent("history.json")
        try HistoryStorage.writePrivateAtomic(data: Data("[]".utf8), to: dest)
        let attrs = try FileManager.default.attributesOfItem(atPath: dest.path)
        let perm = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(perm, 0o600)
    }
}
