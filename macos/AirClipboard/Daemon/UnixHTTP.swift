import Foundation
import Darwin

/// Minimal HTTP/1.1 over a Unix domain socket (URLSession cannot dial unix sockets).
enum UnixHTTP {
    struct Response { var status: Int; var body: Data }

    static func connect(path: String) throws -> Int32 {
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
        return fd
    }

    static func writeAll(_ fd: Int32, _ data: Data) throws {
        var sent = 0
        try data.withUnsafeBytes { buf in
            while sent < data.count {
                let n = write(fd, buf.baseAddress! + sent, data.count - sent)
                if n <= 0 { throw DaemonError.unreachable }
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
        let n = read(fd, &buf, buf.count)
        return n > 0 ? Data(buf[0..<n]) : nil
    }

    /// Reads until the blank line; returns (status, header block, leftover body bytes).
    static func readHead(fd: Int32) throws -> (status: Int, headers: String, rest: Data) {
        var acc = Data()
        let sep = Data("\r\n\r\n".utf8)
        while acc.range(of: sep) == nil {
            guard let chunk = readSome(fd) else { throw DaemonError.unreachable }
            acc.append(chunk)
        }
        let r = acc.range(of: sep)!
        let headers = String(decoding: acc[..<r.lowerBound], as: UTF8.self)
        let parts = headers.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2, let status = Int(parts[1]) else { throw DaemonError.malformed }
        return (status, headers, Data(acc[r.upperBound...]))
    }

    static func request(path socketPath: String, method: String, route: String, body: Data? = nil) throws -> Response {
        let fd = try connect(path: socketPath)
        defer { close(fd) }
        try sendRequest(fd: fd, method: method, path: route, body: body)
        let (status, headers, rest) = try readHead(fd: fd)
        var raw = rest
        while let chunk = readSome(fd) { raw.append(chunk) }
        let chunked = headers.lowercased().contains("transfer-encoding: chunked")
        return Response(status: status, body: chunked ? try dechunk(raw) : raw)
    }

    static func dechunk(_ data: Data) throws -> Data {
        var out = Data(), idx = data.startIndex
        let crlf = Data("\r\n".utf8)
        while true {
            guard let r = data.range(of: crlf, in: idx..<data.endIndex),
                  let size = Int(String(decoding: data[idx..<r.lowerBound], as: UTF8.self), radix: 16)
            else { throw DaemonError.malformed }
            if size == 0 { return out }
            let start = r.upperBound
            guard start + size <= data.endIndex else { throw DaemonError.malformed }
            out.append(data[start..<start + size])
            idx = start + size + 2
            if idx > data.endIndex { throw DaemonError.malformed }
        }
    }
}
