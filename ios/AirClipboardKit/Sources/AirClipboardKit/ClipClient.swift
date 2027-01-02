import Foundation

/// Minimal HTTP seam so routing can be tested without a network.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, Int)
}

public struct URLSessionTransport: HTTPTransport {
    public static let maxResponseBytes = 40 * 1024 * 1024 // 40 MiB hard cap (covers 32 MiB /history + JSON)

    let session: URLSession

    public init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: cfg, delegate: NoRedirectSessionDelegate.shared, delegateQueue: nil)
    }

    public func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (bytes, resp) = try await session.bytes(for: request)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if resp.expectedContentLength > Int64(Self.maxResponseBytes) {
            throw ClipError.tooLarge(bytes: Int(min(resp.expectedContentLength, Int64(Int.max))))
        }
        var data = Data()
        if resp.expectedContentLength > 0 {
            data.reserveCapacity(min(Int(resp.expectedContentLength), 1024 * 1024))
        }
        for try await byte in bytes {
            if data.count >= Self.maxResponseBytes {
                throw ClipError.tooLarge(bytes: Self.maxResponseBytes + 1)
            }
            data.append(byte)
        }
        return (data, status)
    }
}

public struct DirectHit: Equatable, Sendable {
    public var url: URL
    public var kind: DirectKind
    public var millis: Int
}

public struct PushOutcome: Equatable, Sendable {
    public var direct: [DirectHit]
    public var relayOK: Bool
    public var relaySubscribers: Int?
    public var envelopeID: String
    public var fastestDirect: DirectHit? { direct.min { $0.millis < $1.millis } }

    public init(
        direct: [DirectHit],
        relayOK: Bool,
        relaySubscribers: Int? = nil,
        envelopeID: String = ""
    ) {
        self.direct = direct
        self.relayOK = relayOK
        self.relaySubscribers = relaySubscribers
        self.envelopeID = envelopeID
    }

    /// Estimates how many other devices received this push in real time.
    /// Returns `nil` when using an older Relay that does not report `subscribers` and no direct peer answered.
    public func deliveredCount(selfOnRelayWS: Bool = false) -> Int? {
        if direct.isEmpty && relayOK && relaySubscribers == nil {
            return nil
        }
        let relayOthers = max(0, (relaySubscribers ?? 0) - (selfOnRelayWS ? 1 : 0))
        return max(direct.count, relayOthers)
    }

    public func isQueued(selfOnRelayWS: Bool = false) -> Bool {
        deliveredCount(selfOnRelayWS: selfOnRelayWS) == 0
    }
}

public enum PullSource: Equatable, Sendable {
    case direct(URL, DirectKind)
    case relay
}

public struct PullOutcome: Equatable, Sendable {
    public var payload: ClipboardPayload
    public var source: PullSource
}

public struct ProbeResult: Equatable, Sendable {
    public enum Target: Equatable, Sendable {
        case direct(URL, DirectKind)
        case relay(URL)
    }
    public var target: Target
    /// Round-trip time of `GET /healthz`, or nil when unreachable.
    public var millis: Int?

    public init(target: Target, millis: Int?) {
        self.target = target
        self.millis = millis
    }
}

/// Push, Pull, and probe over the three-tier routes (Direct Endpoints in parallel with the Relay).
public struct ClipClient: Sendable {
    public static let maxTextBytes = 65_536
    public static let maxMediaBytes = 4 * 1024 * 1024
    public static let maxLANBlobBytes = 1024 * 1024 * 1024
    public static let maxBatchItems = 20
    public static let channelHeader = "X-Airclipboard-Channel"
    public static let filenameHeader = "X-Airclipboard-Filename"
    public static let plainSizeHeader = "X-Airclipboard-Plain-Size"

    let pairing: Pairing
    let keys: ChannelKeys
    let candidates: [URL]
    let transport: HTTPTransport
    var directTimeout: Double = 0.15
    var relayTimeout: Double = 5

    public init(pairing: Pairing, candidates: [URL], transport: HTTPTransport = URLSessionTransport()) throws {
        self.pairing = pairing
        self.keys = try pairing.keys()
        self.candidates = candidates
        self.transport = transport
    }

    /// Creates a foreground WebSocket subscriber using this client's pairing, keys, and Direct Endpoint candidates.
    public func liveSubscriber() -> LiveSubscriber {
        LiveSubscriber(pairing: pairing, keys: keys, candidates: candidates)
    }

