import CryptoKit
import Foundation
import Testing
@testable import AirClipboardKit

/// Runs spec/crypto-test-vectors.json, shared with the Go CLI and the guest web page.
struct CryptoVectorTests {
    struct Vectors: Decodable {
        let main_channel_vectors: [Main]
        let guest_channel_vectors: [Guest]
    }

    struct Main: Decodable {
        let name, master_secret_hex, master_secret_b64url, expected_channel_id, expected_enc_key_hex: String
        let nonce_hex, nonce_b64url, aad, plaintext_json, expected_ciphertext_b64url: String
        let envelope: WireEnvelope
    }

    struct Guest: Decodable {
        let name, guest_channel, guest_key_hex, guest_key_b64url, nonce_hex, aad: String
        let plaintext_json, expected_ciphertext_b64url: String
        let envelope: WireEnvelope
    }

    static let vectors: Vectors = {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent().appending(path: "../../../../spec/crypto-test-vectors.json")
        return try! JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }()

    static func hex(_ s: String) -> Data {
        var data = Data()
        var i = s.startIndex
        while i < s.endIndex {
            let j = s.index(i, offsetBy: 2)
            data.append(UInt8(s[i..<j], radix: 16)!)
            i = j
        }
        return data
    }

    @Test(arguments: vectors.main_channel_vectors.map(\.name))
    func mainChannel(name: String) throws {
        let v = Self.vectors.main_channel_vectors.first { $0.name == name }!
        let secret = Self.hex(v.master_secret_hex)
        #expect(Base64URL.encode(secret) == v.master_secret_b64url)
        #expect(Base64URL.decode(v.master_secret_b64url) == secret)

        let keys = try ChannelKeys(masterSecret: secret)
        #expect(keys.channelID == v.expected_channel_id)
        #expect(keys.encKey.withUnsafeBytes { Data($0) } == Self.hex(v.expected_enc_key_hex))
        #expect(keys.aad == Data(v.aad.utf8))

        let sealed = try WireEnvelope.seal(
            plaintext: Data(v.plaintext_json.utf8), keys: keys, senderID: v.envelope.senderID,
            id: v.envelope.id, nonce: AES.GCM.Nonce(data: Self.hex(v.nonce_hex)))
        #expect(sealed == v.envelope)
        #expect(sealed.ciphertext == v.expected_ciphertext_b64url)
        #expect(sealed.nonce == v.nonce_b64url)

        #expect(try v.envelope.openPlaintext(keys: keys) == Data(v.plaintext_json.utf8))
        let payload = try v.envelope.open(keys: keys)
        let expected = try JSONDecoder().decode(ClipboardPayload.self, from: Data(v.plaintext_json.utf8))
        #expect(payload == expected)
    }

    @Test(arguments: vectors.guest_channel_vectors.map(\.name))
    func guestChannel(name: String) throws {
        let v = Self.vectors.guest_channel_vectors.first { $0.name == name }!
        let key = Self.hex(v.guest_key_hex)
        #expect(Base64URL.decode(v.guest_key_b64url) == key)
        let keys = ChannelKeys(guestChannel: v.guest_channel, guestKey: key)
        #expect(keys.aad == Data(v.aad.utf8))

        let sealed = try WireEnvelope.seal(
            plaintext: Data(v.plaintext_json.utf8), keys: keys, senderID: v.envelope.senderID,
            id: v.envelope.id, nonce: AES.GCM.Nonce(data: Self.hex(v.nonce_hex)))
        #expect(sealed == v.envelope)
        #expect(try v.envelope.openPlaintext(keys: keys) == Data(v.plaintext_json.utf8))
    }

    @Test func tamperedCiphertextFails() throws {
        let v = Self.vectors.main_channel_vectors[0]
        let keys = try ChannelKeys(masterSecret: Self.hex(v.master_secret_hex))
        var env = v.envelope
        env.senderID = "x"
        #expect(try env.open(keys: keys).text.isEmpty == false) // sender_id is not authenticated
        env.ciphertext = "A" + env.ciphertext.dropFirst()
        #expect(throws: ClipError.decryptFailed) { try env.open(keys: keys) }
        let other = try ChannelKeys(masterSecret: Data(repeating: 7, count: 32))
        #expect(throws: ClipError.decryptFailed) { try v.envelope.open(keys: other) }
    }

    @Test func roundTripPayload() throws {
        let keys = try ChannelKeys(masterSecret: Data(repeating: 1, count: 32))
        let p = ClipboardPayload(text: "https://example.com/a?b=1 验证码", sender: "iPhone 16", ts: 1_700_000_000)
        let env = try WireEnvelope.seal(p, keys: keys, senderID: "sid")
        #expect(env.v == 1)
        #expect(try env.open(keys: keys) == p)
    }

    @Test func base64URLRejectsInvalid() {
        #expect(Base64URL.decode("ab+c") == nil)
        #expect(Base64URL.decode("abc=") == nil)
        #expect(Base64URL.decode("a") == nil)
        #expect(Base64URL.decode("") == Data())
    }
}
