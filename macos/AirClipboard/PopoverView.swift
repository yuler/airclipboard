import AppKit
import SwiftUI

struct PopoverView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updater: AppUpdater
    @ObservedObject var hotKey: HotKeyManager
    let onOpenSettings: () -> Void
    let onOpenHistory: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let v = updater.availableVersion {
                Button { updater.checkForUpdates() } label: {
                    Label("Update available: \(v)", systemImage: "arrow.down.circle")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)
            }
            switch model.attachment {
            case .connecting:
                ProgressView().frame(maxWidth: .infinity)
            case .incompatible(let v):
                notice(String(localized: "A daemon (\(v)) with an incompatible API is running."))
                Button("Replace with bundled daemon") { Task { await model.replaceDaemon() } }
                    .buttonStyle(.borderedProminent)
            case .failed(let msg):
                notice(msg)
                Button("Start Daemon") { Task { await model.startOrRestartDaemon() } }
                    .buttonStyle(.borderedProminent)
            case .attached:
                if model.status?.paired == false {
                    UnpairedView(model: model)
                } else {
                    switch model.screen {
                    case .main:
                        content
                    case .pair:
                        PairView(model: model)
                    case .guest:
                        GuestView(model: model)
                    }
                }
            }
            Divider()
            historyHintBar
        }
        .padding(14)
        .frame(width: 340)
    }

    private var header: some View {
        HStack {
            Text("AirClipboard").font(.headline)
            if model.attachment == .attached, let st = model.status {
                statusBadge(for: st)
            }
            Spacer()
            if model.status?.paired == true {
                Button(model.paused ? "▶ Resume" : "⏸ Pause") { model.togglePause() }
                    .controlSize(.small)
            }
            Button {
                onOpenHistory()
            } label: {
                Image(systemName: "clock.arrow.circlepath")
            }
            .buttonStyle(.plain)
            .help(historyTooltip)
            Button {
                onOpenSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain)
            .help(String(localized: "Settings… (⌘,)"))
        }
    }

    private var historyTooltip: String {
        if hotKey.isEnabled {
            return String(localized: "Show Clipboard History (\(hotKey.shortcut.displayString))")
        }
        return String(localized: "Show Clipboard History")
    }

    private var historyHintBar: some View {
        Button {
            onOpenHistory()
        } label: {
            HStack {
                Label("Clipboard History", systemImage: "clock.arrow.circlepath")
                    .font(.caption)
                Spacer()
                if hotKey.isEnabled {
                    Text(hotKey.shortcut.displayString)
                        .font(.caption2.monospaced())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                }
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func statusBadge(for st: DaemonStatus) -> some View {
        if st.paused {
            badge(String(localized: "Paused"), color: .orange)
        } else if st.hasDirectError {
            badge(String(localized: "Port Conflict"), color: .red)
        } else if st.isDirectReady && st.connected {
            badge(String(localized: "LAN + Relay"), color: .green)
        } else if st.isDirectReady {
            badge(String(localized: "LAN Ready"), color: .green)
        } else if st.connected {
            badge(String(localized: "Relay"), color: .green)
        } else {
            badge(String(localized: "Offline"), color: .gray)
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.bold())
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(color.opacity(0.2), in: Capsule())
            .foregroundStyle(color == .gray ? .secondary : color)
    }

    @ViewBuilder private var content: some View {
        if let st = model.status, let err = st.directError, !err.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.caption)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Direct Port Unavailable")
                            .font(.caption.bold())
                            .foregroundStyle(.red)
                        Text(err)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button("Change Port in Settings…") {
                    onOpenSettings()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.red.opacity(0.35), lineWidth: 1))
        }

        if let warning = model.latestSkipWarning {
            SkipWarningCard(warning: warning) {
                model.dismissSkipWarning()
            }
        }

        if let peers = model.status?.connectedPeers, !peers.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Connected Devices").font(.caption).foregroundStyle(.secondary)
                ForEach(peers.prefix(3)) { peer in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 7, height: 7)
                        Text(peer.name)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Text(routeLabel(peer.route))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(Date(timeIntervalSince1970: TimeInterval(peer.lastSeenUnix)), style: .relative)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(8)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        }

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(model.recent.first.map { String(localized: "Current · from \($0.sender)") } ?? String(localized: "Current clipboard"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let r = model.recent.first {
                    Text(Date(timeIntervalSince1970: TimeInterval(r.ts)), style: .relative)
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(model.recent.first?.text ?? String(localized: "Nothing yet"))
                .font(.system(.callout, design: .monospaced)).lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            HStack {
                Button("↑ Push") { model.push() }.buttonStyle(.borderedProminent)
                Button("↓ Pull") { model.pull() }
            }.controlSize(.small)
        }

        VStack(alignment: .leading, spacing: 4) {
            Text("Recent payloads (memory only)").font(.caption).foregroundStyle(.secondary)
            ForEach(model.recent) { item in
                Button { model.write(item) } label: {
                    HStack {
                        Text(item.text).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 8)
                        Text(item.sender).font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }

        HStack {
            Button {
                model.screen = .pair
            } label: {
                Label("Pair", systemImage: "qrcode")
                    .frame(maxWidth: .infinity)
            }
            Button {
                model.screen = .guest
            } label: {
                Label(model.guests.isEmpty ? "Guest" : "Guest (Active)", systemImage: "link")
                    .frame(maxWidth: .infinity)
            }
        }
        .controlSize(.small)
    }

    private func notice(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
