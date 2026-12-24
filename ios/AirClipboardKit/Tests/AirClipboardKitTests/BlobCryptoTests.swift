import CryptoKit
import Foundation
import Testing
@testable import AirClipboardKit

struct BlobCryptoTests {
    private let encKey = SymmetricKey(size: .bits256)
    private let channelID = "chan_test_1234567890"
    private let blobID = "blob_abcdef123456"

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "airclipboard-blobcrypto-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func roundTripSingleAndMultiChunkFiles() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 1. Small single-chunk file
        let smallPlain = Data("Hello ACBL v1 streaming blob!".utf8)
        let smallSrc = dir.appending(path: "small.bin")
        let smallEnc = dir.appending(path: "small.acbl")
        let smallOut = dir.appending(path: "small.out")
        try smallPlain.write(to: smallSrc)

        let encLen = try BlobCrypto.encryptFile(
            at: smallSrc, to: smallEnc, encKey: encKey, channelID: channelID, blobID: blobID
        )
        #expect(encLen == Int64(smallPlain.count))

        let decLen = try BlobCrypto.decryptFile(
            at: smallEnc, to: smallOut, encKey: encKey, channelID: channelID, blobID: blobID
        )
        #expect(decLen == Int64(smallPlain.count))
        #expect(try Data(contentsOf: smallOut) == smallPlain)

        // 2. Multi-chunk file (2.5 MiB with default 1 MiB chunks -> 3 chunks)
        var multiPlain = Data(count: 2 * 1_048_576 + 524_288)
        multiPlain.withUnsafeMutableBytes { buf in
            for i in 0..<buf.count {
                buf[i] = UInt8((i * 31 + 7) & 0xFF)
            }
        }
        let multiSrc = dir.appending(path: "multi.bin")
        let multiEnc = dir.appending(path: "multi.acbl")
        let multiOut = dir.appending(path: "multi.out")
        try multiPlain.write(to: multiSrc)

        let multiEncLen = try BlobCrypto.encryptFile(
            at: multiSrc, to: multiEnc, encKey: encKey, channelID: channelID, blobID: blobID
        )
        #expect(multiEncLen == Int64(multiPlain.count))

