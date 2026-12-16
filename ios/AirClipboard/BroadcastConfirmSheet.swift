import AirClipboardKit
import SwiftUI
import UIKit

/// Read-only confirmation sheet presented before broadcasting text, an image, or a file
/// so the user can inspect the exact content and size before sending it to the group.
struct BroadcastConfirmSheet: View {
    let draft: PendingBroadcast
    let targetName: String
    var routeSummary: String? = nil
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
        case .text: String(localized: "Text exceeds the 64 KiB broadcast limit.")
        case .image, .file: String(localized: "File exceeds the 4 MiB broadcast limit.")
        }
    }

    private var sizeSummary: String {
        let formattedBytes = ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .binary)
        switch draft.content {
        case .text(let text):
            return String(localized: "\(text.count) chars · \(formattedBytes)")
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
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Label(targetName, systemImage: "paperplane.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer()

                        Text(sizeSummary)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(isOversized ? .red : .secondary)
                            .lineLimit(1)
                    }

                    HStack {
                        if let routeSummary {
                            Text("Route: \(routeSummary)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Label("E2EE Encrypted", systemImage: "lock.shield.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color(.secondarySystemGroupedBackground))

                if isOversized {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(limitMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.red.opacity(0.08))
                }

                Divider()

                ScrollView {
                    previewBody
                        .padding(16)
                }
                .background(Color(.systemGroupedBackground))
            }
            .navigationTitle("Confirm Broadcast")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        onConfirm()
                    } label: {
                        Text("Broadcast")
                            .fontWeight(.semibold)
                    }
                    .disabled(isBusy || isOversized)
                }
            }
        }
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

        case .image(let data, _, let filename, let w, let h):
            VStack(spacing: 12) {
                if let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 280)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                HStack(spacing: 6) {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                    Text(filename)
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                    if let w, let h, w > 0, h > 0 {
                        Text("· \(w)×\(h)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity)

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
