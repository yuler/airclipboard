import AirClipboardKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LiveBroadcastCardView: View {
    let pairing: Pairing
    @Binding var pendingBroadcast: PendingBroadcast?
    @Binding var showingAllowPaste: Bool
    @Environment(AppModel.self) private var model

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingFileImporter = false

    var body: some View {
        Group {
            if model.canAutoReadClipboard {
                autoReadBroadcastCard
            } else {
                pasteGuardBroadcastCard
            }
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            selectedPhotoItem = nil
            Task {
                await handlePickedPhoto(newItem)
            }
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            handlePickedFile(result)
        }
    }

    private var autoReadBroadcastCard: some View {
        let snapshot = model.clipboardSnapshot
        let canSend = (snapshot != nil && !(snapshot?.isEmpty ?? true)) && !(snapshot?.isOversized ?? false) && !model.busy

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("NEW · From Clipboard", systemImage: "bolt.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())

                Spacer()

                if let snapshot, !snapshot.isEmpty {
                    Text(snapshot.metaSummary)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(snapshot.isOversized ? .red : .secondary)
                } else {
                    Text("Empty")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if let snapshot, !snapshot.trimmedText.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(snapshot.trimmedText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if snapshot.isOversized {
                        Text("Exceeds 64 KiB broadcast limit.")
                            .font(.caption2)
                            .foregroundStyle(.red)
                    } else {
                        Text("Auto-read on open · Ready to send to \(pairing.displayName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            } else if let snapshot, snapshot.isImageOnly, let imgData = snapshot.imageData, let uiImage = UIImage(data: imgData) {
                HStack(spacing: 10) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Image from Clipboard")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if snapshot.isOversized {
                            Text("Exceeds 4 MiB broadcast limit.")
                                .font(.caption2)
                                .foregroundStyle(.red)
                        } else {
                            Text("Ready to broadcast to \(pairing.displayName)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Text("Copy text or an image on this iPhone to preview and broadcast in one tap.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Button {
                    model.refreshClipboardPreview()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Refresh")

                mediaPickerStrip

                Spacer()

                Button {
                    Task { await model.pushClipboardSnapshot() }
                } label: {
                    Label("Broadcast", systemImage: "paperplane.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .airGlassProminentButton()
                .controlSize(.small)
                .disabled(!canSend)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }

    private var pasteGuardBroadcastCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Paste Prompt Guard", systemImage: "doc.on.clipboard")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.orange.opacity(0.14), in: Capsule())

                Spacer()

                Button {
                    showingAllowPaste = true
                } label: {
                    HStack(spacing: 2) {
                        Text("Configure")
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
            }

            Text("Allow Paste is not verified yet. Tap Paste below to read your clipboard without system prompts.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                mediaPickerStrip

                Spacer()

                PasteButton(payloadType: String.self) { strings in
                    let text = strings.first ?? ""
                    Task { @MainActor in
                        if text.isEmpty {
                            model.reportEmptyClipboard()
                        } else {
                            pendingBroadcast = PendingBroadcast(text: text)
                        }
                    }
                }
                .buttonBorderShape(.capsule)
                .disabled(model.busy)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }

    private var mediaPickerStrip: some View {
        HStack(spacing: 10) {
            PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                Label("Photo", systemImage: "photo")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .disabled(model.busy)

            Button {
                showingFileImporter = true
            } label: {
                Label("File", systemImage: "paperclip")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .disabled(model.busy)
        }
    }

    private func handlePickedPhoto(_ item: PhotosPickerItem) async {
        guard let rawData = try? await item.loadTransferable(type: Data.self) else { return }
        if let uiImage = UIImage(data: rawData), let prepared = MediaEncoding.prepareImage(uiImage) {
            let ext = prepared.mime == "image/png" ? "png" : "jpg"
            pendingBroadcast = PendingBroadcast(
                content: .image(
                    data: prepared.data,
                    mime: prepared.mime,
                    filename: "Photo.\(ext)",
                    width: prepared.width,
                    height: prepared.height
                )
            )
        } else {
            let mime = MediaEncoding.mimeType(forImageData: rawData)
            let ext = mime == "image/png" ? "png" : "jpg"
            pendingBroadcast = PendingBroadcast(
                content: .image(
                    data: rawData,
                    mime: mime,
                    filename: "Photo.\(ext)",
                    width: nil,
                    height: nil
                )
            )
        }
    }

    private func handlePickedFile(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return }
        let mime = MediaEncoding.mimeType(for: url)
        let filename = url.lastPathComponent
        if mime.hasPrefix("image/"), let uiImage = UIImage(data: data), let prepared = MediaEncoding.prepareImage(uiImage) {
            pendingBroadcast = PendingBroadcast(
                content: .image(
                    data: prepared.data,
                    mime: prepared.mime,
                    filename: filename,
                    width: prepared.width,
                    height: prepared.height
                )
            )
        } else {
            pendingBroadcast = PendingBroadcast(
                content: .file(data: data, mime: mime, filename: filename)
            )
        }
    }
}
