import Foundation

/// Transport tier for a live WebSocket connection.
public enum LiveRouteKind: String, Equatable, Sendable {
    case lan
    case tailscale
    case relay
}

/// Current state of the foreground live WebSocket connection.
public enum LiveRouteState: Equatable, Sendable {
    case disconnected
    case connecting
    case connected(LiveRouteKind, String)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

/// A resolved WebSocket target URL with its route metadata and auth headers.
public struct LiveEndpoint: Equatable, Sendable {
    public var url: URL
    public var kind: LiveRouteKind
    public var host: String
    public var headers: [String: String]

    public init(url: URL, kind: LiveRouteKind, host: String, headers: [String: String] = [:]) {
        self.url = url
        self.kind = kind
        self.host = host
        self.headers = headers
    }

    public func makeURLRequest() -> URLRequest {
        var req = URLRequest(url: url)
        for (field, value) in headers {
            req.setValue(value, forHTTPHeaderField: field)
        }
        return req
    }
}

/// Events yielded by `LiveSubscriber`.
public enum LiveEvent: Equatable, Sendable {
    case state(LiveRouteState)
    case envelope(WireEnvelope, ClipboardPayload)
}

/// Maintains a foreground WebSocket connection to LAN/Tailscale peers (first) or the Relay (fallback),
/// decrypting incoming `WireEnvelope` frames with the same AES-256-GCM + AAD verification as `ClipClient`.
public struct LiveSubscriber: Sendable {
    public static let channelHeader = "X-Airclipboard-Channel"

    public let pairing: Pairing
    public let keys: ChannelKeys
    public let candidates: [URL]

    public init(pairing: Pairing, candidates: [URL]) throws {
        self.pairing = pairing
        self.keys = try pairing.keys()
        self.candidates = candidates
    }

    public init(pairing: Pairing, keys: ChannelKeys, candidates: [URL]) {
        self.pairing = pairing
        self.keys = keys
        self.candidates = candidates
    }

    /// Converts an `http(s)://` base URL into a `ws(s)://` URL with `path` appended.
    public static func webSocketURL(from baseURL: URL, path: String) -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              let rawScheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty
        else {
            return nil
        }

        switch rawScheme {
        case "http":
            components.scheme = "ws"
        case "https":
            components.scheme = "wss"
        case "ws", "wss":
            components.scheme = rawScheme
        default:
            return nil
        }

        let trimmedBasePath = components.path.hasSuffix("/")
            ? String(components.path.dropLast())
            : components.path
        let normalizedSuffix = path.hasPrefix("/") ? path : "/\(path)"
        components.path = trimmedBasePath + normalizedSuffix
        return components.url
    }

    /// Resolves candidate WebSocket endpoints in priority order: LAN -> Tailscale -> Relay.
    public static func resolveEndpoints(
        pairing: Pairing,
        keys: ChannelKeys,
        candidates: [URL]
    ) -> [LiveEndpoint] {
        var lanEndpoints: [LiveEndpoint] = []
        var tailscaleEndpoints: [LiveEndpoint] = []
        var seen = Set<String>()

        let directHeaders = [Self.channelHeader: keys.channelID]
        for base in candidates {
            guard let wsURL = Self.webSocketURL(from: base, path: "/ws") else { continue }
            guard seen.insert(wsURL.absoluteString).inserted else { continue }
            let host = base.host() ?? wsURL.host() ?? ""
            switch DirectKind(base) {
            case .lan:
                lanEndpoints.append(LiveEndpoint(url: wsURL, kind: .lan, host: host, headers: directHeaders))
            case .tailscale:
                tailscaleEndpoints.append(LiveEndpoint(url: wsURL, kind: .tailscale, host: host, headers: directHeaders))
            }
        }

        var ordered = lanEndpoints + tailscaleEndpoints
        if let relayWS = Self.webSocketURL(from: pairing.relayURL, path: "/v1/channels/\(keys.channelID)/ws"),
           seen.insert(relayWS.absoluteString).inserted {
            var relayHeaders: [String: String] = [:]
            if let token = pairing.relayToken, !token.isEmpty {
                relayHeaders["Authorization"] = "Bearer \(token)"
            }
            let host = pairing.relayURL.host() ?? relayWS.host() ?? ""
            ordered.append(LiveEndpoint(url: relayWS, kind: .relay, host: host, headers: relayHeaders))
        }
        return ordered
    }

    public func resolvedEndpoints() -> [LiveEndpoint] {
        Self.resolveEndpoints(pairing: pairing, keys: keys, candidates: candidates)
    }

