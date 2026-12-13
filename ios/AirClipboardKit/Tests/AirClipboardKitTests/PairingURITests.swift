import Foundation
import Testing
@testable import AirClipboardKit

struct PairingURITests {
    let secret = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"

    @Test func parsesGoEncodedURI() throws {
        // Shape produced by cli/internal/config PairingURI() (url.Values.Encode sorts keys).
        let raw = "airclipboard://pair?d=http%3A%2F%2F192.168.1.42%3A47890&d=http%3A%2F%2F100.88.12.9%3A47890%2F"
            + "&r=https%3A%2F%2Frelay.example.com%2F&s=\(secret)&t=tok%2B1&v=1"
        let uri = try PairingURI(raw)
        #expect(uri.masterSecret.count == 32)
        #expect(uri.relayURL.absoluteString == "https://relay.example.com")
        #expect(uri.relayToken == "tok+1")
        #expect(uri.directEndpoints.map(\.absoluteString) == ["http://192.168.1.42:47890", "http://100.88.12.9:47890"])
        #expect(uri.directEndpoints.map(DirectKind.init) == [.lan, .tailscale])
    }

    @Test func minimalURI() throws {
        let uri = try PairingURI("  airclipboard://pair?v=1&s=\(secret)&r=https://r.example  ")
        #expect(uri.relayToken == nil)
        #expect(uri.directEndpoints.isEmpty)
    }

    @Test func rejectsBadInput() {
        #expect(throws: ClipError.invalidPairingURI) { try PairingURI("https://pair?v=1&s=\(secret)&r=https://r") }
        #expect(throws: ClipError.invalidPairingURI) { try PairingURI("airclipboard://guest?v=1&s=\(secret)&r=https://r") }
        #expect(throws: ClipError.unsupportedVersion) { try PairingURI("airclipboard://pair?v=2&s=\(secret)&r=https://r") }
        #expect(throws: ClipError.invalidMasterSecret) { try PairingURI("airclipboard://pair?v=1&s=AAEC&r=https://r") }
        #expect(throws: ClipError.invalidPairingURI) { try PairingURI("airclipboard://pair?v=1&s=\(secret)") }
        #expect(throws: ClipError.invalidPairingURI) { try PairingURI("airclipboard://pair?v=1&s=\(secret)&r=ftp://r") }
    }

    @Test func directKind() {
        #expect(DirectKind(URL(string: "http://100.64.0.1:1")!) == .tailscale)
        #expect(DirectKind(URL(string: "http://100.127.255.1:1")!) == .tailscale)
        #expect(DirectKind(URL(string: "http://100.128.0.1:1")!) == .lan)
        #expect(DirectKind(URL(string: "http://mac.tail1234.ts.net:1")!) == .tailscale)
        #expect(DirectKind(URL(string: "http://mac.local:1")!) == .lan)
    }

    @Test func pairingCodableAndCandidates() throws {
        let uri = try PairingURI("airclipboard://pair?v=1&s=\(secret)&r=https://r.example&d=http://10.0.0.2:47890")
        let pairing = Pairing(uri: uri, deviceName: "iPhone 16")
        #expect(pairing.senderID.count == 11)
        let decoded = try JSONDecoder().decode(Pairing.self, from: JSONEncoder().encode(pairing))
        #expect(decoded == pairing)

        let cache = EndpointCache(suite: "airclipboardkit-tests-\(UUID())")
        cache.save([URL(string: "http://10.0.0.2:47890")!, URL(string: "http://10.0.0.3:47890")!])
        #expect(cache.candidates(for: pairing).map(\.absoluteString) == ["http://10.0.0.2:47890", "http://10.0.0.3:47890"])
        cache.clear()
        #expect(cache.load().isEmpty)
    }

    @Test func parsesHostNameAndRegistryMultiDevice() throws {
        let uri1 = try PairingURI("airclipboard://pair?v=1&s=\(secret)&r=http://192.168.1.10:47891&d=http://192.168.1.10:47890&n=Home%20Mac")
        #expect(uri1.hostName == "Home Mac")

        let secret2 = "BBECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
        let uri2 = try PairingURI("airclipboard://pair?v=1&s=\(secret2)&r=http://10.0.0.5:47891&n=Work%20Mac")

        var reg = PairingRegistry()
        let p1 = Pairing(uri: uri1, deviceName: "iPhone 16")
        let p2 = Pairing(uri: uri2, deviceName: "iPhone 16")

        reg.upsert(p1)
        reg.upsert(p2)
        #expect(reg.items.count == 2)
        #expect(reg.active?.displayName == "Work Mac")

        reg.select(id: p1.id)
        #expect(reg.active?.displayName == "Home Mac")

        reg.rename(id: p1.id, to: "Studio Mac")
        #expect(reg.active?.displayName == "Studio Mac")

        reg.remove(id: p1.id)
        #expect(reg.items.count == 1)
        #expect(reg.active?.displayName == "Work Mac")
    }
}
