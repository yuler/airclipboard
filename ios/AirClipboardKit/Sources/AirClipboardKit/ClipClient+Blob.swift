import Foundation

// Streaming LAN Direct blob download and upload (PROTOCOL.md §5 & §5.1).

extension ClipClient {
    /// Downloads and decrypts an `ACBL` v1 blob from reachable Direct Endpoints (`candidates` first, then validated `directURLs`).
    /// Streams to disk so large files never spike RAM. Returns the decrypted temporary file URL.
    public func downloadBlob(
        blobID: String,
        directURLs: [URL] = [],
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        guard EndpointValidation.isValidBlobID(blobID) else { throw ClipError.decryptFailed }
        let safePeerURLs = directURLs.filter(EndpointValidation.isAllowedDirectEndpointURL)
        // Prefer locally trusted candidates ahead of peer-supplied direct_urls.
        let ordered = uniqueDirectURLs(candidates + safePeerURLs)
        guard !ordered.isEmpty else { throw ClipError.lanRequired }

        let reachable = await reachableDirectEndpoints(from: ordered)
        guard !reachable.isEmpty else { throw ClipError.lanRequired }

        var lastDecryptError: Error?
        for base in reachable {
            try Task.checkCancellation()
            var req = URLRequest(url: base.appending(component: "blobs").appending(component: blobID))
            req.httpMethod = "GET"
            req.setValue(keys.channelID, forHTTPHeaderField: Self.channelHeader)

            let encTempURL: URL
            do {
                encTempURL = try await Self.streamDownload(request: req) { fraction in
                    progress(min(0.95, max(0, fraction * 0.95)))
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                continue
            }

            let plainTempURL = FileManager.default.temporaryDirectory
                .appending(path: "airclipboard-blob-plain-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: encTempURL) }

            do {
                _ = try BlobCrypto.decryptFile(
                    at: encTempURL,
                    to: plainTempURL,
                    encKey: keys.encKey,
                    channelID: keys.channelID,
                    blobID: blobID
                )
                progress(1.0)
                return plainTempURL
            } catch {
                try? FileManager.default.removeItem(at: plainTempURL)
                lastDecryptError = error
            }
        }

        if let lastDecryptError {
            throw lastDecryptError
        }
        throw ClipError.lanRequired
    }

    /// Encrypts `fileURL` into an `ACBL` v1 blob, streams `POST /blobs/{blob_id}` to reachable Direct Endpoints,
    /// and broadcasts the metadata-only `WireEnvelope` (`lan_only: true`) over the normal routes.
    public func pushLargeFile(
        fileURL: URL,
        mime: String,
        filename: String,
        duration: Double? = nil,
        width: Int? = nil,
        height: Int? = nil,
        thumbnailBase64: String? = nil,
        batchID: String? = nil,
        batchIndex: Int? = nil,
        batchTotal: Int? = nil,
        now: Date = .now,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> (outcome: PushOutcome, blobID: String, directURLs: [String]) {
        let size = try fileByteSize(at: fileURL)
        guard size >= 1 else { throw ClipError.emptyText }
        guard size <= Self.maxLANBlobBytes else { throw ClipError.tooLarge(bytes: size) }

        let ordered = uniqueDirectURLs(candidates)
        guard !ordered.isEmpty else { throw ClipError.lanRequired }

        let reachable = await reachableDirectEndpoints(from: ordered)
        guard !reachable.isEmpty else { throw ClipError.lanRequired }

        let blobID = Self.generateBlobID()
        let encTempURL = FileManager.default.temporaryDirectory
            .appending(path: "airclipboard-blob-enc-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: encTempURL) }

        let plainCount = try BlobCrypto.encryptFile(
            at: fileURL,
            to: encTempURL,
            encKey: keys.encKey,
            channelID: keys.channelID,
            blobID: blobID
        )
        progress(0.05)

        var uploadedBases: [URL] = []
        for base in reachable {
            try Task.checkCancellation()
            var req = URLRequest(url: base.appending(component: "blobs").appending(component: blobID))
            req.httpMethod = "POST"
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            req.setValue(keys.channelID, forHTTPHeaderField: Self.channelHeader)
            // Filename stays strictly inside the E2EE ClipboardPayload (never sent in cleartext HTTP headers).

            do {
                let status = try await Self.streamUpload(request: req, fileURL: encTempURL) { fraction in
                    progress(0.05 + min(0.90, max(0, fraction * 0.90)))
                }
                if (200..<300).contains(status) {
                    uploadedBases.append(base)
                    break
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                continue
            }
        }

        guard !uploadedBases.isEmpty else { throw ClipError.lanRequired }

        let directURLStrings = uploadedBases.map(\.absoluteString)
        let payload = ClipboardPayload(
            kind: ClipboardPayloadKind.file.rawValue,
            text: "",
            mime: mime,
            filename: filename,
            data: nil,
            byteSize: Int(plainCount),
            width: width,
            height: height,
            duration: duration,
            thumbnail: thumbnailBase64,
            blobID: blobID,
            lanOnly: true,
            directURLs: directURLStrings,
            batchID: batchID,
            batchIndex: batchIndex,
            batchTotal: batchTotal,
            sender: pairing.deviceName,
            ts: Int64(now.timeIntervalSince1970)
        )
        let env = try WireEnvelope.seal(payload, keys: keys, senderID: pairing.senderID)
        let outcome = try await broadcastEnvelope(env, isMedia: false)
        progress(1.0)
        return (outcome, blobID, directURLStrings)
    }

    // MARK: Internal Helpers

    private func fileByteSize(at url: URL) throws -> Int {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize else { throw ClipError.emptyText }
        return size
    }

    private func uniqueDirectURLs(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        var out: [URL] = []
        for u in urls {
            let key = u.absoluteString.hasSuffix("/") ? String(u.absoluteString.dropLast()) : u.absoluteString
            if seen.insert(key).inserted {
                out.append(u)
            }
        }
        return out
    }

    private func reachableDirectEndpoints(from urls: [URL]) async -> [URL] {
        let probeTimeout = max(directTimeout, 1.0)
        return await withTaskGroup(of: (Int, URL?).self) { group in
            for (idx, base) in urls.enumerated() {
                group.addTask {
                    let req = URLRequest(url: base.appending(path: "healthz"))
                    let ok = (try? await send(req, timeout: probeTimeout))?.1 == 200
                    return (idx, ok ? base : nil)
                }
            }
            var hits: [(Int, URL)] = []
            for await (idx, url) in group {
                if let url { hits.append((idx, url)) }
            }
            return hits.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    static func generateBlobID() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        return Base64URL.encode(Data(bytes))
    }

    // MARK: Streaming URLSession Delegates

    private static func streamDownload(
        request: URLRequest,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let delegate = BlobDownloadDelegate(progress: progress)
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 600
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        let task = session.downloadTask(with: request)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if delegate.start(continuation: continuation, session: session, task: task) {
                    task.resume()
                }
            }
        } onCancel: {
            delegate.cancel()
        }
    }

    private static func streamUpload(
        request: URLRequest,
        fileURL: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> Int {
        let delegate = BlobUploadDelegate(progress: progress)
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 600
        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
        let task = session.uploadTask(with: request, fromFile: fileURL)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if delegate.start(continuation: continuation, session: session, task: task) {
                    task.resume()
                }
            }
        } onCancel: {
            delegate.cancel()
        }
    }
}

private final class BlobDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    // 1 GiB plaintext + ACBL v1 framing overhead (~37 bytes per 1 MiB chunk).
    private static let maxEncryptedBytes: Int64 = Int64(ClipClient.maxLANBlobBytes) + 64 * 1024 * 1024

    private let lock = NSLock()
    private let progress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var isCancelled = false
    private var exceededSizeLimit = false
    private var movedURL: URL?

    init(progress: @escaping @Sendable (Double) -> Void) {
        self.progress = progress
    }

    func start(
        continuation: CheckedContinuation<URL, Error>,
        session: URLSession,
        task: URLSessionDownloadTask
    ) -> Bool {
        let alreadyCancelled: Bool = lock.withLock {
            if self.isCancelled {
                return true
            }
            self.continuation = continuation
            self.session = session
            self.task = task
            return false
        }
        if alreadyCancelled {
            session.invalidateAndCancel()
            continuation.resume(throwing: CancellationError())
            return false
        }
        return true
    }

    func cancel() {
        let (task, sess): (URLSessionDownloadTask?, URLSession?) = lock.withLock {
            self.isCancelled = true
            return (self.task, self.session)
        }
        task?.cancel()
        sess?.invalidateAndCancel()
    }

    private func finish(_ result: Result<URL, Error>) {
        let (cont, sess): (CheckedContinuation<URL, Error>?, URLSession?) = lock.withLock {
            let c = self.continuation
            let s = self.session
            self.continuation = nil
            self.session = nil
            self.task = nil
            return (c, s)
        }
        sess?.finishTasksAndInvalidate()
        if let cont {
            switch result {
            case .success(let url): cont.resume(returning: url)
            case .failure(let err): cont.resume(throwing: err)
            }
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        if totalBytesWritten > Self.maxEncryptedBytes || totalBytesExpectedToWrite > Self.maxEncryptedBytes {
            lock.withLock { self.exceededSizeLimit = true }
            downloadTask.cancel()
            return
        }
        var expected = totalBytesExpectedToWrite
        if expected <= 0,
           let http = downloadTask.response as? HTTPURLResponse,
           let header = http.value(forHTTPHeaderField: ClipClient.plainSizeHeader),
           let plain = Int64(header), plain > 0 {
            expected = plain
        }
        if expected > 0 {
            progress(min(1.0, max(0.0, Double(totalBytesWritten) / Double(expected))))
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            finish(.failure(ClipError.relayStatus(status)))
            return
        }
        let dest = FileManager.default.temporaryDirectory
            .appending(path: "airclipboard-blob-dl-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            lock.withLock { self.movedURL = dest }
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            let (url, tooLarge): (URL?, Bool) = lock.withLock {
                (self.movedURL, self.exceededSizeLimit)
            }
            if let url {
                try? FileManager.default.removeItem(at: url)
            }
            if tooLarge {
                finish(.failure(ClipError.tooLarge(bytes: ClipClient.maxLANBlobBytes + 1)))
            } else if (error as NSError).code == NSURLErrorCancelled {
                finish(.failure(CancellationError()))
            } else {
                finish(.failure(ClipError.network(error.localizedDescription)))
            }
            return
        }
        if let url = lock.withLock({ self.movedURL }) {
            finish(.success(url))
        } else {
            finish(.failure(ClipError.lanRequired))
        }
    }
}

private final class BlobUploadDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let progress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<Int, Error>?
    private var session: URLSession?
    private var task: URLSessionUploadTask?
    private var isCancelled = false

    init(progress: @escaping @Sendable (Double) -> Void) {
        self.progress = progress
    }

    func start(
        continuation: CheckedContinuation<Int, Error>,
        session: URLSession,
        task: URLSessionUploadTask
    ) -> Bool {
        let alreadyCancelled: Bool = lock.withLock {
            if self.isCancelled {
                return true
            }
            self.continuation = continuation
            self.session = session
            self.task = task
            return false
        }
        if alreadyCancelled {
            session.invalidateAndCancel()
            continuation.resume(throwing: CancellationError())
            return false
        }
        return true
    }

    func cancel() {
        let (task, sess): (URLSessionUploadTask?, URLSession?) = lock.withLock {
            self.isCancelled = true
            return (self.task, self.session)
        }
        task?.cancel()
        sess?.invalidateAndCancel()
    }

    private func finish(_ result: Result<Int, Error>) {
        let (cont, sess): (CheckedContinuation<Int, Error>?, URLSession?) = lock.withLock {
            let c = self.continuation
            let s = self.session
            self.continuation = nil
            self.session = nil
            self.task = nil
            return (c, s)
        }
        sess?.finishTasksAndInvalidate()
        if let cont {
            switch result {
            case .success(let code): cont.resume(returning: code)
            case .failure(let err): cont.resume(throwing: err)
            }
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        if totalBytesExpectedToSend > 0 {
            progress(min(1.0, max(0.0, Double(totalBytesSent) / Double(totalBytesExpectedToSend))))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            if (error as NSError).code == NSURLErrorCancelled {
                finish(.failure(CancellationError()))
            } else {
                finish(.failure(ClipError.network(error.localizedDescription)))
            }
            return
        }
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        finish(.success(status))
    }
}
