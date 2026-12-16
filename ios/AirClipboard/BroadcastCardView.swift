import AirClipboardKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LiveBroadcastCardView: View {
    @Binding var pendingBroadcast: PendingBroadcast?
    @Binding var showingAllowPaste: Bool
    @Environment(AppModel.self) private var model

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingFileImporter = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "doc.on.clipboard").foregroundStyle(.tint)
                Text("Clipboard").font(.callout.bold())
                Spacer()
                if model.canAutoReadClipboard {
                    Button { model.refreshClipboardPreview() } label: {
                        Label("Refresh", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                    }.buttonStyle(.borderless).foregroundStyle(.secondary)
                } else {
                    Text(model.pastePermissionVerified ? "Auto-read off" : "Not Tested")
                        .foregroundStyle(.secondary).font(.subheadline)
                }
            }
            preview
            HStack(spacing: 6) {
                mediaPickerStrip
                Spacer(minLength: 0)
                if model.canAutoReadClipboard {
                    Button(action: sendPreview) {
                        HStack(spacing: 6) {
                            Image(systemName: "paperplane")
                            Text("Broadcast")
                        }.font(.subheadline.bold()).frame(minHeight: 26)
                    }
                    .airGlassProminentButton()
                    .disabled(model.clipboardSnapshot == nil || model.clipboardSnapshot?.isOversized == true || model.busy)
                } else {
                    PasteButton(payloadType: String.self) { strings in
                        let text = strings.first ?? ""
                        Task { @MainActor in
                            if text.isEmpty { model.reportEmptyClipboard() }
                            else { pendingBroadcast = PendingBroadcast(text: text) }
                        }
                    }
                    .buttonBorderShape(.capsule)
                    .disabled(model.busy)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .padding(17)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 23))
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

    @ViewBuilder private var preview: some View {
        if !model.pastePermissionVerified || (model.canAutoReadClipboard && model.clipboardSnapshot == nil) {
            HStack {
                Text("Paste from Other Apps").font(.callout)
                Spacer()
                Button("Quick Test") { showingAllowPaste = true }
                    .airGlassButton().controlSize(.small)
            }
        } else if let snapshot = model.clipboardSnapshot {
            if let data = snapshot.imageData, let image = UIImage(data: data) {
                HStack {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    Text(snapshot.imageSummary).font(.subheadline)
                }
            } else {
                Text(snapshot.trimmedText).lineLimit(2)
            }
            if snapshot.isOversized {
                Text(snapshot.isImageOnly ? "File exceeds the 4 MiB broadcast limit." : "Exceeds 64 KiB broadcast limit.")
                    .font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func sendPreview() {
        if let snapshot = model.clipboardSnapshot, let data = snapshot.imageData {
            let mime = snapshot.imageMime ?? "image/png"
            pendingBroadcast = PendingBroadcast(content: .image(
                data: data, mime: mime, filename: mime == "image/png" ? "Clipboard.png" : "Clipboard.jpg",
                width: snapshot.imageWidth, height: snapshot.imageHeight
            ))
        } else {
            guard let text = model.clipboardSnapshot?.trimmedText, !text.isEmpty else { return }
            Task { await model.push(text) }
        }
    }

    private var mediaPickerStrip: some View {
        HStack(spacing: 12) {
            PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                HStack(spacing: 4) {
                    Image(systemName: "photo").foregroundStyle(.tint)
                    Text("Photo")
                }
            }
            Button { showingFileImporter = true } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc").foregroundStyle(.tint)
                    Text("File")
                }
            }
        }
        .buttonStyle(.plain)
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
        .airGlassSurface(in: Capsule())
        .disabled(model.busy)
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