        let multiDecLen = try BlobCrypto.decryptFile(
            at: multiEnc, to: multiOut, encKey: encKey, channelID: channelID, blobID: blobID
        )
        #expect(multiDecLen == Int64(multiPlain.count))
        #expect(try Data(contentsOf: multiOut) == multiPlain)
    }

    @Test func wireHeaderAndChunkFramingMatchProtocolSpec() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let plain = Data(repeating: 0xAB, count: 25)
        let src = dir.appending(path: "src.bin")
        let enc = dir.appending(path: "enc.acbl")
        try plain.write(to: src)

        // Chunk size 10 -> 3 chunks: 10 (flag 0x00), 10 (flag 0x00), 5 (flag 0x01)
        _ = try BlobCrypto.encryptFile(
            at: src, to: enc, encKey: encKey, channelID: channelID, blobID: blobID, chunkSize: 10
        )

        let raw = try Data(contentsOf: enc)
        // Header: "ACBL" + 0x01 + 0x00 0x00 0x00
        #expect(Array(raw.prefix(8)) == [0x41, 0x43, 0x42, 0x4C, 0x01, 0x00, 0x00, 0x00])

        var offset = 8
        let expectedSizes = [10, 10, 5]
        for (i, expectedPlainLen) in expectedSizes.enumerated() {
            let chunkIndex = UInt32(raw[offset]) << 24 | UInt32(raw[offset + 1]) << 16
                | UInt32(raw[offset + 2]) << 8 | UInt32(raw[offset + 3])
            #expect(chunkIndex == UInt32(i))
            let flags = raw[offset + 4]
            let expectedFlags: UInt8 = (i == expectedSizes.count - 1) ? 0x01 : 0x00
            #expect(flags == expectedFlags)

            let nonce = raw[(offset + 5)..<(offset + 17)]
            let cipherLen = Int(
                UInt32(raw[offset + 17]) << 24 | UInt32(raw[offset + 18]) << 16
                | UInt32(raw[offset + 19]) << 8 | UInt32(raw[offset + 20])
            )
            #expect(cipherLen == expectedPlainLen + 16)

            let cipherAndTag = raw[(offset + 21)..<(offset + 21 + cipherLen)]
            let gcmNonce = try AES.GCM.Nonce(data: nonce)
            let box = try AES.GCM.SealedBox(
                nonce: gcmNonce,
                ciphertext: cipherAndTag.dropLast(16),
                tag: cipherAndTag.suffix(16)
            )
            let aad = Data("v1-blob:\(channelID):\(blobID):\(i):\(expectedFlags)".utf8)
            let opened = try AES.GCM.open(box, using: encKey, authenticating: aad)
            #expect(opened == Data(repeating: 0xAB, count: expectedPlainLen))
            offset += 21 + cipherLen
        }
        #expect(offset == raw.count)
    }

    @Test func rejectsWrongKeyChannelBlobTamperingTruncationAndTrailingBytes() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let plain = Data("Sensitive video frame payload 1234567890".utf8)
        let src = dir.appending(path: "src.bin")
        let enc = dir.appending(path: "enc.acbl")
        let out = dir.appending(path: "out.bin")
        try plain.write(to: src)

        _ = try BlobCrypto.encryptFile(
            at: src, to: enc, encKey: encKey, channelID: channelID, blobID: blobID, chunkSize: 16
        )

        // Wrong key
        #expect(throws: ClipError.decryptFailed) {
            try BlobCrypto.decryptFile(
                at: enc, to: out, encKey: SymmetricKey(size: .bits256), channelID: channelID, blobID: blobID
            )
        }
        #expect(!FileManager.default.fileExists(atPath: out.path))

        // Wrong channelID
        #expect(throws: ClipError.decryptFailed) {
            try BlobCrypto.decryptFile(
                at: enc, to: out, encKey: encKey, channelID: "wrong-channel", blobID: blobID
            )
        }

        // Wrong blobID
        #expect(throws: ClipError.decryptFailed) {
            try BlobCrypto.decryptFile(
                at: enc, to: out, encKey: encKey, channelID: channelID, blobID: "wrong-blob"
            )
        }

        // Tampered ciphertext byte
        var tampered = try Data(contentsOf: enc)
        tampered[tampered.count - 5] ^= 0xFF
        let tamperedURL = dir.appending(path: "tampered.acbl")
        try tampered.write(to: tamperedURL)
        #expect(throws: ClipError.decryptFailed) {
            try BlobCrypto.decryptFile(
                at: tamperedURL, to: out, encKey: encKey, channelID: channelID, blobID: blobID
            )
        }

        // Trailing bytes after final chunk
        var trailing = try Data(contentsOf: enc)
        trailing.append(contentsOf: [0x00, 0x01])
        let trailingURL = dir.appending(path: "trailing.acbl")
        try trailing.write(to: trailingURL)
        #expect(throws: ClipError.decryptFailed) {
            try BlobCrypto.decryptFile(
                at: trailingURL, to: out, encKey: encKey, channelID: channelID, blobID: blobID
            )
        }

        // Truncated (drop final chunk)
        let truncated = try Data(contentsOf: enc).prefix(8 + 21 + 16 + 16)
        let truncatedURL = dir.appending(path: "truncated.acbl")
        try Data(truncated).write(to: truncatedURL)
        #expect(throws: ClipError.decryptFailed) {
            try BlobCrypto.decryptFile(
                at: truncatedURL, to: out, encKey: encKey, channelID: channelID, blobID: blobID
            )
        }

        // Unsupported version
        var badVersion = try Data(contentsOf: enc)
        badVersion[4] = 0x02
        let badVersionURL = dir.appending(path: "badver.acbl")
        try badVersion.write(to: badVersionURL)
        #expect(throws: ClipError.unsupportedVersion) {
            try BlobCrypto.decryptFile(
                at: badVersionURL, to: out, encKey: encKey, channelID: channelID, blobID: blobID
            )
        }

        // Empty source file on encrypt
        let emptySrc = dir.appending(path: "empty.bin")
        try Data().write(to: emptySrc)
        #expect(throws: ClipError.emptyText) {
            try BlobCrypto.encryptFile(
                at: emptySrc, to: enc, encKey: encKey, channelID: channelID, blobID: blobID
            )
        }
    }
}
