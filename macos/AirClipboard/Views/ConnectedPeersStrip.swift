import SwiftUI

struct ConnectedPeersStrip: View {
    let peers: [PeerInfo]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text("Connected Devices")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                if !peers.isEmpty {
                    Text("· \(peers.count)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }

            if peers.isEmpty {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.secondary.opacity(0.45))
                        .frame(width: 6, height: 6)
                    Text("No other devices connected")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.quaternary.opacity(0.45), in: Capsule())
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(peers) { peer in
                            peerChip(peer)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
    }

    private func peerChip(_ peer: PeerInfo) -> some View {
        let routeLabel = Self.routeLabel(for: peer.route)
        let isLAN = routeLabel == "LAN"
        return HStack(spacing: 5) {
            Circle()
                .fill(Color.green)
                .frame(width: 6, height: 6)
            Text(peer.name.isEmpty ? String(localized: "Device") : peer.name)
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            if !routeLabel.isEmpty {
                Text(routeLabel)
                    .font(.system(size: 9, weight: .semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        (isLAN ? Color.green : Color.accentColor).opacity(0.16),
                        in: Capsule()
                    )
                    .foregroundStyle(isLAN ? Color.green : Color.accentColor)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.quaternary.opacity(0.55), in: Capsule())
    }

    static func routeLabel(for route: String) -> String {
        switch route.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "direct", "lan":
            return "LAN"
        case "relay":
            return "Relay"
        case "":
            return ""
        default:
            return route.uppercased()
        }
    }
}
