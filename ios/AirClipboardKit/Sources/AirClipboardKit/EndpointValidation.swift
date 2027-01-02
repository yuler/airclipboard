import Foundation

/// Validation helpers for untrusted remote IDs and LAN/Tailscale direct endpoint URLs.
public enum EndpointValidation {
    public static let maxThumbnailDecodedBytes = 32 * 1024

    /// Validates an envelope message ID (1..64 safe ASCII chars, no path separators or traversal).
    public static func isValidMessageID(_ id: String) -> Bool {
        guard !id.isEmpty, id.utf8.count <= 64, id != ".", id != ".." else { return false }
        return id.utf8.allSatisfy { b in
            (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57)
                || b == 95 || b == 45 || b == 46
        }
    }

    /// Validates a `blob_id` or `batch_id` (`^[A-Za-z0-9_-]{8,64}$` per PROTOCOL.md §2.3).
    public static func isValidBlobID(_ id: String) -> Bool {
        guard id.utf8.count >= 8, id.utf8.count <= 64 else { return false }
        return id.utf8.allSatisfy { b in
            (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57)
                || b == 95 || b == 45
        }
    }

    /// Validates that a peer-supplied or Bonjour-discovered Direct Endpoint URL uses http/https,
    /// has no userinfo/path/query/fragment, and targets only private LAN or Tailscale addresses.
    public static func isAllowedDirectEndpointURL(_ url: URL) -> Bool {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = comps.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              comps.user == nil, comps.password == nil,
              comps.query == nil, comps.fragment == nil,
              comps.path.isEmpty || comps.path == "/",
              let host = comps.host?.lowercased(), !host.isEmpty
        else { return false }

        let trimmedHost = host.hasSuffix(".") ? String(host.dropLast()) : host
        if trimmedHost.hasSuffix(".local") || trimmedHost.hasSuffix(".ts.net") {
            return true
        }
        return isAllowedPrivateIPv4(trimmedHost)
    }

    /// Returns true for RFC1918 private IPv4 and Tailscale CGNAT (100.64.0.0/10) only.
    /// Explicitly rejects loopback (127/8), link-local (169.254/16), 0/8, multicast, and public IPs.
    public static func isAllowedPrivateIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        var octets: [UInt8] = []
        octets.reserveCapacity(4)
        for p in parts {
            guard let v = UInt8(p) else { return false }
            octets.append(v)
        }
        let a = octets[0], b = octets[1]
        if a == 10 { return true } // 10.0.0.0/8
        if a == 172 && (16...31).contains(b) { return true } // 172.16.0.0/12
        if a == 192 && b == 168 { return true } // 192.168.0.0/16
        if a == 100 && (64...127).contains(b) { return true } // 100.64.0.0/10 (Tailscale)
        return false
    }

    /// Caps base64 thumbnail payloads to 32 KiB decoded (PROTOCOL.md §1).
    public static func sanitizedThumbnailBase64(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        guard raw.utf8.count <= (maxThumbnailDecodedBytes * 4 / 3) + 16,
              let decoded = Data(base64Encoded: raw),
              !decoded.isEmpty,
              decoded.count <= maxThumbnailDecodedBytes
        else { return nil }
        return raw
    }
}

/// URLSessionTaskDelegate that refuses all HTTP redirects so Authorization and
/// X-Airclipboard-Channel headers are never forwarded across redirects.
final class NoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = NoRedirectSessionDelegate()

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
