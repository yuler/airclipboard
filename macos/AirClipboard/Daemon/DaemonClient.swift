import Foundation

/// Thin client for the Headless Daemon socket API (spec/PROTOCOL.md §6). No crypto, no config access.
struct DaemonClient: Sendable {
    let socketPath: String

    init(socketPath: String = defaultSocketPath()) { self.socketPath = socketPath }

    private func call(_ method: String, _ route: String, json: [String: Any]? = nil) throws -> UnixHTTP.Response {
        let body = try json.map { try JSONSerialization.data(withJSONObject: $0, options: [.withoutEscapingSlashes]) }
        let res = try UnixHTTP.request(path: socketPath, method: method, route: route, body: body)
        guard (200..<300).contains(res.status) else { throw DaemonError.http(res.status) }
        return res
    }

    private func decode<T: Decodable>(_ t: T.Type, _ res: UnixHTTP.Response) throws -> T {
        do { return try JSONDecoder().decode(t, from: res.body) } catch { throw DaemonError.malformed }
    }

    func status() throws -> DaemonStatus { try decode(DaemonStatus.self, call("GET", "/status")) }
    func recent() throws -> [RecentPayload] { try decode([RecentPayload].self, call("GET", "/recent")) }
    func initNew() throws -> DaemonStatus { try decode(DaemonStatus.self, call("POST", "/init", json: [:])) }
    func pair(uri: String) throws -> DaemonStatus { try decode(DaemonStatus.self, call("POST", "/pair", json: ["uri": uri])) }
    func pairingURI() throws -> String { try decode(PairingURIResponse.self, call("GET", "/pairing-uri")).pairingURI }
    func reset() throws -> DaemonStatus { try decode(DaemonStatus.self, call("POST", "/reset")) }
    func updateConfig(
        deviceName: String? = nil,
        listenAddr: String? = nil,
        relayUrl: String? = nil,
        relayToken: String? = nil,
        groupName: String? = nil,
        autoBroadcast: Bool? = nil,
        autoWriteClipboard: Bool? = nil
    ) throws -> DaemonStatus {
        var payload: [String: Any] = [:]
        if let deviceName { payload["device_name"] = deviceName }
        if let listenAddr { payload["listen_addr"] = listenAddr }
        if let relayUrl { payload["relay_url"] = relayUrl }
        if let relayToken { payload["relay_token"] = relayToken }
        if let groupName { payload["group_name"] = groupName }
        if let autoBroadcast { payload["auto_broadcast"] = autoBroadcast }
        if let autoWriteClipboard { payload["auto_write_clipboard"] = autoWriteClipboard }
        let body = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
        let res = try UnixHTTP.request(path: socketPath, method: "POST", route: "/config", body: body)
        guard (200..<300).contains(res.status) else {
            let msg = String(decoding: res.body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !msg.isEmpty {
                throw DaemonError.serverError(res.status, msg)
            }
            throw DaemonError.http(res.status)
        }
        return try decode(DaemonStatus.self, res)
    }
    func pause() throws { _ = try call("POST", "/pause") }
    func resume() throws { _ = try call("POST", "/resume") }
    /// Empty text pushes the system clipboard.
    @discardableResult
    func push(text: String = "") throws -> PushResponse {
        try postPush(["text": text])
    }
    @discardableResult
    func pushImage(path: String, mime: String = "image/png", filename: String = "") throws -> PushResponse {
        var payload: [String: Any] = ["image_path": path, "mime": mime]
        if !filename.isEmpty { payload["filename"] = filename }
        return try postPush(payload)
    }
    @discardableResult
    func pushImage(data: Data, mime: String = "image/png", filename: String = "") throws -> PushResponse {
        var payload: [String: Any] = [
            "image_base64": data.base64EncodedString(),
            "mime": mime,
        ]
        if !filename.isEmpty { payload["filename"] = filename }
        return try postPush(payload)
    }
    @discardableResult
    func pushFile(
        path: String,
        mime: String,
        filename: String,
        duration: Double? = nil,
        width: Int? = nil,
        height: Int? = nil,
        thumbnailBase64: String? = nil
    ) throws -> PushResponse {
        var payload: [String: Any] = [
            "file_path": path,
            "mime": mime,
            "filename": filename,
        ]
        if let duration, duration > 0 { payload["duration"] = duration }
        if let width, width > 0 { payload["width"] = width }
        if let height, height > 0 { payload["height"] = height }
        if let thumbnailBase64, !thumbnailBase64.isEmpty { payload["thumbnail_base64"] = thumbnailBase64 }
        return try postPush(payload)
    }
    private func postPush(_ payload: [String: Any]) throws -> PushResponse {
        let body = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
        let res = try UnixHTTP.request(path: socketPath, method: "POST", route: "/push", body: body)
        guard (200..<300).contains(res.status) else {
            let msg = String(decoding: res.body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !msg.isEmpty {
                throw DaemonError.serverError(res.status, msg)
            }
            throw DaemonError.http(res.status)
        }
        return (try? JSONDecoder().decode(PushResponse.self, from: res.body)) ?? PushResponse()
    }
    private static let pathSegmentAllowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))

