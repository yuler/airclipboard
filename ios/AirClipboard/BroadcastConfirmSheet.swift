import AirClipboardKit
import SwiftUI
import UIKit

/// Read-only confirmation sheet presented before broadcasting text, an image, or a file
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
        }
    }

    private var isOversized: Bool {
        switch draft.content {
        case .text: byteCount > ClipClient.maxTextBytes
        case .image, .file: byteCount > ClipClient.maxMediaBytes
        }
    }

    private var limitMessage: String {
        switch draft.content {
        case .text: AppLanguage.text("Text exceeds the 64 KiB broadcast limit.")
        case .image, .file: AppLanguage.text("File exceeds the 4 MiB broadcast limit.")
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
                }
                Spacer()
                Text(sizeSummary).font(.subheadline).foregroundStyle(.secondary)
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
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 52, height: 52)
                    Image(systemName: "doc.fill")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(filename)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Text("\(mime) · \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .binary))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
        }
    }
}
