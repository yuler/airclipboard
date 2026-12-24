import AirClipboardKit
import SwiftUI
import UIKit

/// Read-only confirmation sheet presented before broadcasting text, an image, a video, or a file
/// so the user can inspect the exact content and size before sending it to the group.
struct BroadcastConfirmSheet: View {
    let draft: PendingBroadcast
    let targetName: String
    let isBusy: Bool
    let onConfirm: () -> Void
    let onCancel: () -> Void

    private var byteCount: Int {
        switch draft.content {
        case .text(let text): text.utf8.count
        case .image(let data, _, _, _, _): data.count
        case .file(let data, _, _): data.count
        case .largeFile(_, _, _, let byteSize, _, _, _, _): byteSize
        }
    }

    private var isOversized: Bool {
        switch draft.content {
        case .text: byteCount > ClipClient.maxTextBytes
        case .image, .file: byteCount > ClipClient.maxMediaBytes
        case .largeFile: byteCount > ClipClient.maxLANBlobBytes
        }
    }

    private var limitMessage: String {
        switch draft.content {
        case .text: AppLanguage.text("Text exceeds the 64 KiB broadcast limit.")
        case .image, .file: AppLanguage.text("File exceeds the 4 MiB broadcast limit.")
        case .largeFile: AppLanguage.text("File exceeds the 100 MiB LAN broadcast limit.")
        }
    }

    private var sizeSummary: String {
        let formattedBytes = ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .binary)
        switch draft.content {
        case .text(let text):
            return AppLanguage.text("\(text.count) chars · \(formattedBytes)")
        case .image(_, _, _, let w, let h):
            if let w, let h, w > 0, h > 0 {
                return "\(w)×\(h) · \(formattedBytes)"
            }
            return formattedBytes
        case .file(_, _, let filename):
            return "\(filename) · \(formattedBytes)"
        case .largeFile(_, _, let filename, _, let duration, _, _, _):
            if let duration, duration > 0 {
                return "\(filename) · \(MediaEncoding.formatDuration(duration)) · \(formattedBytes)"
            }
            return "\(filename) · \(formattedBytes)"
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button("Cancel", action: onCancel).airGlassButton().controlSize(.small)
                Spacer()
                Image(systemName: "lock.shield").foregroundStyle(.secondary)
                    .accessibilityLabel("E2EE Encrypted")
            }
            .overlay {
                Text("Send to \(targetName)").font(.headline).lineLimit(1).padding(.horizontal, 80)
            }
            ScrollView {
                previewBody
            }
            .frame(maxWidth: .infinity)
            HStack {
                if case .image(_, _, let filename, _, _) = draft.content {
                    Text(filename).fontWeight(.semibold).lineLimit(1)
                } else if case .largeFile = draft.content {
                    Text("LAN only")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.blue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.blue.opacity(0.14), in: Capsule())
                }
                Spacer()
                Text(sizeSummary).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            if isOversized {
                Text(limitMessage).font(.footnote).foregroundStyle(.red)
            }
            Button(action: onConfirm) {
                Label("Broadcast", systemImage: "paperplane").frame(maxWidth: .infinity)
            }
            .airGlassProminentButton()
            .controlSize(.large)
            .disabled(isBusy || isOversized)
        }
        .padding(20)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var previewBody: some View {
        switch draft.content {
        case .text(let text):
            Text(text)
                .font(.body)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

        case .image(let data, _, _, _, _):
            if let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable().scaledToFit()
                    .containerRelativeFrame(.vertical)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
            }

        case .file(let data, let mime, let filename):
            filePreviewCard(
                symbol: MediaEncoding.fileSymbolName(mime: mime, filename: filename),
                filename: filename,
                subtitle: "\(mime) · \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .binary))",
                thumbnail: nil
            )

        case .largeFile(_, let mime, let filename, let byteSize, let duration, _, _, let thumbData):
            let formatted = ByteCountFormatter.string(fromByteCount: Int64(byteSize), countStyle: .binary)
            let subtitle = if let duration, duration > 0 {
                "\(mime) · \(MediaEncoding.formatDuration(duration)) · \(formatted)"
            } else {
                "\(mime) · \(formatted)"
            }
            filePreviewCard(
                symbol: MediaEncoding.fileSymbolName(mime: mime, filename: filename),
                filename: filename,
                subtitle: subtitle,
                thumbnail: thumbData.flatMap(UIImage.init(data:))
            )
        }
    }

    private func filePreviewCard(symbol: String, filename: String, subtitle: String, thumbnail: UIImage?) -> some View {
        VStack(spacing: 12) {
            if let thumbnail {
                ZStack {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.white.opacity(0.9))
                        .shadow(radius: 4)
                }
            }
            HStack(spacing: 14) {
                if thumbnail == nil {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.accentColor.opacity(0.14))
                            .frame(width: 52, height: 52)
                        Image(systemName: symbol)
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(filename)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }
}
