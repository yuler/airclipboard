import Foundation
import Testing
@testable import AirClipboardKit

/// Scripted transport: maps "METHOD url" to a response, a delay, or an error.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    struct Reply {
        var code = 200
        var body = Data()
        var delay: Double = 0
        var error: Error?
    }

    private let lock = NSLock()
    private var replies: [String: Reply] = [:]
    private(set) var requests: [URLRequest] = []

    func on(_ method: String, _ url: String, _ reply: Reply) {
        lock.withLock { replies["\(method) \(url)"] = reply }
    }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let key = "\(request.httpMethod ?? "GET") \(request.url!.absoluteString)"
        let reply = lock.withLock {
            requests.append(request)
            return replies[key]
        }
        guard let reply else { throw URLError(.cannotConnectToHost) }
        if reply.delay > 0 { try await Task.sleep(for: .milliseconds(Int(reply.delay * 1000))) }
        if let error = reply.error { throw error }
        return (reply.body, reply.code)
    }
}

struct ClipClientTests {
    let lan = URL(string: "http://192.168.1.42:47890")!
    let ts = URL(string: "http://100.88.12.9:47890")!
    let pairing: Pairing
    let keys: ChannelKeys
    var relayChannel: String { "https://relay.example/v1/channels/\(keys.channelID)" }

    init() throws {
        let uri = try PairingURI("airclipboard://pair?v=1&s=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&r=https://relay.example&t=tok")
        pairing = Pairing(uri: uri, deviceName: "iPhone", senderID: "me")
        keys = try pairing.keys()
    }

    func envelope(_ text: String, ts: Int64, sender: String = "Mac") throws -> Data {
        try JSONEncoder().encode(WireEnvelope.seal(ClipboardPayload(text: text, sender: sender, ts: ts), keys: keys, senderID: "mac"))
    }

    @Test func pushReportsFastestDirectAndRelay() async throws {
        let t = FakeTransport()
        t.on("POST", "\(lan)/push", .init(code: 200))
        t.on("POST", "\(ts)/push", .init(code: 200, delay: 0.05))
        t.on("POST", relayChannel, .init(code: 200))
        let out = try await ClipClient(pairing: pairing, candidates: [lan, ts], transport: t).push("hello")
        #expect(out.relayOK)
        #expect(out.direct.count == 2)
        #expect(out.fastestDirect?.url == lan)
        let relayReq = t.requests.first { $0.url?.absoluteString == relayChannel }!
        #expect(relayReq.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        let env = try JSONDecoder().decode(WireEnvelope.self, from: relayReq.httpBody!)
        #expect(env.senderID == "me")
        #expect(try env.open(keys: keys).text == "hello")
    }

    @Test func pushDirectTimesOutAt150ms() async throws {
        let t = FakeTransport()
        t.on("POST", "\(lan)/push", .init(code: 200, delay: 1))
        t.on("POST", relayChannel, .init(code: 200))
        let start = Date()
        let out = try await ClipClient(pairing: pairing, candidates: [lan], transport: t).push("hi")
        #expect(Date().timeIntervalSince(start) < 0.6)
        #expect(out.direct.isEmpty)
        #expect(out.relayOK)
    }

    @Test func pushSucceedsOnDirectWhenRelayFails() async throws {
        let t = FakeTransport()
        t.on("POST", "\(lan)/push", .init(code: 200))
        t.on("POST", relayChannel, .init(code: 500))
        let out = try await ClipClient(pairing: pairing, candidates: [lan], transport: t).push("hi")
        #expect(!out.relayOK)
        #expect(out.direct.count == 1)
    }

    @Test func pushFailuresStateTheReason() async throws {
        let t = FakeTransport()
        t.on("POST", relayChannel, .init(code: 401))
        let client = try ClipClient(pairing: pairing, candidates: [lan], transport: t)
        await #expect(throws: ClipError.relayUnauthorized) { try await client.push("hi") }
        await #expect(throws: ClipError.emptyText) { try await client.push("") }
        let big = String(repeating: "a", count: ClipClient.maxTextBytes + 1)
        await #expect(throws: ClipError.tooLarge(bytes: ClipClient.maxTextBytes + 1)) { try await client.push(big) }
        t.on("POST", relayChannel, .init(code: 200))
        _ = try await client.push(String(repeating: "a", count: ClipClient.maxTextBytes))
    }

    @Test func pullKeepsNewestAcrossRoutes() async throws {
        let t = FakeTransport()
        t.on("GET", "\(lan)/latest", .init(code: 200, body: try envelope("old", ts: 100)))
        t.on("GET", "\(ts)/latest", .init(code: 200, body: try envelope("newest", ts: 300)))
        t.on("GET", relayChannel, .init(code: 200, body: try envelope("mid", ts: 200)))
        let out = try await ClipClient(pairing: pairing, candidates: [lan, ts], transport: t).pull()
        #expect(out?.payload.text == "newest")
        #expect(out?.source == .direct(ts, .tailscale))
    }

    @Test func pullIgnoresForeignChannelAndFallsBackToRelay() async throws {
        let t = FakeTransport()
        let foreign = try ChannelKeys(masterSecret: Data(repeating: 9, count: 32))
        let other = try JSONEncoder().encode(WireEnvelope.seal(ClipboardPayload(text: "x", sender: "", ts: 999), keys: foreign, senderID: "z"))
        t.on("GET", "\(lan)/latest", .init(code: 200, body: other))
        t.on("GET", relayChannel, .init(code: 200, body: try envelope("from relay", ts: 1)))
        let out = try await ClipClient(pairing: pairing, candidates: [lan], transport: t).pull()
        #expect(out == PullOutcome(payload: .init(text: "from relay", sender: "Mac", ts: 1), source: .relay))
    }

