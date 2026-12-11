import Foundation

/// Thin client for the Headless Daemon socket API (spec/PROTOCOL.md §6). No crypto, no config access.
struct DaemonClient: Sendable {
    let socketPath: String

    init(socketPath: String = defaultSocketPath()) { self.socketPath = socketPath }

    private func call(_ method: String, _ route: String, json: [String: Any]? = nil) throws -> UnixHTTP.Response {
        let body = try json.map { try JSONSerialization.data(withJSONObject: $0) }
        let res = try UnixHTTP.request(path: socketPath, method: method, route: route, body: body)
        guard (200..<300).contains(res.status) else { throw DaemonError.http(res.status) }
        return res
    }

    private func decode<T: Decodable>(_ t: T.Type, _ res: UnixHTTP.Response) throws -> T {
        do { return try JSONDecoder().decode(t, from: res.body) } catch { throw DaemonError.malformed }
    }

    func status() throws -> DaemonStatus { try decode(DaemonStatus.self, call("GET", "/status")) }
    func recent() throws -> [RecentPayload] { try decode([RecentPayload].self, call("GET", "/recent")) }
    func pause() throws { _ = try call("POST", "/pause") }
    func resume() throws { _ = try call("POST", "/resume") }
    /// Empty text pushes the system clipboard.
    func push(text: String = "") throws { _ = try call("POST", "/push", json: ["text": text]) }
    func pull() throws { _ = try call("POST", "/pull") }
    func writeRecent(id: String) throws {
        let esc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        _ = try call("POST", "/recent/\(esc)/write")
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
