import Foundation
import Darwin

/// Minimal HTTP/1.1 over a Unix domain socket (URLSession cannot dial unix sockets).
enum UnixHTTP {
    struct Response { var status: Int; var body: Data }

    static let maxHeaderBytes = 64 * 1024
    static let maxBodyBytes = 64 * 1024 * 1024
    static let defaultTimeoutSeconds: Int = 15

    static func connect(path: String, timeoutSeconds: Int? = defaultTimeoutSeconds) throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw DaemonError.unreachable }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); throw DaemonError.unreachable }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            for (i, b) in bytes.enumerated() { raw[i] = b }
        }
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard rc == 0 else { close(fd); throw DaemonError.unreachable }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        if let secs = timeoutSeconds, secs > 0 {
            var tv = timeval(tv_sec: secs, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        }
        return fd
    }

    static func writeAll(_ fd: Int32, _ data: Data) throws {
        var sent = 0
        try data.withUnsafeBytes { buf in
            guard let base = buf.baseAddress else { return }
            while sent < data.count {
                let n = write(fd, base + sent, data.count - sent)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw DaemonError.unreachable
                }
                if n == 0 { throw DaemonError.unreachable }
                sent += n
            }
        }
    }

    static func sendRequest(fd: Int32, method: String, path: String, body: Data?) throws {
        var head = "\(method) \(path) HTTP/1.1\r\nHost: airclipboard\r\nConnection: close\r\nAccept: */*\r\n"
        if let body {
            head += "Content-Type: application/json\r\nContent-Length: \(body.count)\r\n"
        }
        head += "\r\n"
        try writeAll(fd, Data(head.utf8) + (body ?? Data()))
    }

    static func readSome(_ fd: Int32) -> Data? {
        var buf = [UInt8](repeating: 0, count: 8192)
        while true {
            let n = read(fd, &buf, buf.count)
            if n > 0 { return Data(buf[0..<n]) }
            if n < 0 && errno == EINTR { continue }
            return nil
        }
    }

    /// Reads until the blank line; returns (status, header block, leftover body bytes).
    static func readHead(fd: Int32) throws -> (status: Int, headers: String, rest: Data) {
        var acc = Data()
        let sep = Data("\r\n\r\n".utf8)
        while acc.range(of: sep) == nil {
            guard acc.count <= maxHeaderBytes else { throw DaemonError.malformed }
            guard let chunk = readSome(fd) else { throw DaemonError.unreachable }
            acc.append(chunk)
        }
        guard let r = acc.range(of: sep) else { throw DaemonError.malformed }
        let headers = String(decoding: acc[..<r.lowerBound], as: UTF8.self)
        let parts = headers.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2, let status = Int(parts[1]) else { throw DaemonError.malformed }
        return (status, headers, Data(acc[r.upperBound...]))
    }

    static func request(
        path socketPath: String,
        method: String,
        route: String,
        body: Data? = nil,
        timeoutSeconds: Int? = defaultTimeoutSeconds
    ) throws -> Response {
        let fd = try connect(path: socketPath, timeoutSeconds: timeoutSeconds)
        defer { close(fd) }
        try sendRequest(fd: fd, method: method, path: route, body: body)
        let (status, headers, rest) = try readHead(fd: fd)
        var raw = rest
        while let chunk = readSome(fd) {
            guard raw.count + chunk.count <= maxBodyBytes else { throw DaemonError.malformed }
            raw.append(chunk)
        }
        let chunked = headers.lowercased().contains("transfer-encoding: chunked")
        return Response(status: status, body: chunked ? try dechunk(raw) : raw)
    }

    static func dechunk(_ data: Data) throws -> Data {
        var out = Data(), idx = data.startIndex
        let crlf = Data("\r\n".utf8)
        while true {
            guard let r = data.range(of: crlf, in: idx..<data.endIndex) else {
                throw DaemonError.malformed
            }
            let sizeLine = String(decoding: data[idx..<r.lowerBound], as: UTF8.self)
            let hexPart = sizeLine.split(separator: ";", maxSplits: 1).first
                .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            guard !hexPart.isEmpty,
                  hexPart.utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 70) || ($0 >= 97 && $0 <= 102) }),
                  let size = Int(hexPart, radix: 16),
                  size >= 0
            else { throw DaemonError.malformed }
            if size == 0 { return out }
            let start = r.upperBound
            let remaining = data.endIndex - start
            guard size <= remaining, remaining - size >= 2, out.count + size <= maxBodyBytes else {
                throw DaemonError.malformed
            }
            let end = start + size
            guard data[end] == 0x0D && data[end + 1] == 0x0A else {
                throw DaemonError.malformed
            }
            out.append(data[start..<end])
            idx = end + 2
        }
    }
}