    private static func escapeSegment(_ value: String) throws -> String {
        guard !value.isEmpty,
              let escaped = value.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed)
        else { throw DaemonError.malformed }
        return escaped
    }

    func pull() throws { _ = try call("POST", "/pull") }
    func writeRecent(id: String) throws {
        let esc = try Self.escapeSegment(id)
        _ = try call("POST", "/recent/\(esc)/write")
    }
    @discardableResult
    func rebroadcastRecent(id: String) throws -> PushResponse {
        let esc = try Self.escapeSegment(id)
        let res = try UnixHTTP.request(path: socketPath, method: "POST", route: "/recent/\(esc)/rebroadcast", body: nil)
        guard (200..<300).contains(res.status) else {
            let msg = String(decoding: res.body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !msg.isEmpty {
                throw DaemonError.serverError(res.status, msg)
            }
            throw DaemonError.http(res.status)
        }
        return (try? JSONDecoder().decode(PushResponse.self, from: res.body)) ?? PushResponse()
    }
    func downloadRecent(id: String) throws -> String {
        let esc = try Self.escapeSegment(id)
        let res = try UnixHTTP.request(path: socketPath, method: "POST", route: "/recent/\(esc)/download", body: nil, timeoutSeconds: 600)
        guard (200..<300).contains(res.status) else {
            let msg = String(decoding: res.body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !msg.isEmpty {
                throw DaemonError.serverError(res.status, msg)
            }
            throw DaemonError.http(res.status)
        }
        return try decode(DownloadRecentResponse.self, res).savedPath
    }
    func recentMedia(id: String) throws -> Data {
        let esc = try Self.escapeSegment(id)
        return try call("GET", "/recent/\(esc)/media").body
    }
    func deleteRecent(id: String) throws {
        let esc = try Self.escapeSegment(id)
        _ = try call("DELETE", "/recent/\(esc)")
    }
    func clearRecent() throws {
        _ = try call("DELETE", "/recent")
    }
    func syncHistory() throws {
        _ = try call("POST", "/sync")
    }
    func createOrJoinGroup(name: String? = nil, uri: String? = nil) throws -> DaemonStatus {
        var payload: [String: Any] = [:]
        if let name, !name.isEmpty { payload["name"] = name }
        if let uri, !uri.isEmpty { payload["uri"] = uri }
        return try decode(DaemonStatus.self, call("POST", "/groups", json: payload))
    }
    func switchGroup(id: String) throws -> DaemonStatus {
        let esc = try Self.escapeSegment(id)
        return try decode(DaemonStatus.self, call("POST", "/groups/\(esc)/activate"))
    }
    func deleteGroup(id: String) throws -> DaemonStatus {
        let esc = try Self.escapeSegment(id)
        return try decode(DaemonStatus.self, call("DELETE", "/groups/\(esc)"))
    }
    func listGuests() throws -> [GuestSession] { try decode([GuestSession].self, call("GET", "/guest")) }
    func createGuest(mode: GuestMode, ttlSeconds: Int = 600, text: String = "") throws -> GuestSession {
        try decode(GuestSession.self, call("POST", "/guest", json: [
            "mode": mode.rawValue,
            "ttl_seconds": ttlSeconds,
            "text": text,
        ]))
    }
    func closeGuest(channelId: String) throws {
        let esc = try Self.escapeSegment(channelId)
        _ = try call("DELETE", "/guest/\(esc)")
    }
    func pushBatch(paths: [String]) throws -> BatchPushResponse {
        let body = try JSONSerialization.data(withJSONObject: ["paths": paths], options: [.withoutEscapingSlashes])
        let res = try UnixHTTP.request(path: socketPath, method: "POST", route: "/push-batch", body: body, timeoutSeconds: 300)
        guard (200..<300).contains(res.status) else { throw DaemonError.http(res.status) }
        return try decode(BatchPushResponse.self, res)
    }
    func saveBatch(batchId: String, dir: String? = nil) throws -> BatchSaveResponse {
        let esc = try Self.escapeSegment(batchId)
        var payload: [String: Any] = [:]
        if let dir, !dir.isEmpty { payload["dir"] = dir }
        let body = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
        let res = try UnixHTTP.request(path: socketPath, method: "POST", route: "/recent/batch/\(esc)/save", body: body, timeoutSeconds: 300)
        guard (200..<300).contains(res.status) else { throw DaemonError.http(res.status) }
        return try decode(BatchSaveResponse.self, res)
    }

    /// Streams `/events` forever, reconnecting with backoff; cancel the consuming task to stop.
    func events() -> AsyncStream<DaemonEvent> {
        let path = socketPath
        return AsyncStream { cont in
            let box = FDBox()
            let task = Task.detached {
                var delay: UInt64 = 500_000_000
                while !Task.isCancelled {
                    if let fd = try? UnixHTTP.connect(path: path, timeoutSeconds: nil) {
                        if box.set(fd) {
                            let ranOK = Self.pump(fd: fd, into: cont)
                            if ranOK {
                                delay = 500_000_000
                            }
                            box.clear(fd)
                        }
                        close(fd)
                    }
                    if Task.isCancelled { break }
                    try? await Task.sleep(nanoseconds: delay)
                    delay = min(delay * 2, 5_000_000_000)
                }
                cont.finish()
            }
            cont.onTermination = { _ in task.cancel(); box.shutdown() }
        }
    }

    private static let maxSSEBufferBytes = 1024 * 1024

    private static func pump(fd: Int32, into cont: AsyncStream<DaemonEvent>.Continuation) -> Bool {
        guard (try? UnixHTTP.sendRequest(fd: fd, method: "GET", path: "/events", body: nil)) != nil,
              let head = try? UnixHTTP.readHead(fd: fd), head.status == 200 else { return false }
        let isChunked = head.headers.lowercased().contains("transfer-encoding: chunked")
        var rawBuf = head.rest
        var sseBuf = Data()
        var chunkRemaining: Int? = nil
        var skipChunkCRLF = false
        let crlf = Data("\r\n".utf8)
        let nl = Data("\n".utf8)
        var receivedEvent = false

        func drainSSELines() -> Bool {
            if sseBuf.count > maxSSEBufferBytes { return false }
            while let r = sseBuf.range(of: nl) {
                let line = String(decoding: sseBuf[..<r.lowerBound], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                sseBuf.removeSubrange(..<r.upperBound)
                if line.hasPrefix("data:"),
                   let ev = try? JSONDecoder().decode(DaemonEvent.self, from: Data(line.dropFirst(5).trimmingCharacters(in: .whitespaces).utf8)) {
                    receivedEvent = true
                    cont.yield(ev)
                }
            }
            return true
        }

        while true {
            if isChunked {
                // Incrementally decode HTTP/1.1 chunked framing so JSON lines split
                // across chunks are reassembled without injecting chunk sizes.
                parseLoop: while !rawBuf.isEmpty {
                    if skipChunkCRLF {
                        guard rawBuf.count >= 2 else { break parseLoop }
                        rawBuf.removeFirst(2)
                        skipChunkCRLF = false
                        continue
                    }
                    if let rem = chunkRemaining {
                        let take = min(rem, rawBuf.count)
                        sseBuf.append(rawBuf.prefix(take))
                        rawBuf.removeFirst(take)
                        if take == rem {
                            chunkRemaining = nil
                            skipChunkCRLF = true
                        } else {
                            chunkRemaining = rem - take
                        }
                    } else {
                        guard let r = rawBuf.range(of: crlf) else {
                            if rawBuf.count > 64 { return receivedEvent }
                            break parseLoop
                        }
                        let sizeLine = String(decoding: rawBuf[..<r.lowerBound], as: UTF8.self)
                        let hexPart = sizeLine.split(separator: ";", maxSplits: 1).first
                            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
                        rawBuf.removeSubrange(..<r.upperBound)
                        guard let size = Int(hexPart, radix: 16), size >= 0 else {
                            return receivedEvent
                        }
                        if size == 0 {
                            _ = drainSSELines()
                            return receivedEvent
                        }
                        chunkRemaining = size
                    }
                }
            } else if !rawBuf.isEmpty {
                sseBuf.append(rawBuf)
                rawBuf.removeAll(keepingCapacity: true)
            }

            if !drainSSELines() { return receivedEvent }
            guard let chunk = UnixHTTP.readSome(fd) else { return receivedEvent }
            rawBuf.append(chunk)
        }
    }
}

/// Lets termination unblock a pending read() by shutting the socket down, and closes
/// any fd attached after termination has already fired.
private final class FDBox: @unchecked Sendable {
    private let lock = NSLock()
    private var fd: Int32 = -1
    private var closed = false

    func set(_ v: Int32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if closed {
            Darwin.shutdown(v, SHUT_RDWR)
            return false
        }
        fd = v
        return true
    }

    func clear(_ v: Int32) {
        lock.lock()
        if fd == v { fd = -1 }
        lock.unlock()
    }

    func shutdown() {
        lock.lock()
        closed = true
        if fd >= 0 { Darwin.shutdown(fd, SHUT_RDWR) }
        lock.unlock()
    }
}
