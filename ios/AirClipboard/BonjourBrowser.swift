import AirClipboardKit
import Foundation
import Network

/// Browses `_airclipboard._tcp` briefly and resolves each service to an `http://<ipv4>:<port>` Direct Endpoint.
/// Only the host app browses (on foreground); triggers just probe the cached results.
enum BonjourBrowser {
    static let serviceType = "_airclipboard._tcp"

    static func browse(seconds: Double = 3) async -> [URL] {
        let found = await services(seconds: seconds)
        return await withTaskGroup(of: URL?.self) { group in
            for endpoint in found {
                group.addTask { await resolve(endpoint) }
            }
            var urls: [URL] = []
            for await url in group {
                if let url { urls.append(url) }
            }
            return urls.sorted { $0.absoluteString < $1.absoluteString }
        }
    }

    private static func services(seconds: Double) async -> [NWEndpoint] {
        let browser = NWBrowser(for: .bonjour(type: serviceType, domain: nil), using: .tcp)
        let box = Box<[NWEndpoint]>([])
        browser.browseResultsChangedHandler = { results, _ in
            box.set(results.map(\.endpoint))
        }
        browser.start(queue: .global(qos: .userInitiated))
        try? await Task.sleep(for: .seconds(seconds))
        browser.cancel()
        return box.get()
    }

    private static func resolve(_ endpoint: NWEndpoint) async -> URL? {
        let params = NWParameters.tcp
        (params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        let connection = NWConnection(to: endpoint, using: params)
        let done = Box(false)
        return await withCheckedContinuation { (cont: CheckedContinuation<URL?, Never>) in
            @Sendable func finish(_ url: URL?) {
                guard done.swap(true) == false else { return }
                connection.cancel()
                cont.resume(returning: url)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if case .hostPort(let host, let port) = connection.currentPath?.remoteEndpoint {
                        let h = "\(host)".split(separator: "%").first.map(String.init) ?? "\(host)"
                        if let url = URL(string: "http://\(h):\(port.rawValue)"),
                           EndpointValidation.isAllowedDirectEndpointURL(url) {
                            finish(url)
                        } else {
                            finish(nil)
                        }
                    } else {
                        finish(nil)
                    }
                case .failed, .cancelled: finish(nil)
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { finish(nil) }
        }
    }
}

private final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T
    init(_ value: T) { self.value = value }
    func get() -> T { lock.withLock { value } }
    func set(_ v: T) { lock.withLock { value = v } }
    func swap(_ v: T) -> T { lock.withLock { let old = value; value = v; return old } }
}
