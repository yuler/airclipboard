import AppKit
import SwiftUI

struct HistoryPreviewPane: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var model: AppModel
    let item: HistoryItem?
    let activeGroupName: String
    let isBroadcasting: Bool
    let onPreview: (HistoryItem) -> Void

    @State private var loadingKey: String?
    @State private var failedKey: String?
    @State private var retryNonce = 0
    @State private var hoveringImage = false

    var body: some View {
        if let item {
            VStack(spacing: 0) {
                contentArea(for: item)
                Divider()
                informationSection(for: item)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
                Text("Select an item to preview")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func contentArea(for item: HistoryItem) -> some View {
        switch item.kind {
        case .text:
            ScrollView {
                Text(item.text)
                    .font(.system(size: 13))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .image:
            let _ = store.remoteImageRevision
            let loadKey = item.remoteID ?? item.id.uuidString
            VStack(spacing: 8) {
                if let nsImage = store.image(for: item) {
                    Button {
                        if hoveringImage {
                            hoveringImage = false
                            NSCursor.pop()
                        }
                        onPreview(item)
                    } label: {
                        Image(nsImage: nsImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(
                                        hoveringImage ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.1),
                                        lineWidth: hoveringImage ? 1.5 : 1
                                    )
                            )
                            .overlay(alignment: .bottomTrailing) {
                                if hoveringImage {
                                    Label("Open in Preview", systemImage: "plus.magnifyingglass")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(.black.opacity(0.68), in: Capsule())
                                        .padding(8)
                                }
                            }
                            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                    }
                    .buttonStyle(.plain)
                    .help(String(localized: "Open in Preview (⌘O)"))
                    .onHover { hovering in
                        if hovering {
                            if !hoveringImage {
                                hoveringImage = true
                                NSCursor.pointingHand.push()
                            }
                        } else if hoveringImage {
                            hoveringImage = false
                            NSCursor.pop()
                        }
                    }
                    .onDisappear {
                        if hoveringImage {
                            hoveringImage = false
                            NSCursor.pop()
                        }
                    }
                    .padding(14)
                } else if let remoteID = item.remoteID {
                    if failedKey == loadKey {
                        imageUnavailableView(for: item)
                    } else {
                        ZStack {
                            if let thumb = store.thumbnail(for: remoteID) {
                                Image(nsImage: thumb)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .opacity(0.55)
                                    .padding(14)
                            }
                            VStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Loading image…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    imageUnavailableView(for: item)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: "\(loadKey)-\(retryNonce)") {
                guard let remoteID = item.remoteID, store.image(for: item) == nil else {
                    if failedKey == loadKey { failedKey = nil }
                    if loadingKey == loadKey { loadingKey = nil }
                    return
                }
                loadingKey = loadKey
                failedKey = nil
                let loaded = await model.loadFullImage(id: remoteID, savedPath: item.imagePath)
                guard !Task.isCancelled else { return }
                if loadingKey == loadKey { loadingKey = nil }
                if loaded == nil {
                    failedKey = loadKey
                }
            }

        case .file:
            HistoryFilePreviewView(store: store, model: model, item: item, onPreview: onPreview)
        }
    }

    private func imageUnavailableView(for item: HistoryItem) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "photo")
                .font(.system(size: 32))
                .foregroundStyle(.tertiary)
            Text("Image preview unavailable")
                .font(.callout)
                .foregroundStyle(.secondary)
            if item.remoteID != nil {
                if model.isRunningOlderDaemon, let ver = model.status?.daemonVersion {
                    Text("Running older daemon (\(ver)). Restart daemon to enable image preview.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                } else {
                    Text("Image data expired or unavailable.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                HStack(spacing: 8) {
                    if model.isRunningOlderDaemon {
                        Button("Restart Daemon") {
                            Task {
                                await model.startOrRestartDaemon()
                                failedKey = nil
                                retryNonce &+= 1
                            }
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                    }
                    Button("Retry") {
                        failedKey = nil
                        retryNonce &+= 1
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                }
                .padding(.top, 2)
            }
        }
    }

    // MARK: - Raycast-style Information Table

    private struct InfoRow: Identifiable {
        let id: String
        let label: String
        let value: String
        var truncation: Text.TruncationMode = .tail
        var accentColor: Color? = nil
        var leadingDotColor: Color? = nil
    }

    private func informationSection(for item: HistoryItem) -> some View {
        let rows = infoRows(for: item)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Information")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if isBroadcasting {
                    HStack(spacing: 4) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Broadcasting…")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                    if idx > 0 {
                        Divider()
                            .opacity(0.45)
                    }
                    HStack(spacing: 12) {
                        Text(row.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 12)
                        HStack(spacing: 5) {
                            if let dot = row.leadingDotColor {
                                Circle()
                                    .fill(dot)
                                    .frame(width: 6, height: 6)
                            }
                            Text(row.value)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(row.accentColor ?? .primary)
                                .lineLimit(1)
                                .truncationMode(row.truncation)
                        }
                    }
                    .padding(.vertical, 5.5)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func infoRows(for item: HistoryItem) -> [InfoRow] {
        var rows: [InfoRow] = []

        rows.append(InfoRow(
            id: "source",
            label: String(localized: "Source"),
            value: item.source
        ))

        let syncValue: String
        let syncDot: Color
        if item.isSynced {
            syncValue = item.isLANOnly
                ? String(localized: "Synced (LAN) · \(activeGroupName)")
                : String(localized: "Synced · \(activeGroupName)")
            syncDot = .green
        } else {
            syncValue = String(localized: "Local only")
            syncDot = .secondary
        }
        rows.append(InfoRow(
            id: "sync",
            label: String(localized: "Sync"),
            value: syncValue,
            leadingDotColor: syncDot
        ))

        rows.append(InfoRow(
            id: "type",
            label: String(localized: "Type"),
            value: typeLabel(for: item)
        ))

        if let path = item.imagePath, !path.isEmpty {
            rows.append(InfoRow(
                id: "path",
                label: String(localized: "Path"),
                value: abbreviatePath(path),
                truncation: .middle
            ))
        }

        if let size = item.formattedByteSize {
            rows.append(InfoRow(
                id: "size",
                label: String(localized: "Size"),
                value: size
            ))
        } else if item.kind == .text {
            rows.append(InfoRow(
                id: "size",
                label: String(localized: "Characters"),
                value: "\(item.text.count)"
            ))
        }

        if let dim = item.dimensionsLabel {
            rows.append(InfoRow(
                id: "dimensions",
                label: String(localized: "Dimensions"),
                value: dim
            ))
        }

        if let dur = item.formattedDuration {
            rows.append(InfoRow(
                id: "duration",
                label: String(localized: "Duration"),
                value: dur
            ))
        }

        rows.append(InfoRow(
            id: "copied",
            label: String(localized: "Copied"),
            value: formattedCopiedDate(item.timestamp)
        ))

        return rows
    }

    private func typeLabel(for item: HistoryItem) -> String {
        switch item.kind {
        case .text:
            return item.isURL ? String(localized: "Link") : String(localized: "Text")
        case .image:
            return String(localized: "Image")
        case .file:
            if item.isVideo { return String(localized: "Video") }
            if item.isArchive { return String(localized: "Archive") }
            return String(localized: "File")
        }
    }

    private func abbreviatePath(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private func formattedCopiedDate(_ date: Date) -> String {
        let cal = Calendar.current
        let timeStr = date.formatted(date: .omitted, time: .shortened)
        if cal.isDateInToday(date) {
            return String(localized: "Today at \(timeStr)")
        }
        if cal.isDateInYesterday(date) {
            return String(localized: "Yesterday at \(timeStr)")
        }
        return date.formatted(.dateTime.month().day().hour().minute())
    }
}
