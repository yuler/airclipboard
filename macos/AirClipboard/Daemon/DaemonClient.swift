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
    func pull() throws { _ = try call("POST", "/pull") }
    func writeRecent(id: String) throws {
        let esc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        _ = try call("POST", "/recent/\(esc)/write")
    }
    @discardableResult
    func rebroadcastRecent(id: String) throws -> PushResponse {
        let esc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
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
        let esc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let res = try UnixHTTP.request(path: socketPath, method: "POST", route: "/recent/\(esc)/download", body: nil)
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
        let esc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try call("GET", "/recent/\(esc)/media").body
    }
    func deleteRecent(id: String) throws {
        let esc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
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
        let esc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try decode(DaemonStatus.self, call("POST", "/groups/\(esc)/activate"))
    }
    func deleteGroup(id: String) throws -> DaemonStatus {
        let esc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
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
        let esc = channelId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? channelId
        _ = try call("DELETE", "/guest/\(esc)")
    }
    func pushBatch(paths: [String]) throws -> BatchPushResponse {
        try decode(BatchPushResponse.self, call("POST", "/push-batch", json: ["paths": paths]))
    }
    func saveBatch(batchId: String, dir: String? = nil) throws -> BatchSaveResponse {
        let esc = batchId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? batchId
        var payload: [String: Any] = [:]
        if let dir, !dir.isEmpty { payload["dir"] = dir }
        return try decode(BatchSaveResponse.self, call("POST", "/recent/batch/\(esc)/save", json: payload))
    }

    /// Streams `/events` forever, reconnecting with backoff; cancel the consuming task to stop.
    func events() -> AsyncStream<DaemonEvent> {
        let path = socketPath
        return AsyncStream { cont in
            let box = FDBox()
            let task = Task.detached {
                var delay: UInt64 = 500_000_000
                while !Task.isCancelled {
                    if let fd = try? UnixHTTP.connect(path: path) {
                        box.set(fd)
                        delay = 500_000_000
                        Self.pump(fd: fd, into: cont)
                        box.set(-1)
                        close(fd)
                    }
                    try? await Task.sleep(nanoseconds: delay)
                    delay = min(delay * 2, 5_000_000_000)
                }
                cont.finish()
            }
            cont.onTermination = { _ in task.cancel(); box.shutdown() }
        }
    }

    private static func pump(fd: Int32, into cont: AsyncStream<DaemonEvent>.Continuation) {
        guard (try? UnixHTTP.sendRequest(fd: fd, method: "GET", path: "/events", body: nil)) != nil,
              let head = try? UnixHTTP.readHead(fd: fd), head.status == 200 else { return }
        var buf = head.rest
        while true {
            while let r = buf.range(of: Data("\n".utf8)) {
                let line = String(decoding: buf[..<r.lowerBound], as: UTF8.self).trimmingCharacters(in: .whitespaces)
                buf.removeSubrange(..<r.upperBound)
                if line.hasPrefix("data:"),
                   let ev = try? JSONDecoder().decode(DaemonEvent.self, from: Data(line.dropFirst(5).trimmingCharacters(in: .whitespaces).utf8)) {
                    cont.yield(ev)
                }
            }
            guard let chunk = UnixHTTP.readSome(fd) else { return }
            buf.append(chunk)
        }
    }
}

/// Lets termination unblock a pending read() by shutting the socket down.
private final class FDBox: @unchecked Sendable {
    private let lock = NSLock()
    private var fd: Int32 = -1
    func set(_ v: Int32) { lock.lock(); fd = v; lock.unlock() }
    func shutdown() { lock.lock(); if fd >= 0 { Darwin.shutdown(fd, SHUT_RDWR) }; lock.unlock() }
}