    /// Decodes and decrypts a JSON `WireEnvelope` text frame.
    public static func decodeMessage(_ text: String, keys: ChannelKeys) -> (WireEnvelope, ClipboardPayload)? {
        guard let data = text.data(using: .utf8) else { return nil }
        return decodeMessage(data, keys: keys)
    }

    /// Decodes and decrypts a JSON `WireEnvelope` data frame.
    public static func decodeMessage(_ data: Data, keys: ChannelKeys) -> (WireEnvelope, ClipboardPayload)? {
        guard let env = try? JSONDecoder().decode(WireEnvelope.self, from: data),
              EndpointValidation.isValidMessageID(env.id),
              let payload = try? env.open(keys: keys)
        else { return nil }
        return (env, payload)
    }

    /// Opens a reconnecting WebSocket stream in priority order (LAN -> Tailscale -> Relay).
    public func events() -> AsyncStream<LiveEvent> {
        let endpoints = resolvedEndpoints()
        let keys = self.keys

        return AsyncStream { continuation in
            let worker = Task {
                let cfg = URLSessionConfiguration.ephemeral
                cfg.waitsForConnectivity = false
                cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
                let session = URLSession(configuration: cfg, delegate: NoRedirectSessionDelegate.shared, delegateQueue: nil)
                defer {
                    session.invalidateAndCancel()
                    continuation.finish()
                }

                guard !endpoints.isEmpty else {
                    continuation.yield(.state(.disconnected))
                    return
                }

                var backoffSeconds: Double = 1.0
                let maxBackoffSeconds: Double = 15.0

                while !Task.isCancelled {
                    continuation.yield(.state(.connecting))
                    var connectedThisRound = false

                    for endpoint in endpoints {
                        if Task.isCancelled { break }
                        let task = session.webSocketTask(with: endpoint.makeURLRequest())
                        task.maximumMessageSize = 8 * 1024 * 1024
                        task.resume()

                        let handshakeTimeout: Duration = endpoint.kind == .relay ? .seconds(5) : .milliseconds(1500)
                        do {
                            try await Self.verifyConnected(task, timeout: handshakeTimeout)
                        } catch {
                            task.cancel(with: .goingAway, reason: nil)
                            continue
                        }

                        connectedThisRound = true
                        backoffSeconds = 1.0
                        continuation.yield(.state(.connected(endpoint.kind, endpoint.host)))

                        let keepalive = Task {
                            while !Task.isCancelled {
                                try? await Task.sleep(for: .seconds(25))
                                if Task.isCancelled { break }
                                do {
                                    try await Self.verifyConnected(task, timeout: .seconds(5))
                                } catch {
                                    task.cancel(with: .goingAway, reason: nil)
                                    break
                                }
                            }
                        }

                        receiveLoop: while !Task.isCancelled {
                            do {
                                let message = try await withTaskCancellationHandler {
                                    try await task.receive()
                                } onCancel: {
                                    task.cancel(with: .goingAway, reason: nil)
                                }
                                switch message {
                                case .string(let text):
                                    if let decoded = Self.decodeMessage(text, keys: keys) {
                                        continuation.yield(.envelope(decoded.0, decoded.1))
                                    }
                                case .data(let data):
                                    if let decoded = Self.decodeMessage(data, keys: keys) {
                                        continuation.yield(.envelope(decoded.0, decoded.1))
                                    }
                                @unknown default:
                                    break
                                }
                            } catch {
                                break receiveLoop
                            }
                        }

                        keepalive.cancel()
                        task.cancel(with: .goingAway, reason: nil)
                        continuation.yield(.state(.disconnected))
                        break
                    }

                    if Task.isCancelled { break }
                    if !connectedThisRound {
                        continuation.yield(.state(.disconnected))
                    }
                    try? await Task.sleep(for: .milliseconds(Int(backoffSeconds * 1000)))
                    backoffSeconds = min(backoffSeconds * 2.0, maxBackoffSeconds)
                }
            }

            continuation.onTermination = { _ in
                worker.cancel()
            }
        }
    }

    private static func verifyConnected(
        _ task: URLSessionWebSocketTask,
        timeout: Duration
    ) async throws {
        try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                        task.sendPing { error in
                            if let error {
                                cont.resume(throwing: error)
                            } else {
                                cont.resume()
                            }
                        }
                    }
                }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    task.cancel(with: .goingAway, reason: nil)
                    throw ClipError.timeout
                }
                defer { group.cancelAll() }
                _ = try await group.next()
            }
        } onCancel: {
            task.cancel(with: .goingAway, reason: nil)
        }
    }
}
