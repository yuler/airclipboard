import CryptoKit
import Foundation

/// Streaming chunked AES-256-GCM encryption/decryption for `ACBL` v1 LAN direct blobs (PROTOCOL.md §5.1).
public enum BlobCrypto {
    public static let magic: [UInt8] = [0x41, 0x43, 0x42, 0x4C] // "ACBL"
    public static let version: UInt8 = 0x01
    public static let headerSize = 8
    public static let defaultChunkSize = 1_048_576 // 1 MiB
    public static let maxPlainSize = 104_857_600   // 100 MiB
    public static let nonceSize = 12
    public static let tagSize = 16
    public static let flagIntermediate: UInt8 = 0x00
    public static let flagFinal: UInt8 = 0x01
    public static let maxCipherChunkSize = defaultChunkSize + tagSize

    /// Builds the per-chunk AAD: UTF-8 of `v1-blob:<channel_id>:<blob_id>:<chunk_index>:<flags>`.
    public static func chunkAAD(channelID: String, blobID: String, chunkIndex: UInt32, flags: UInt8) -> Data {
        Data("v1-blob:\(channelID):\(blobID):\(chunkIndex):\(flags)".utf8)
    }

    /// Streams `sourceURL` into an `ACBL` v1 encrypted file at `destURL`.
    /// Returns the total plaintext byte count.
    @discardableResult
    public static func encryptFile(
        at sourceURL: URL,
        to destURL: URL,
        encKey: SymmetricKey,
        channelID: String,
        blobID: String,
        chunkSize: Int = defaultChunkSize
    ) throws -> Int64 {
        let effectiveChunkSize = max(1, min(chunkSize, defaultChunkSize))
        let reader = try FileHandle(forReadingFrom: sourceURL)
        defer { try? reader.close() }

        let fm = FileManager.default
        if fm.fileExists(atPath: destURL.path) {
            try fm.removeItem(at: destURL)
        }
        guard fm.createFile(atPath: destURL.path, contents: nil) else {
            throw ClipError.network("Failed to create encrypted blob file")
        }

        do {
            let writer = try FileHandle(forWritingTo: destURL)
            defer { try? writer.close() }

            var current = try readUpTo(reader, count: effectiveChunkSize)
            if current.isEmpty {
                throw ClipError.emptyText
            }

            // Write 8-byte header: "ACBL" + 0x01 + 0x00 0x00 0x00
            let header = Data(magic + [version, 0x00, 0x00, 0x00])
            try writer.write(contentsOf: header)

            var chunkIndex: UInt32 = 0
            var totalPlain: Int64 = 0

            while true {
                totalPlain += Int64(current.count)
                if totalPlain > Int64(maxPlainSize) {
                    throw ClipError.tooLarge(bytes: Int(min(totalPlain, Int64(Int.max))))
                }

                let next = try readUpTo(reader, count: effectiveChunkSize)
                let flags: UInt8 = next.isEmpty ? flagFinal : flagIntermediate

                let nonce = AES.GCM.Nonce()
                let aad = chunkAAD(channelID: channelID, blobID: blobID, chunkIndex: chunkIndex, flags: flags)
                let sealed = try AES.GCM.seal(current, using: encKey, nonce: nonce, authenticating: aad)
                let cipherAndTag = sealed.ciphertext + sealed.tag

                var frameHeader = Data()
                frameHeader.reserveCapacity(4 + 1 + nonceSize + 4)
                appendUInt32BE(&frameHeader, chunkIndex)
                frameHeader.append(flags)
                frameHeader.append(contentsOf: nonce)
                appendUInt32BE(&frameHeader, UInt32(cipherAndTag.count))

                try writer.write(contentsOf: frameHeader)
                try writer.write(contentsOf: cipherAndTag)

                if next.isEmpty {
                    break
                }
                current = next
                chunkIndex &+= 1
            }

            return totalPlain
        } catch {
            try? fm.removeItem(at: destURL)
            throw error
        }
    }

