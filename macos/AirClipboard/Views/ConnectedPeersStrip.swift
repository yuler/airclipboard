import SwiftUI

struct ConnectedPeersStrip: View {
    let peers: [PeerInfo]
    var now: Date = Date()

    var body: some View {
        if !peers.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("DEVICES")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(peers.count) online")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                VStack(spacing: 2) {
                    ForEach(Array(peers.prefix(4))) { peer in
                        peerRow(peer)
                    }
                }
            }
        }
    }

    private func peerRow(_ peer: PeerInfo) -> some View {
        let routeLabel = Self.routeLabel(for: peer.route)
        let relativeTime = MediaFormatters.compactRelativeTime(from: peer.lastSeenUnix, now: now)
        return HStack(spacing: 8) {
            Image(systemName: "iphone")
                .font(.caption)
                .foregroundStyle(Color.accentColor)
                .frame(width: 14)

            Text(peer.name.isEmpty ? String(localized: "Device") : peer.name)
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)

            if !routeLabel.isEmpty {
                Text(routeLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if !relativeTime.isEmpty {
                Text(relativeTime)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
    }

    static func routeLabel(for route: String) -> String {
        switch route.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "direct", "lan":
            return String(localized: "LAN Direct")
        case "relay", "relay_connected":
            return String(localized: "Relay")
        case "direct+relay":
            return String(localized: "LAN + Relay")
        case "guest":
            return String(localized: "Guest")
        case "":
            return ""
        default:
            return route.uppercased()
        }
    }
}
