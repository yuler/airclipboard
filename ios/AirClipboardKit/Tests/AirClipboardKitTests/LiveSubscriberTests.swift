import Foundation
import Testing
@testable import AirClipboardKit

struct LiveSubscriberTests {
    let lan = URL(string: "http://192.168.1.42:47890")!
    let lanTLS = URL(string: "https://desktop.local:47890")!
    let ts = URL(string: "http://100.88.12.9:47890")!
    let pairing: Pairing
    let keys: ChannelKeys

    init() throws {
        let uri = try PairingURI("airclipboard://pair?v=1&s=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&r=https://relay.example&t=secret-tok")
        pairing = Pairing(uri: uri, deviceName: "iPhone", senderID: "me")
        keys = try pairing.keys()
    }

    @Test func webSocketURLConvertsSchemesAndPaths() {
        let wsLAN = LiveSubscriber.webSocketURL(from: lan, path: "/ws")
        #expect(wsLAN?.absoluteString == "ws://192.168.1.42:47890/ws")

        let wssLAN = LiveSubscriber.webSocketURL(from: lanTLS, path: "/ws")
        #expect(wssLAN?.absoluteString == "wss://desktop.local:47890/ws")

        let relayWithPrefix = URL(string: "https://relay.example/api/")!
        let wssRelay = LiveSubscriber.webSocketURL(from: relayWithPrefix, path: "/v1/channels/abc/ws")
        #expect(wssRelay?.absoluteString == "wss://relay.example/api/v1/channels/abc/ws")

        let ftpURL = URL(string: "ftp://192.168.1.42:21")!
        #expect(LiveSubscriber.webSocketURL(from: ftpURL, path: "/ws") == nil)
    }

    @Test func resolveEndpointsOrdersLANBeforeTailscaleBeforeRelayWithHeaders() throws {
        // Pass Tailscale before LAN + duplicate LAN to verify priority sorting and deduplication.
        let endpoints = LiveSubscriber.resolveEndpoints(
            pairing: pairing,
            keys: keys,
            candidates: [ts, lan, lan]
        )

        #expect(endpoints.count == 3)

        #expect(endpoints[0].kind == .lan)
        #expect(endpoints[0].url.absoluteString == "ws://192.168.1.42:47890/ws")
        #expect(endpoints[0].host == "192.168.1.42")
        #expect(endpoints[0].headers[LiveSubscriber.channelHeader] == keys.channelID)
        #expect(endpoints[0].headers["Authorization"] == nil)

        #expect(endpoints[1].kind == .tailscale)
        #expect(endpoints[1].url.absoluteString == "ws://100.88.12.9:47890/ws")
        #expect(endpoints[1].host == "100.88.12.9")
        #expect(endpoints[1].headers[LiveSubscriber.channelHeader] == keys.channelID)

        #expect(endpoints[2].kind == .relay)
        #expect(endpoints[2].url.absoluteString == "wss://relay.example/v1/channels/\(keys.channelID)/ws")
        #expect(endpoints[2].host == "relay.example")
        #expect(endpoints[2].headers["Authorization"] == "Bearer secret-tok")
        #expect(endpoints[2].headers[LiveSubscriber.channelHeader] == nil)

        let req = endpoints[0].makeURLRequest()
        #expect(req.value(forHTTPHeaderField: LiveSubscriber.channelHeader) == keys.channelID)
    }

    @Test func resolveEndpointsOmitsRelayAuthWhenTokenMissing() throws {
        let uri = try PairingURI("airclipboard://pair?v=1&s=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&r=http://relay.local:8080")
        let noTokenPairing = Pairing(uri: uri, deviceName: "iPhone", senderID: "me")
        let noTokenKeys = try noTokenPairing.keys()

        let endpoints = LiveSubscriber.resolveEndpoints(
            pairing: noTokenPairing,
            keys: noTokenKeys,
            candidates: []
        )

        #expect(endpoints.count == 1)
        #expect(endpoints[0].kind == .relay)
        #expect(endpoints[0].url.absoluteString == "ws://relay.local:8080/v1/channels/\(noTokenKeys.channelID)/ws")
        #expect(endpoints[0].headers.isEmpty)
    }

    @Test func decodeMessageVerifiesAndDecryptsValidEnvelope() throws {
        let payload = ClipboardPayload(text: "instant ws push", sender: "MacBook", ts: 1_700_000_000)
        let env = try WireEnvelope.seal(payload, keys: keys, senderID: "mac-1")
        let jsonData = try JSONEncoder().encode(env)
        let jsonText = String(decoding: jsonData, as: UTF8.self)

        let decodedFromText = LiveSubscriber.decodeMessage(jsonText, keys: keys)
        #expect(decodedFromText?.0.id == env.id)
        #expect(decodedFromText?.1 == payload)

        let decodedFromData = LiveSubscriber.decodeMessage(jsonData, keys: keys)
        #expect(decodedFromData?.1.text == "instant ws push")
    }

    @Test func decodeMessageRejectsForeignChannelAndInvalidJSON() throws {
        let foreignKeys = try ChannelKeys(masterSecret: Data(repeating: 0x42, count: 32))
        let foreignEnv = try WireEnvelope.seal(
            ClipboardPayload(text: "secret", sender: "Other", ts: 100),
            keys: foreignKeys,
            senderID: "other"
        )
        let foreignData = try JSONEncoder().encode(foreignEnv)

        #expect(LiveSubscriber.decodeMessage(foreignData, keys: keys) == nil)
        #expect(LiveSubscriber.decodeMessage("not-json", keys: keys) == nil)
    }

    @Test func liveRouteStateConnectedFlag() {
        #expect(LiveRouteState.disconnected.isConnected == false)
        #expect(LiveRouteState.connecting.isConnected == false)
        #expect(LiveRouteState.connected(.lan, "192.168.1.42").isConnected == true)
    }
}
