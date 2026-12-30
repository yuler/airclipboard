import AirClipboardKit
import SwiftUI
import UIKit

/// Groups consecutive or shared-`batchID` history entries into display rows.
enum HistoryDisplayEntry: Identifiable {
    case single(ClipboardHistoryItem)
    case batch(batchID: String, items: [ClipboardHistoryItem])

    var id: String {
        switch self {
        case .single(let item): return item.id.uuidString
        case .batch(let batchID, _): return "batch-\(batchID)"
        }
    }

    static func group(_ items: [ClipboardHistoryItem]) -> [HistoryDisplayEntry] {
        var result: [HistoryDisplayEntry] = []
        var groupedIndices: [String: Int] = [:]

        for item in items {
            if let bid = item.batchID, !bid.isEmpty {
                if let idx = groupedIndices[bid], case .batch(let id, var list) = result[idx] {
                    list.append(item)
                    list.sort { ($0.batchIndex ?? 0) < ($1.batchIndex ?? 0) }
                    result[idx] = .batch(batchID: id, items: list)
                } else {
                    groupedIndices[bid] = result.count
                    result.append(.batch(batchID: bid, items: [item]))
                }
            } else {
                result.append(.single(item))
            }
        }
        return result
    }
}

/// Collapsed collage row representing a multi-item batch in iOS History.
struct BatchHistoryRow: View {
    let batchID: String
    let items: [ClipboardHistoryItem]
    let onTap: () -> Void
    let onSaveAll: () -> Void

    @Environment(AppModel.self) private var model

    private var totalBytes: Int {
        items.reduce(0) { $0 + ($1.byteSize ?? 0) }
    }

    private var lanCount: Int {
        items.filter(\.lanOnly).count
    }

    private var isPureMedia: Bool {
        items.allSatisfy { $0.kind == .image || $0.isVideo }
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                collageThumbnail
                VStack(alignment: .leading, spacing: 3) {
                    let expected = items.first?.batchTotal ?? items.count
                    let countLabel = items.count < expected
                        ? "\(items.count)/\(expected) items"
                        : "\(items.count) items"
                    let sizeLabel = ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .binary)
                    Text("\(countLabel) · \(sizeLabel)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if let dev = items.first?.deviceName {
                            Text(dev)
                        }
                        if lanCount > 0 {
                            Text("\(lanCount) LAN")
                                .foregroundStyle(.blue)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 4)
                if isPureMedia {
                    Button("Save All", action: onSaveAll)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private var collageThumbnail: some View {
        let previewItems = Array(items.prefix(4))
        return LazyVGrid(columns: [GridItem(.fixed(21), spacing: 2), GridItem(.fixed(21), spacing: 2)], spacing: 2) {
            ForEach(0..<4, id: \.self) { idx in
                if idx < previewItems.count, let img = thumbImage(for: previewItems[idx]) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 21, height: 21)
                        .clipped()
                } else if idx == 3, items.count > 4 {
                    Color.black.opacity(0.65)
                        .frame(width: 21, height: 21)
                        .overlay {
                            Text("+\(items.count - 3)")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                        }
                } else if idx < previewItems.count {
                    FileTypeBadgeView(
                        mime: previewItems[idx].mime,
                        filename: previewItems[idx].filename,
                        size: .mini
                    )
                } else {
                    Color(.tertiarySystemFill)
                        .frame(width: 21, height: 21)
                }
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func thumbImage(for item: ClipboardHistoryItem) -> UIImage? {
        if let thumb = item.thumbnailBase64, let data = Data(base64Encoded: thumb) {
            return UIImage(data: data)
        }
        if item.kind == .image, let url = model.historyStore.mediaURL(for: item), let data = try? Data(contentsOf: url) {
            return UIImage(data: data)
        }
        return nil
    }
}

/// Sheet showing all items in a batch so the user can save all or inspect individual items.
struct BatchHistoryDetailSheet: View {
    let batchID: String
    let onSelectItem: (UUID) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var savingAll = false

    private var items: [ClipboardHistoryItem] {
        model.history
            .filter { $0.batchID == batchID }
            .sorted { ($0.batchIndex ?? 0) < ($1.batchIndex ?? 0) }
    }

    private var isPureMedia: Bool {
        !items.isEmpty && items.allSatisfy { $0.kind == .image || $0.isVideo }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    Button {
                        dismiss()
                        onSelectItem(item.id)
                    } label: {
                        HStack(spacing: 12) {
                            batchItemBadge(for: item)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.filename ?? "Item")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    if let size = item.byteSize {
                                        Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .binary))
                                    }
                                    if item.needsDownload {
                                        Text("LAN only · Tap to download")
                                            .foregroundStyle(.blue)
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            .navigationTitle("Batch (\(items.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                if isPureMedia {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(savingAll ? "Saving…" : "Save All") {
                            savingAll = true
                            Task {
                                _ = await model.saveBatchMediaToPhotos(items)
                                savingAll = false
                            }
                        }
                        .disabled(savingAll)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func batchItemBadge(for item: ClipboardHistoryItem) -> some View {
        switch item.kind {
        case .image:
            if let data = AirClipboardService.history.mediaData(for: item),
               let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else {
                FileTypeBadgeView(mime: item.mime ?? "image/png", filename: item.filename, size: .compact)
            }
        case .file:
            if item.isVideo {
                VideoThumbnailBadgeView(item: item, width: 40, height: 40)
            } else {
                FileTypeBadgeView(mime: item.mime, filename: item.filename, size: .compact)
            }
        case .text:
            FileTypeBadgeView(mime: "text/plain", filename: item.filename, size: .compact)
        }
    }
}
