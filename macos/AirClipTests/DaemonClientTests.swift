import XCTest
@testable import AirClip

final class DaemonClientTests: XCTestCase {
    func testStatusDecodes() throws {
        let s = try FakeSocketServer { _, fd in
            FakeSocketServer.reply(fd, body: #"{"api_version":2,"daemon_version":"1.0","paired":true,"connected":true,"paused":false,"route":"direct","channel_prefix":"ab","relay_url":"","direct_addr":"","device_name":"Mac"}"#)
        }
        let st = try DaemonClient(socketPath: s.path).status()
        XCTAssertEqual(st.apiVersion, 2)
        XCTAssertEqual(st.route, "direct")
        XCTAssertTrue(st.paired)
        XCTAssertEqual(s.requests.first?.path, "/status")
    }

    func testRecentDecodesChunked() throws {
        let s = try FakeSocketServer { _, fd in
            FakeSocketServer.reply(fd, body: #"[{"id":"a b","text":"hi","sender":"iPhone","direction":"received","route":"relay","ts":5}]"#, chunked: true)
        }
        let items = try DaemonClient(socketPath: s.path).recent()
        XCTAssertEqual(items.map(\.text), ["hi"])
        XCTAssertEqual(items[0].sender, "iPhone")
    }

    func testPostsAndPaths() throws {
        let s = try FakeSocketServer { _, fd in FakeSocketServer.reply(fd, body: "{}") }
        let c = DaemonClient(socketPath: s.path)
        try c.pause(); try c.resume(); try c.push(); try c.pull(); try c.writeRecent(id: "a b")
        XCTAssertEqual(s.requests.map { "\($0.method) \($0.path)" },
                       ["POST /pause", "POST /resume", "POST /push", "POST /pull", "POST /recent/a%20b/write"])
        XCTAssertEqual(s.requests[2].body, #"{"text":""}"#)
    }

    func testHTTPErrorAndUnreachable() throws {
        let s = try FakeSocketServer { _, fd in FakeSocketServer.reply(fd, status: 409, body: "unpaired") }
        XCTAssertThrowsError(try DaemonClient(socketPath: s.path).push()) {
            XCTAssertEqual($0 as? DaemonError, .http(409))
        }
        XCTAssertThrowsError(try DaemonClient(socketPath: "/tmp/ac-nonexistent.sock").status()) {
            XCTAssertEqual($0 as? DaemonError, .unreachable)
        }
    }

    func testEventsStream() async throws {
        let s = try FakeSocketServer { _, fd in
            let head = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nTransfer-Encoding: chunked\r\n\r\n"
            let ev = "data: {\"type\":\"clipboard_received\",\"sender\":\"iPhone\",\"route\":\"direct\",\"ts\":1}\n\n"
            let ev2 = "data: {\"type\":\"status_changed\",\"ts\":2}\n\n"
            try? UnixHTTP.writeAll(fd, Data(head.utf8))
            for e in [ev, ev2] {
                try? UnixHTTP.writeAll(fd, Data((String(e.utf8.count, radix: 16) + "\r\n" + e + "\r\n").utf8))
            }
            Thread.sleep(forTimeInterval: 1)
        }
        var got: [DaemonEvent] = []
        for await e in DaemonClient(socketPath: s.path).events() {
            got.append(e)
            if got.count == 2 { break }
        }
        XCTAssertEqual(got.map(\.type), ["clipboard_received", "status_changed"])
        XCTAssertEqual(got[0].sender, "iPhone")
    }

    func testDefaultSocketPath() {
        XCTAssertEqual(defaultSocketPath(env: ["AIRCLIP_SOCKET": "/x.sock"]), "/x.sock")
        XCTAssertEqual(defaultSocketPath(env: ["XDG_STATE_HOME": "/s"]), "/s/airclipboard/daemon.sock")
    }
}