    /// Streams and verifies an `ACBL` v1 encrypted file at `sourceURL`, writing plaintext to `destURL`.
    /// Removes any partial output on failure. Returns the total plaintext byte count.
    @discardableResult
    public static func decryptFile(
        at sourceURL: URL,
        to destURL: URL,
        encKey: SymmetricKey,
        channelID: String,
        blobID: String
    ) throws -> Int64 {
        let reader = try FileHandle(forReadingFrom: sourceURL)
        defer { try? reader.close() }

        let fm = FileManager.default
        if fm.fileExists(atPath: destURL.path) {
            try fm.removeItem(at: destURL)
        }
        guard fm.createFile(atPath: destURL.path, contents: nil) else {
            throw ClipError.network("Failed to create decrypted blob file")
        }

        do {
            let writer = try FileHandle(forWritingTo: destURL)
            defer { try? writer.close() }

            guard let header = try readExact(reader, count: headerSize) else {
                throw ClipError.decryptFailed
            }
            let headerBytes = [UInt8](header)
            guard Array(headerBytes[0..<4]) == magic else {
                throw ClipError.decryptFailed
            }
            guard headerBytes[4] == version else {
                throw ClipError.unsupportedVersion
            }
            guard headerBytes[5] == 0x00, headerBytes[6] == 0x00, headerBytes[7] == 0x00 else {
                throw ClipError.decryptFailed
            }

            var expectedIndex: UInt32 = 0
            var totalPlain: Int64 = 0
            var sawFinal = false
            let chunkHeaderLen = 4 + 1 + nonceSize + 4

            while let chunkHeader = try readExactOrEOF(reader, count: chunkHeaderLen) {
                if sawFinal {
                    // Trailing bytes after final chunk are forbidden.
                    throw ClipError.decryptFailed
                }

                let index = readUInt32BE(chunkHeader, offset: 0)
                guard index == expectedIndex else {
                    throw ClipError.decryptFailed
                }

                let flags = chunkHeader[chunkHeader.startIndex + 4]
                guard flags == flagIntermediate || flags == flagFinal else {
                    throw ClipError.decryptFailed
                }

                let nonceStart = chunkHeader.startIndex + 5
                let nonceData = chunkHeader[nonceStart..<(nonceStart + nonceSize)]
                let cipherLen = Int(readUInt32BE(chunkHeader, offset: 5 + nonceSize))
                guard cipherLen >= tagSize, cipherLen <= maxCipherChunkSize else {
                    throw ClipError.decryptFailed
                }

                guard let cipherAndTag = try readExact(reader, count: cipherLen) else {
                    throw ClipError.decryptFailed
                }

                let gcmNonce: AES.GCM.Nonce
                let box: AES.GCM.SealedBox
                let plain: Data
                do {
                    gcmNonce = try AES.GCM.Nonce(data: nonceData)
                    let ciphertext = cipherAndTag.dropLast(tagSize)
                    let tag = cipherAndTag.suffix(tagSize)
                    box = try AES.GCM.SealedBox(nonce: gcmNonce, ciphertext: ciphertext, tag: tag)
                    let aad = chunkAAD(channelID: channelID, blobID: blobID, chunkIndex: index, flags: flags)
                    plain = try AES.GCM.open(box, using: encKey, authenticating: aad)
                } catch {
                    throw ClipError.decryptFailed
                }

                totalPlain += Int64(plain.count)
                if totalPlain > Int64(maxPlainSize) {
                    throw ClipError.tooLarge(bytes: Int(min(totalPlain, Int64(Int.max))))
                }

                if !plain.isEmpty {
                    try writer.write(contentsOf: plain)
                }

                if flags == flagFinal {
                    sawFinal = true
                } else {
                    expectedIndex &+= 1
                }
            }

            guard sawFinal, totalPlain >= 1 else {
                throw ClipError.decryptFailed
            }
            return totalPlain
        } catch {
            try? fm.removeItem(at: destURL)
            throw error
        }
    }

    // MARK: Binary I/O Helpers

    private static func readUpTo(_ handle: FileHandle, count: Int) throws -> Data {
        var buffer = Data()
        while buffer.count < count {
            guard let chunk = try handle.read(upToCount: count - buffer.count), !chunk.isEmpty else {
                break
            }
            buffer.append(chunk)
        }
        return buffer
    }

    private static func readExact(_ handle: FileHandle, count: Int) throws -> Data? {
        let data = try readUpTo(handle, count: count)
        return data.count == count ? data : nil
    }

    /// Returns `nil` only when EOF is reached cleanly at 0 bytes; throws `decryptFailed` on partial read.
    private static func readExactOrEOF(_ handle: FileHandle, count: Int) throws -> Data? {
        let data = try readUpTo(handle, count: count)
        if data.isEmpty { return nil }
        guard data.count == count else { throw ClipError.decryptFailed }
        return data
    }

    private static func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
        var be = value.bigEndian
        withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
    }

    private static func readUInt32BE(_ data: Data, offset: Int) -> UInt32 {
        let base = data.startIndex + offset
        let b0 = UInt32(data[base]) << 24
        let b1 = UInt32(data[base + 1]) << 16
        let b2 = UInt32(data[base + 2]) << 8
        let b3 = UInt32(data[base + 3])
        return b0 | b1 | b2 | b3
    }
}
