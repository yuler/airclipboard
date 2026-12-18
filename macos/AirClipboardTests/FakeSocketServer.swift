import Foundation
import Darwin
@testable import AirClipboard

/// Tiny HTTP-over-unix-socket server for DaemonClient tests.
final class FakeSocketServer: @unchecked Sendable {
    struct Req { var method: String; var path: String; var body: String }
    typealias Handler = (Req, Int32) -> Void

    let path = "/tmp/ac-\(UUID().uuidString.prefix(8)).sock"
    private var listenFD: Int32 = -1
    private let lock = NSLock()
    private var _requests: [Req] = []
    var requests: [Req] { lock.lock(); defer { lock.unlock() }; return _requests }

    init(handler: @escaping Handler) throws {
        listenFD = socket(AF_UNIX, SOCK_STREAM, 0)
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in for (i, b) in path.utf8.enumerated() { raw[i] = b } }
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listenFD, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard rc == 0, listen(listenFD, 8) == 0 else { throw DaemonError.unreachable }
        let lfd = listenFD
        Thread.detachNewThread { [self] in
            while true {
                let c = accept(lfd, nil, nil)
                if c < 0 { return }
                Thread.detachNewThread { self.serve(c, handler) }
            }
        }
    }

    private func serve(_ fd: Int32, _ handler: Handler) {
        defer { close(fd) }
        var data = Data()
        let sep = Data("\r\n\r\n".utf8)
        while data.range(of: sep) == nil {
            guard let c = UnixHTTP.readSome(fd) else { return }
            data.append(c)
        }
        let r = data.range(of: sep)!
        let head = String(decoding: data[..<r.lowerBound], as: UTF8.self)
        let first = head.split(separator: "\r\n")[0].split(separator: " ")
        var body = Data(data[r.upperBound...])
        if let line = head.lowercased().split(separator: "\r\n").first(where: { $0.hasPrefix("content-length:") }),
           let n = Int(line.dropFirst(15).trimmingCharacters(in: .whitespaces)) {
            while body.count < n, let c = UnixHTTP.readSome(fd) { body.append(c) }
        }
        let req = Req(method: String(first[0]), path: String(first[1]), body: String(decoding: body, as: UTF8.self))
        lock.lock(); _requests.append(req); lock.unlock()
        handler(req, fd)
    }

    static func reply(_ fd: Int32, status: Int = 200, body: String = "", chunked: Bool = false) {
        var out = "HTTP/1.1 \(status) X\r\nContent-Type: application/json\r\nConnection: close\r\n"
        if chunked {
            out += "Transfer-Encoding: chunked\r\n\r\n"
            out += String(body.utf8.count, radix: 16) + "\r\n" + body + "\r\n0\r\n\r\n"
        } else {
            out += "Content-Length: \(body.utf8.count)\r\n\r\n" + body
        }
        try? UnixHTTP.writeAll(fd, Data(out.utf8))
    }

    static func replyData(_ fd: Int32, status: Int = 200, body: Data, contentType: String = "application/octet-stream") {
        let head = "HTTP/1.1 \(status) X\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var out = Data(head.utf8)
        out.append(body)
        try? UnixHTTP.writeAll(fd, out)
    }

    deinit { close(listenFD); unlink(path) }
}
