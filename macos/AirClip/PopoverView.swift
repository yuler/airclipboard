import SwiftUI

struct PopoverView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            switch model.attachment {
            case .connecting:
                ProgressView().frame(maxWidth: .infinity)
            case .incompatible(let v):
                notice(String(localized: "A daemon (\(v)) with an incompatible API is running."))
                Button("Replace with bundled daemon") { Task { await model.replaceDaemon() } }
            case .failed(let msg):
                notice(msg)
                Button("Retry") { Task { await model.attach() } }
            case .attached:
                if model.status?.paired == false {
                    notice(String(localized: "This device is not paired yet."))
                } else {
                    content
                }
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 340)
    }

    private var header: some View {
        HStack {
            Text("AirClip").font(.headline)
            if model.attachment == .attached, let st = model.status {
                Text(st.connected ? routeLabel(st.route) : String(localized: "Offline"))
                    .font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background((st.connected ? Color.green : Color.gray).opacity(0.2), in: Capsule())
            }
            Spacer()
            if model.status?.paired == true {
                Button(model.paused ? "▶ Resume" : "⏸ Pause") { model.togglePause() }
                    .controlSize(.small)
            }
        }
    }

    @ViewBuilder private var content: some View {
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
    }

    private var footer: some View {
        HStack {
            Button("Quit AirClip") { model.quit() }
            Spacer()
            Button("Stop Syncing & Quit") { model.stopSyncingAndQuit() }
        }.controlSize(.small)
    }

    private func notice(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
