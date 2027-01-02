import Foundation
import Testing
@testable import AirClipboardKit

struct SecurityTests {
    @Test func messageAndBlobIDValidationRejectsTraversal() {
        #expect(EndpointValidation.isValidMessageID("msg-123_abc.1"))
        #expect(!EndpointValidation.isValidMessageID(""))
        #expect(!EndpointValidation.isValidMessageID(".."))
        #expect(!EndpointValidation.isValidMessageID("../other"))
        #expect(!EndpointValidation.isValidMessageID("a/b"))
        #expect(!EndpointValidation.isValidMessageID("id?foo=1"))

        #expect(EndpointValidation.isValidBlobID("blob_12345678"))
        #expect(!EndpointValidation.isValidBlobID("short"))
        #expect(!EndpointValidation.isValidBlobID("../../etc/passwd"))
        #expect(!EndpointValidation.isValidBlobID("blob.with.dots"))
    }

    @Test func directEndpointValidationBlocksSSRFTargets() {
        let allowed = [
            "http://192.168.1.42:47890",
            "http://10.0.0.5:47890",
            "http://172.16.10.2:47890",
            "http://100.88.12.9:47890",
            "http://macbook.local:47890",
            "http://macbook.tail123.ts.net:47890",
        ]
        for raw in allowed {
            #expect(EndpointValidation.isAllowedDirectEndpointURL(URL(string: raw)!))
        }

        let blocked = [
            "http://127.0.0.1:47890",
            "http://169.254.169.254",
            "https://evil.example.com",
            "http://8.8.8.8:80",
            "http://user:pass@192.168.1.42:47890",
            "http://192.168.1.42:47890/extra",
            "http://192.168.1.42:47890?a=1",
            "ftp://192.168.1.42:21",
        ]
        for raw in blocked {
            #expect(!EndpointValidation.isAllowedDirectEndpointURL(URL(string: raw)!))
        }
    }

    @Test func deleteHistoryItemIgnoresTraversalID() async throws {
        let uri = try PairingURI("airclipboard://pair?v=1&s=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&r=https://relay.example&t=tok")
        let pairing = Pairing(uri: uri, deviceName: "iPhone", senderID: "me")
        let transport = FakeTransport()
        let client = try ClipClient(pairing: pairing, candidates: [], transport: transport)

        try await client.deleteHistoryItem(id: "../../v1/guest/other")
        #expect(transport.requests.isEmpty)
    }

    @Test func downloadBlobRejectsInvalidBlobIDAndUntrustedDirectURLs() async throws {
        let uri = try PairingURI("airclipboard://pair?v=1&s=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&r=https://relay.example")
        let pairing = Pairing(uri: uri, deviceName: "iPhone", senderID: "me")
        let transport = FakeTransport()
        let client = try ClipClient(pairing: pairing, candidates: [], transport: transport)

        await #expect(throws: ClipError.decryptFailed) {
            try await client.downloadBlob(blobID: "../../secret", directURLs: [URL(string: "http://192.168.1.10:47890")!])
        }

        await #expect(throws: ClipError.lanRequired) {
            try await client.downloadBlob(
                blobID: "valid_blob_1234",
                directURLs: [URL(string: "http://169.254.169.254")!, URL(string: "https://evil.example.com")!]
            )
        }
        #expect(transport.requests.isEmpty)
    }

    @Test func mediaStoreDeletesShareFolderAndExcludesFromBackup() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "sec-media-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ClipboardMediaStore(suite: nil, directory: dir, maxTotalBytes: 1024 * 1024)

        let saved = try #require(store.save(Data("hello".utf8), mime: "text/plain", filename: "note.txt"))
        let savedURL = try #require(store.url(for: saved))
        let values = try savedURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)

        let shareURL = try #require(store.shareableURL(for: saved, originalFilename: "note.txt"))
        #expect(FileManager.default.fileExists(atPath: shareURL.path))

        store.delete(saved)
        #expect(!FileManager.default.fileExists(atPath: shareURL.path))
    }

    @Test func thumbnailSanitizerDropsOversizedThumbnails() {
        let valid = Data(repeating: 0xAB, count: 1024).base64EncodedString()
        #expect(EndpointValidation.sanitizedThumbnailBase64(valid) == valid)

        let oversized = Data(repeating: 0xAB, count: 64 * 1024).base64EncodedString()
        #expect(EndpointValidation.sanitizedThumbnailBase64(oversized) == nil)
    }
}
