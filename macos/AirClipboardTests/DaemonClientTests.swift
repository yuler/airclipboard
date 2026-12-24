import XCTest
@testable import AirClipboard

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

    func testRecentDecodesImageWithoutTextField() throws {
        let json = """
        [
            {"id":"img-1","kind":"image","mime":"image/png","filename":"photo.png","byte_size":2048,"width":800,"height":600,"saved_path":"/tmp/img-1.png","sender":"iPhone","direction":"received","route":"direct","ts":100},
            {"id":"txt-1","text":"hello","sender":"Mac","direction":"sent","route":"relay","ts":99}
        ]
        """
        let s = try FakeSocketServer { _, fd in
            FakeSocketServer.reply(fd, body: json)
        }
        let items = try DaemonClient(socketPath: s.path).recent()
        XCTAssertEqual(items.count, 2)
        XCTAssertTrue(items[0].isImage)
        XCTAssertEqual(items[0].text, "")
        XCTAssertEqual(items[0].mime, "image/png")
        XCTAssertEqual(items[0].filename, "photo.png")
        XCTAssertEqual(items[0].byteSize, 2048)
        XCTAssertEqual(items[0].width, 800)
        XCTAssertEqual(items[0].height, 600)
        XCTAssertEqual(items[0].savedPath, "/tmp/img-1.png")
        XCTAssertFalse(items[1].isImage)
        XCTAssertEqual(items[1].text, "hello")
    }

    func testRecentMediaFetchesBytes() throws {
        let payload = "PNGDATA123"
        let s = try FakeSocketServer { _, fd in
            FakeSocketServer.reply(fd, body: payload)
        }
        let data = try DaemonClient(socketPath: s.path).recentMedia(id: "img 1")
        XCTAssertEqual(String(data: data, encoding: .utf8), payload)
        XCTAssertEqual(s.requests.first?.method, "GET")
        XCTAssertEqual(s.requests.first?.path, "/recent/img%201/media")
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
            XCTAssertEqual($0 as? DaemonError, .serverError(409, "unpaired"))
        }
        let empty = try FakeSocketServer { _, fd in FakeSocketServer.reply(fd, status: 409, body: "") }
        XCTAssertThrowsError(try DaemonClient(socketPath: empty.path).push()) {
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
        XCTAssertEqual(defaultSocketPath(env: ["AIRCLIPBOARD_SOCKET": "/x.sock"]), "/x.sock")
        XCTAssertEqual(defaultSocketPath(env: ["XDG_STATE_HOME": "/s"]), "/s/airclipboard/daemon.sock")
    }

    func testPairingEndpoints() throws {
        let statusJSON = #"{"api_version":2,"daemon_version":"1.0","paired":true,"connected":true,"paused":false,"route":"relay","device_name":"Mac"}"#
        let s = try FakeSocketServer { req, fd in
            switch (req.method, req.path) {
            case ("GET", "/pairing-uri"):
                FakeSocketServer.reply(fd, body: #"{"pairing_uri":"airclipboard://pair?s=abc"}"#)
            default:
                FakeSocketServer.reply(fd, body: statusJSON)
            }
        }
        let c = DaemonClient(socketPath: s.path)
        let st1 = try c.initNew()
        let st2 = try c.pair(uri: "airclipboard://pair?s=xyz")
        let uri = try c.pairingURI()
        let st3 = try c.reset()

        XCTAssertTrue(st1.paired)
        XCTAssertTrue(st2.paired)
        XCTAssertEqual(uri, "airclipboard://pair?s=abc")
        XCTAssertTrue(st3.paired)
        XCTAssertEqual(s.requests.map { "\($0.method) \($0.path)" },
                       ["POST /init", "POST /pair", "GET /pairing-uri", "POST /reset"])
        XCTAssertEqual(s.requests[1].body, #"{"uri":"airclipboard://pair?s=xyz"}"#)
    }

    func testGuestEndpoints() throws {
        let sessionJSON = #"{"channel_id":"g 1","mode":"write-only","guest_url":"https://relay.example/guest#c=g1&k=abc&m=w","expires_at":1700000600}"#
        let s = try FakeSocketServer { req, fd in
            switch (req.method, req.path) {
            case ("GET", "/guest"):
                FakeSocketServer.reply(fd, body: "[\(sessionJSON)]")
            case ("POST", "/guest"):
                FakeSocketServer.reply(fd, body: sessionJSON)
            case ("DELETE", "/guest/g%201"):
                FakeSocketServer.reply(fd, body: #"{"ok":true,"channel_id":"g 1"}"#)
            default:
                FakeSocketServer.reply(fd, status: 404, body: "not found")
            }
        }
        let c = DaemonClient(socketPath: s.path)
        let created = try c.createGuest(mode: .writeOnly, ttlSeconds: 600)
        let list = try c.listGuests()
        try c.closeGuest(channelId: "g 1")

        XCTAssertEqual(created.channelId, "g 1")
        XCTAssertEqual(created.mode, .writeOnly)
        XCTAssertEqual(created.expiresAt, 1700000600)
        XCTAssertEqual(list, [created])
        XCTAssertEqual(s.requests.map { "\($0.method) \($0.path)" },
                       ["POST /guest", "GET /guest", "DELETE /guest/g%201"])
    }

    func testPushFileAndDownloadRecent() throws {
        let s = try FakeSocketServer { req, fd in
            if req.method == "POST" && req.path == "/push" {
                FakeSocketServer.reply(fd, body: #"{"ok":true}"#)
            } else if req.method == "POST" && req.path == "/recent/vid%201/download" {
                FakeSocketServer.reply(fd, body: #"{"saved_path":"/tmp/clip.mp4"}"#)
            } else {
                FakeSocketServer.reply(fd, status: 404, body: "not found")
            }
        }
        let c = DaemonClient(socketPath: s.path)
        try c.pushFile(
            path: "/tmp/clip.mp4",
            mime: "video/mp4",
            filename: "clip.mp4",
            duration: 42.5,
            width: 1920,
            height: 1080,
            thumbnailBase64: "AAAA"
        )
        let savedPath = try c.downloadRecent(id: "vid 1")
        XCTAssertEqual(savedPath, "/tmp/clip.mp4")
        XCTAssertEqual(s.requests.map { "\($0.method) \($0.path)" },
                       ["POST /push", "POST /recent/vid%201/download"])
        let pushBody = try XCTUnwrap(s.requests.first?.body.data(using: .utf8))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: pushBody) as? [String: Any])
        XCTAssertEqual(json["file_path"] as? String, "/tmp/clip.mp4")
        XCTAssertEqual(json["mime"] as? String, "video/mp4")
        XCTAssertEqual(json["filename"] as? String, "clip.mp4")
        XCTAssertEqual(json["duration"] as? Double, 42.5)
        XCTAssertEqual(json["width"] as? Int, 1920)
        XCTAssertEqual(json["height"] as? Int, 1080)
        XCTAssertEqual(json["thumbnail_base64"] as? String, "AAAA")
    }

    func testRecentDecodesVideoLANFields() throws {
        let json = """
        [
            {"id":"vid-1","kind":"file","mime":"video/mp4","filename":"clip.mp4","byte_size":15000000,"width":1920,"height":1080,"duration":42.5,"thumbnail":"AQID","blob_id":"blob_abc12345","lan_only":true,"direct_urls":["http://192.168.1.5:8765"],"sender":"iPhone","direction":"received","route":"direct","ts":100}
        ]
        """
        let s = try FakeSocketServer { _, fd in
            FakeSocketServer.reply(fd, body: json)
        }
        let items = try DaemonClient(socketPath: s.path).recent()
        XCTAssertEqual(items.count, 1)
        let item = items[0]
        XCTAssertTrue(item.isFile)
        XCTAssertEqual(item.duration, 42.5)
        XCTAssertEqual(item.thumbnail, "AQID")
        XCTAssertEqual(item.blobId, "blob_abc12345")
        XCTAssertEqual(item.lanOnly, true)
        XCTAssertEqual(item.directUrls, ["http://192.168.1.5:8765"])
    }
}