    @Test func pullNothingAvailable() async throws {
        let t = FakeTransport()
        t.on("GET", "\(lan)/latest", .init(code: 204))
        t.on("GET", relayChannel, .init(code: 204))
        #expect(try await ClipClient(pairing: pairing, candidates: [lan], transport: t).pull() == nil)
    }

    @Test func pullRelayErrorOnlyWhenNothingFound() async throws {
        let t = FakeTransport()
        t.on("GET", relayChannel, .init(code: 403))
        let client = try ClipClient(pairing: pairing, candidates: [lan], transport: t)
        await #expect(throws: ClipError.relayUnauthorized) { try await client.pull() }
        t.on("GET", "\(lan)/latest", .init(code: 200, body: try envelope("lan", ts: 5)))
        #expect(try await client.pull()?.payload.text == "lan")
    }

    @Test func probeKeepsOrderAndMarksUnreachable() async throws {
        let t = FakeTransport()
        t.on("GET", "\(lan)/healthz", .init(code: 200))
        t.on("GET", "https://relay.example/healthz", .init(code: 200))
        let out = try await ClipClient(pairing: pairing, candidates: [lan, ts], transport: t).probe()
        #expect(out.map(\.target) == [.direct(lan, .lan), .direct(ts, .tailscale), .relay(pairing.relayURL)])
        #expect(out.map { $0.millis != nil } == [true, false, true])
    }

    @Test func pushImageAndFileEncryptRichMediaMetadataAndEnforceLimit() async throws {
        let t = FakeTransport()
        t.on("POST", "\(lan)/push", .init(code: 200))
        t.on("POST", relayChannel, .init(code: 200))
        let client = try ClipClient(pairing: pairing, candidates: [lan], transport: t)

        let imgBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0xAA, 0xBB])
        let imgOut = try await client.pushImage(imgBytes, mime: "image/png", filename: "clip.png", width: 320, height: 240)
        #expect(imgOut.relayOK)
        #expect(imgOut.direct.count == 1)

        let imgReq = t.requests.first { $0.url?.absoluteString == relayChannel }!
        let imgEnv = try JSONDecoder().decode(WireEnvelope.self, from: imgReq.httpBody!)
        let imgPayload = try imgEnv.open(keys: keys)
        #expect(imgPayload.effectiveKind == .image)
        #expect(imgPayload.mime == "image/png")
        #expect(imgPayload.filename == "clip.png")
        #expect(imgPayload.width == 320)
        #expect(imgPayload.height == 240)
        #expect(imgPayload.decodedMediaData() == imgBytes)

        let fileBytes = Data("hello pdf".utf8)
        let fileOut = try await client.pushFile(fileBytes, mime: "application/pdf", filename: "doc.pdf")
        #expect(fileOut.relayOK)

        let fileReq = t.requests.last { $0.url?.absoluteString == relayChannel }!
        let fileEnv = try JSONDecoder().decode(WireEnvelope.self, from: fileReq.httpBody!)
        let filePayload = try fileEnv.open(keys: keys)
        #expect(filePayload.effectiveKind == .file)
        #expect(filePayload.mime == "application/pdf")
        #expect(filePayload.filename == "doc.pdf")
        #expect(filePayload.decodedMediaData() == fileBytes)

        let oversized = Data(repeating: 0x01, count: ClipClient.maxMediaBytes + 1)
        await #expect(throws: ClipError.tooLarge(bytes: ClipClient.maxMediaBytes + 1)) {
            try await client.pushImage(oversized)
        }
        await #expect(throws: ClipError.tooLarge(bytes: ClipClient.maxMediaBytes + 1)) {
            try await client.pushFile(oversized, mime: "application/octet-stream", filename: "big.bin")
        }
    }

    @Test func blobTransferRequiresReachableLANAndEnforcesLimit() async throws {
        let t = FakeTransport()
        // No Direct Endpoint responds to /healthz -> must throw .lanRequired
        let client = try ClipClient(pairing: pairing, candidates: [lan], transport: t)
        await #expect(throws: ClipError.lanRequired) {
            try await client.downloadBlob(blobID: "blob_12345678", directURLs: [lan])
        }

        let tempFile = FileManager.default.temporaryDirectory.appending(path: "lan-push-\(UUID().uuidString).bin")
        try Data("video bytes".utf8).write(to: tempFile)
        defer { try? FileManager.default.removeItem(at: tempFile) }

        await #expect(throws: ClipError.lanRequired) {
            try await client.pushLargeFile(fileURL: tempFile, mime: "video/mp4", filename: "clip.mp4")
        }

        let emptyFile = FileManager.default.temporaryDirectory.appending(path: "lan-empty-\(UUID().uuidString).bin")
        try Data().write(to: emptyFile)
        defer { try? FileManager.default.removeItem(at: emptyFile) }

        await #expect(throws: ClipError.emptyText) {
            try await client.pushLargeFile(fileURL: emptyFile, mime: "video/mp4", filename: "empty.mp4")
        }
    }
}