    // MARK: Push

    public func push(_ text: String, now: Date = .now) async throws -> PushOutcome {
        guard !text.isEmpty else { throw ClipError.emptyText }
        let size = text.utf8.count
        guard size <= Self.maxTextBytes else { throw ClipError.tooLarge(bytes: size) }
        let payload = ClipboardPayload(text: text, sender: pairing.deviceName, ts: Int64(now.timeIntervalSince1970))
        let env = try WireEnvelope.seal(payload, keys: keys, senderID: pairing.senderID)
        return try await broadcastEnvelope(env)
    }

    public func pushImage(
        _ data: Data,
        mime: String = "image/png",
        filename: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        batchID: String? = nil,
        batchIndex: Int? = nil,
        batchTotal: Int? = nil,
        now: Date = .now
    ) async throws -> PushOutcome {
        guard !data.isEmpty else { throw ClipError.emptyText }
        guard data.count <= Self.maxMediaBytes else { throw ClipError.tooLarge(bytes: data.count) }
        let payload = ClipboardPayload(
            kind: ClipboardPayloadKind.image.rawValue,
            text: "",
            mime: mime,
            filename: filename,
            data: data.base64EncodedString(),
            width: width,
            height: height,
            batchID: batchID,
            batchIndex: batchIndex,
            batchTotal: batchTotal,
            sender: pairing.deviceName,
            ts: Int64(now.timeIntervalSince1970)
        )
        let env = try WireEnvelope.seal(payload, keys: keys, senderID: pairing.senderID)
        return try await broadcastEnvelope(env, isMedia: true)
    }

    public func pushFile(
        _ data: Data,
        mime: String,
        filename: String,
        batchID: String? = nil,
        batchIndex: Int? = nil,
        batchTotal: Int? = nil,
        now: Date = .now
    ) async throws -> PushOutcome {
        guard !data.isEmpty else { throw ClipError.emptyText }
        guard data.count <= Self.maxMediaBytes else { throw ClipError.tooLarge(bytes: data.count) }
        let payload = ClipboardPayload(
            kind: ClipboardPayloadKind.file.rawValue,
            text: "",
            mime: mime,
            filename: filename,
            data: data.base64EncodedString(),
            batchID: batchID,
            batchIndex: batchIndex,
            batchTotal: batchTotal,
            sender: pairing.deviceName,
            ts: Int64(now.timeIntervalSince1970)
        )
        let env = try WireEnvelope.seal(payload, keys: keys, senderID: pairing.senderID)
        return try await broadcastEnvelope(env, isMedia: true)
    }

    private struct RelayPushResponse: Decodable {
        let subscribers: Int?
    }

    func broadcastEnvelope(_ env: WireEnvelope, isMedia: Bool = false) async throws -> PushOutcome {
        let body = try JSONEncoder().encode(env)
        let dTimeout = isMedia ? max(directTimeout, 3.0) : directTimeout
        let rTimeout = isMedia ? max(relayTimeout, 15.0) : relayTimeout

        enum Result: Sendable { case direct(DirectHit), relay(ClipError?, Int?), none }
        var hits: [DirectHit] = []
        var relayError: ClipError? = .network("unreachable")
        var relaySubscribers: Int? = nil
        await withTaskGroup(of: Result.self) { group in
            for url in candidates {
                group.addTask {
                    let start = ContinuousClock.now
                    var req = URLRequest(url: url.appending(path: "push"))
                    req.httpMethod = "POST"
                    req.httpBody = body
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    guard let (_, code) = try? await send(req, timeout: dTimeout), (200..<300).contains(code)
                    else { return .none }
                    return .direct(DirectHit(url: url, kind: DirectKind(url), millis: start.millisSince))
                }
            }
            group.addTask {
                var req = relayRequest()
                req.httpMethod = "POST"
                req.httpBody = body
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                do {
                    let (data, code) = try await send(req, timeout: rTimeout)
                    let err = Self.relayError(code)
                    let subs = err == nil ? (try? JSONDecoder().decode(RelayPushResponse.self, from: data).subscribers) : nil
                    return .relay(err, subs)
                } catch {
                    return .relay(Self.mapError(error), nil)
                }
            }
            for await r in group {
                switch r {
                case .direct(let hit): hits.append(hit)
                case .relay(let err, let subs):
                    relayError = err
                    relaySubscribers = subs
                case .none: break
                }
            }
        }
        if hits.isEmpty, let relayError { throw relayError }
        return PushOutcome(
            direct: hits,
            relayOK: relayError == nil,
            relaySubscribers: relaySubscribers,
            envelopeID: env.id
        )
    }

    // MARK: Shared Group History & Broadcast Deletion

    private struct HistoryResponse: Decodable {
        let items: [WireEnvelope]
    }

    /// Fetches the group's encrypted history queue (Direct Endpoints first, then Relay) and decrypts it.
    public func fetchHistory() async throws -> [(WireEnvelope, ClipboardPayload)] {
        var envelopes: [WireEnvelope] = []
        var seen = Set<String>()

        func appendDecoded(_ items: [WireEnvelope]) {
            for env in items where EndpointValidation.isValidMessageID(env.id) && !seen.contains(env.id) {
                seen.insert(env.id)
                envelopes.append(env)
            }
        }

        // Probe Direct Endpoints for LAN history.
        for url in candidates {
            let req = URLRequest(url: url.appending(path: "history"))
            if let (data, code) = try? await send(req, timeout: max(directTimeout, 0.35)),
               code == 200,
               let hr = try? JSONDecoder().decode(HistoryResponse.self, from: data) {
                appendDecoded(hr.items)
            }
        }

        // Always also fetch Relay history so offline/cross-network items merge cleanly.
        var relayReq = URLRequest(url: pairing.relayURL.appending(path: "v1/channels/\(keys.channelID)/history"))
        if let token = pairing.relayToken {
            relayReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let (data, code) = try? await send(relayReq, timeout: relayTimeout),
           code == 200,
           let hr = try? JSONDecoder().decode(HistoryResponse.self, from: data) {
            appendDecoded(hr.items)
        }

        return envelopes.compactMap { env in
            guard let payload = try? env.open(keys: keys) else { return nil }
            return (env, payload)
        }
    }

    /// Purges an item from Relay history and broadcasts an encrypted delete tombstone to the group.
    public func deleteHistoryItem(id: String, now: Date = .now) async throws {
        guard EndpointValidation.isValidMessageID(id) else { return }
        let delURL = pairing.relayURL
            .appending(component: "v1")
            .appending(component: "channels")
            .appending(component: keys.channelID)
            .appending(component: "history")
            .appending(component: id)
        var delReq = URLRequest(url: delURL)
        delReq.httpMethod = "DELETE"
        if let token = pairing.relayToken {
            delReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        _ = try? await send(delReq, timeout: relayTimeout)

        let payload = ClipboardPayload(
            op: "delete",
            text: "",
            targetID: id,
            sender: pairing.deviceName,
            ts: Int64(now.timeIntervalSince1970)
        )
        let env = try WireEnvelope.seal(payload, keys: keys, senderID: pairing.senderID)
        _ = try? await broadcastEnvelope(env)
    }

    /// Purges Relay history and broadcasts an encrypted clear watermark to the group.
    public func clearHistory(now: Date = .now) async throws {
        var delReq = URLRequest(url: pairing.relayURL.appending(path: "v1/channels/\(keys.channelID)/history"))
        delReq.httpMethod = "DELETE"
        if let token = pairing.relayToken {
            delReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        _ = try? await send(delReq, timeout: relayTimeout)

        let payload = ClipboardPayload(
            op: "clear",
            text: "",
            targetID: nil,
            sender: pairing.deviceName,
            ts: Int64(now.timeIntervalSince1970)
        )
        let env = try WireEnvelope.seal(payload, keys: keys, senderID: pairing.senderID)
        _ = try? await broadcastEnvelope(env)
    }

    // MARK: Pull

    /// Asks every Direct Endpoint and the Relay at once and keeps the newest payload. Nil when none has one.
    public func pull() async throws -> PullOutcome? {
        enum Result: Sendable { case found(PullOutcome), empty, failed(ClipError) }
        var best: PullOutcome?
        var relayError: ClipError?
        await withTaskGroup(of: (Bool, Result).self) { group in
            for url in candidates {
                group.addTask {
                    let req = URLRequest(url: url.appending(path: "latest"))
                    guard let (data, code) = try? await send(req, timeout: directTimeout), code == 200,
                          let payload = decode(data) else { return (false, .empty) }
                    return (false, .found(PullOutcome(payload: payload, source: .direct(url, DirectKind(url)))))
                }
            }
            group.addTask {
                do {
                    let (data, code) = try await send(relayRequest(), timeout: relayTimeout)
                    if code == 204 { return (true, .empty) }
                    if let err = Self.relayError(code) { return (true, .failed(err)) }
                    guard let payload = decode(data) else { return (true, .empty) }
                    return (true, .found(PullOutcome(payload: payload, source: .relay)))
                } catch {
                    return (true, .failed(Self.mapError(error)))
                }
            }
            for await (isRelay, r) in group {
                switch r {
                case .found(let o) where o.payload.ts > (best?.payload.ts ?? .min): best = o
                case .failed(let e) where isRelay: relayError = e
                default: break
                }
            }
        }
        if let best { return best }
        if let relayError { throw relayError }
        return nil
    }

    // MARK: Probe & Hello

    public func probe() async -> [ProbeResult] {
        let targets = candidates.map { ProbeResult.Target.direct($0, DirectKind($0)) } + [.relay(pairing.relayURL)]
        let probeDirectTimeout = max(directTimeout, 0.6)
        return await withTaskGroup(of: (Int, ProbeResult).self) { group in
            for (i, target) in targets.enumerated() {
                group.addTask {
                    let (base, timeout): (URL, Double) = switch target {
                    case .direct(let u, _): (u, probeDirectTimeout)
                    case .relay(let u): (u, relayTimeout)
                    }
                    let start = ContinuousClock.now
                    let ok = (try? await send(URLRequest(url: base.appending(path: "healthz")), timeout: timeout))?.1 == 200
                    return (i, ProbeResult(target: target, millis: ok ? start.millisSince : nil))
                }
            }
            var out = [(Int, ProbeResult)]()
            for await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// Sends an encrypted hello handshake to reachable Direct Endpoints so the desktop UI
    /// can show this device as connected without touching the desktop clipboard.
    @discardableResult
    public func hello(now: Date = .now) async -> [DirectHit] {
        let payload = ClipboardPayload(text: "hello", sender: pairing.deviceName, ts: Int64(now.timeIntervalSince1970))
        guard let env = try? WireEnvelope.seal(payload, keys: keys, senderID: pairing.senderID),
              let body = try? JSONEncoder().encode(env)
        else { return [] }
        let timeout = max(directTimeout, 0.8)
        var hits: [DirectHit] = []
        await withTaskGroup(of: DirectHit?.self) { group in
            for url in candidates {
                group.addTask {
                    let start = ContinuousClock.now
                    var req = URLRequest(url: url.appending(path: "hello"))
                    req.httpMethod = "POST"
                    req.httpBody = body
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    guard let (_, code) = try? await send(req, timeout: timeout), (200..<300).contains(code)
                    else { return nil }
                    return DirectHit(url: url, kind: DirectKind(url), millis: start.millisSince)
                }
            }
            for await hit in group {
                if let hit { hits.append(hit) }
            }
        }
        return hits
    }

    // MARK: Helpers

    private func relayRequest() -> URLRequest {
        var req = URLRequest(url: pairing.relayURL.appending(path: "v1/channels/\(keys.channelID)"))
        if let token = pairing.relayToken { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return req
    }

    private func decode(_ data: Data) -> ClipboardPayload? {
        (try? JSONDecoder().decode(WireEnvelope.self, from: data)).flatMap { try? $0.open(keys: keys) }
    }

    func send(_ request: URLRequest, timeout: Double) async throws -> (Data, Int) {
        var copy = request
        copy.timeoutInterval = max(timeout, 1)
        let req = copy
        return try await withThrowingTaskGroup(of: (Data, Int).self) { group in
            group.addTask { try await transport.send(req) }
            group.addTask {
                try await Task.sleep(for: .milliseconds(Int(timeout * 1000)))
                throw ClipError.timeout
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    static func relayError(_ code: Int) -> ClipError? {
        switch code {
        case 200..<300: nil
        case 401, 403: .relayUnauthorized
        default: .relayStatus(code)
        }
    }

    static func mapError(_ error: Error) -> ClipError {
        if let e = error as? ClipError { return e }
        return .network(error.localizedDescription)
    }
}

extension ContinuousClock.Instant {
    var millisSince: Int {
        let d = ContinuousClock.now - self
        return Int(d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000)
    }
}
