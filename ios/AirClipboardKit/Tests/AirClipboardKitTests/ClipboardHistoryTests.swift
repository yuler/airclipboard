import Foundation
import Testing
@testable import AirClipboardKit

struct ClipboardHistoryTests {
    private func makeStore() -> (ClipboardHistoryStore, String) {
        let suite = "airclipboardkit-history-tests-\(UUID().uuidString)"
        return (ClipboardHistoryStore(suite: suite), suite)
    }

    private func cleanup(_ suite: String) {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    @Test func recordsNewestFirstAndPersistsRoundTrip() {
        let (store, suite) = makeStore()
        defer { cleanup(suite) }

        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = Date(timeIntervalSince1970: 1_700_000_060)

        store.record(text: "first", source: .clipboard, timestamp: t1)
        store.record(text: "second", source: .pushed, deviceName: "MacBook Pro", timestamp: t2)

        let reloaded = ClipboardHistoryStore(suite: suite).load()
        #expect(reloaded.count == 2)
        #expect(reloaded[0].text == "second")
        #expect(reloaded[0].source == .pushed)
        #expect(reloaded[0].deviceName == "MacBook Pro")
        #expect(reloaded[0].timestamp == t2)
        #expect(reloaded[0].isStarred == false)
        #expect(reloaded[0].isArchived == false)
        #expect(reloaded[1].text == "first")
        #expect(reloaded[1].source == .clipboard)
        #expect(reloaded[1].deviceName == nil)
        #expect(reloaded[1].timestamp == t1)
    }

    @Test func deduplicatesExactTextAndMovesToTop() {
        let (store, suite) = makeStore()
        defer { cleanup(suite) }

        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = Date(timeIntervalSince1970: 1_700_000_010)
        let t3 = Date(timeIntervalSince1970: 1_700_000_020)

        store.record(text: "alpha", source: .clipboard, timestamp: t1)
        store.record(text: "beta", source: .pulled, deviceName: "Studio", timestamp: t2)
        store.record(text: "alpha", source: .pushed, deviceName: "Home Mac", timestamp: t3)

        let items = store.load()
        #expect(items.map(\.text) == ["alpha", "beta"])
        #expect(items[0].source == .pushed)
        #expect(items[0].deviceName == "Home Mac")
        #expect(items[0].timestamp == t3)
    }

    @Test func enforcesMaxItemsCap() {
        let (store, suite) = makeStore()
        defer { cleanup(suite) }

        for i in 1...(ClipboardHistoryStore.maxItems + 5) {
            store.record(text: "item-\(i)", source: .pushed, timestamp: Date(timeIntervalSince1970: TimeInterval(i)))
        }

        let items = store.load()
        #expect(items.count == ClipboardHistoryStore.maxItems)
        #expect(items.first?.text == "item-\(ClipboardHistoryStore.maxItems + 5)")
        #expect(items.last?.text == "item-6")
    }

    @Test func ignoresEmptyWhitespaceAndOversizedText() {
        let (store, suite) = makeStore()
        defer { cleanup(suite) }

        store.record(text: "", source: .clipboard)
        store.record(text: "   \n\t  ", source: .clipboard)
        store.record(text: String(repeating: "a", count: ClipboardHistoryStore.maxTextBytes + 1), source: .pushed)
        #expect(store.load().isEmpty)

        let exactLimit = String(repeating: "b", count: ClipboardHistoryStore.maxTextBytes)
        store.record(text: exactLimit, source: .shared)
        #expect(store.load().count == 1)
        #expect(store.load().first?.source == .shared)
    }

    @Test func removeByIDAndClear() {
        let (store, suite) = makeStore()
        defer { cleanup(suite) }

        store.record(text: "one", source: .clipboard)
        store.record(text: "two", source: .pushed)
        store.record(text: "three", source: .pulled)

        let initial = store.load()
        let middleID = initial[1].id
        let afterRemove = store.remove(id: middleID)
        #expect(afterRemove.map(\.text) == ["three", "one"])
        #expect(store.load().map(\.text) == ["three", "one"])

        store.clear()
        #expect(store.load().isEmpty)
    }

    @Test func toggleAndBatchStarArchiveAndRemove() {
        let (store, suite) = makeStore()
        defer { cleanup(suite) }

        store.record(text: "one", source: .pulled, deviceName: "Mac", groupID: "g1")
        store.record(text: "two", source: .pulled, deviceName: "Mac", groupID: "g1")
        store.record(text: "three", source: .pushed, deviceName: "iPhone", groupID: "g1")

        let initial = store.load(groupID: "g1")
        let id3 = initial[0].id
        let id2 = initial[1].id
        let id1 = initial[2].id

        let starredOne = store.toggleStar(id: id2, groupID: "g1")
        #expect(starredOne.first { $0.id == id2 }?.isStarred == true)
        #expect(starredOne.first { $0.id == id3 }?.isStarred == false)

        let unstarred = store.toggleStar(id: id2, groupID: "g1")
        #expect(unstarred.first { $0.id == id2 }?.isStarred == false)

        let batchStarred = store.setStarred(ids: [id1, id3], starred: true, groupID: "g1")
        #expect(batchStarred.first { $0.id == id1 }?.isStarred == true)
        #expect(batchStarred.first { $0.id == id2 }?.isStarred == false)
        #expect(batchStarred.first { $0.id == id3 }?.isStarred == true)

        let archivedOne = store.toggleArchive(id: id1, groupID: "g1")
        #expect(archivedOne.first { $0.id == id1 }?.isArchived == true)

        let batchArchived = store.setArchived(ids: [id2, id3], archived: true, groupID: "g1")
        let allArchived = batchArchived.allSatisfy(\.isArchived)
        #expect(allArchived)

        let afterBatchDelete = store.remove(ids: [id1, id3], groupID: "g1")
        #expect(afterBatchDelete.map(\.id) == [id2])
        #expect(store.load(groupID: "g1").map(\.text) == ["two"])
    }

    @Test func decodesLegacyJSONWithoutStarOrArchiveFlags() throws {
        let id = UUID()
        let json = """
        [
          {
            "id": "\(id.uuidString)",
            "remoteID": "env-legacy",
            "text": "legacy item",
            "source": "pulled",
            "deviceName": "Linux",
            "timestamp": 1700000000
          }
        ]
        """
        let data = Data(json.utf8)
        let decoded = try JSONDecoder().decode([ClipboardHistoryItem].self, from: data)
        #expect(decoded.count == 1)
        #expect(decoded[0].id == id)
        #expect(decoded[0].remoteID == "env-legacy")
        #expect(decoded[0].kind == .text)
        #expect(decoded[0].mediaFileName == nil)
        #expect(decoded[0].text == "legacy item")
        #expect(decoded[0].isStarred == false)
        #expect(decoded[0].isArchived == false)
    }

    @Test func recordsMediaOnDiskAndCleansUpOnRemoveAndClear() {
        let suite = "airclipboardkit-media-tests-\(UUID().uuidString)"
        let mediaDir = FileManager.default.temporaryDirectory
            .appending(path: "airclipboardkit-media-\(UUID().uuidString)", directoryHint: .isDirectory)
        let store = ClipboardHistoryStore(suite: suite, mediaDirectory: mediaDir)
        defer {
            cleanup(suite)
            try? FileManager.default.removeItem(at: mediaDir)
        }

        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x01, 0x02])
        let pdf = Data("%PDF-1.7 test".utf8)

        store.recordMedia(
            kind: .image,
            data: png,
            mime: "image/png",
            filename: "shot.png",
            width: 640,
            height: 480,
            source: .pushed,
            deviceName: "iPhone",
            remoteID: "img-1"
        )
        store.recordMedia(
            kind: .file,
            data: pdf,
            mime: "application/pdf",
            filename: "report.pdf",
            source: .pulled,
            deviceName: "Mac",
            remoteID: "file-1"
        )

        let items = store.load()
        #expect(items.count == 2)
        let fileItem = items[0]
        let imgItem = items[1]
        #expect(fileItem.kind == .file)
        #expect(fileItem.filename == "report.pdf")
        #expect(fileItem.byteSize == pdf.count)
        #expect(store.mediaData(for: fileItem) == pdf)

        #expect(imgItem.kind == .image)
        #expect(imgItem.width == 640)
        #expect(imgItem.height == 480)
        #expect(store.mediaData(for: imgItem) == png)

        let imgURL = store.mediaURL(for: imgItem)
        let fileURL = store.mediaURL(for: fileItem)
        #expect(imgURL != nil)
        #expect(fileURL != nil)
        if let imgURL {
            #expect(FileManager.default.fileExists(atPath: imgURL.path))
        }

        store.remove(id: imgItem.id)
        if let imgURL {
            #expect(!FileManager.default.fileExists(atPath: imgURL.path))
        }
        if let fileURL {
            #expect(FileManager.default.fileExists(atPath: fileURL.path))
        }

        store.clear()
        #expect(store.load().isEmpty)
        if let fileURL {
            #expect(!FileManager.default.fileExists(atPath: fileURL.path))
        }
    }

    @Test func mergesRemoteMediaEnvelopes() {
        let suite = "airclipboardkit-merge-media-\(UUID().uuidString)"
        let mediaDir = FileManager.default.temporaryDirectory
            .appending(path: "airclipboardkit-merge-media-\(UUID().uuidString)", directoryHint: .isDirectory)
        let store = ClipboardHistoryStore(suite: suite, mediaDirectory: mediaDir)
        defer {
            cleanup(suite)
            try? FileManager.default.removeItem(at: mediaDir)
        }

        let raw = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x11, 0x22])
        let env = WireEnvelope(id: "m-img-1", senderID: "mac", nonce: "n", ciphertext: "c")
        let payload = ClipboardPayload(
            kind: "image",
            text: "",
            mime: "image/jpeg",
            filename: "photo.jpg",
            data: raw.base64EncodedString(),
            width: 1024,
            height: 768,
            sender: "MacBook",
            ts: 1_700_000_500
        )

        let merged = store.mergeRemoteEnvelopes([(env, payload)], groupID: "g-media", localSenderID: "iphone")
        #expect(merged.count == 1)
        #expect(merged[0].kind == .image)
        #expect(merged[0].mime == "image/jpeg")
        #expect(merged[0].width == 1024)
        #expect(merged[0].height == 768)
        #expect(store.mediaData(for: merged[0]) == raw)
    }

    @Test func preferencesDefaultsAndPersistence() {
        let (store, suite) = makeStore()
        defer { cleanup(suite) }

        #expect(store.autoCaptureClipboard == false)
        #expect(store.liveSyncEnabled == true)
        #expect(store.autoCopyIncoming == true)
        #expect(store.pastePermissionVerified == false)
        #expect(store.shortcutsCardDismissed == false)

        store.autoCaptureClipboard = true
        store.liveSyncEnabled = false
        store.autoCopyIncoming = false
        store.pastePermissionVerified = true
        store.shortcutsCardDismissed = true

        let reloaded = ClipboardHistoryStore(suite: suite)
        #expect(reloaded.autoCaptureClipboard == true)
        #expect(reloaded.liveSyncEnabled == false)
        #expect(reloaded.autoCopyIncoming == false)
        #expect(reloaded.pastePermissionVerified == true)
        #expect(reloaded.shortcutsCardDismissed == true)
    }

    @Test func mergesRemoteEnvelopesWithDeleteAndClearTombstones() {
        let (store, suite) = makeStore()
        defer { cleanup(suite) }

        let env1 = WireEnvelope(id: "e1", senderID: "mac", nonce: "n", ciphertext: "c")
        let p1 = ClipboardPayload(text: "old", sender: "Mac", ts: 100)
        let env2 = WireEnvelope(id: "e2", senderID: "mac", nonce: "n", ciphertext: "c")
        let p2 = ClipboardPayload(text: "keep", sender: "Mac", ts: 200)
        let env3 = WireEnvelope(id: "e3", senderID: "mac", nonce: "n", ciphertext: "c")
        let p3 = ClipboardPayload(text: "drop-me", sender: "Mac", ts: 250)
        let del = WireEnvelope(id: "d1", senderID: "mac", nonce: "n", ciphertext: "c")
        let pDel = ClipboardPayload(op: "delete", text: "", targetID: "e3", sender: "Mac", ts: 260)
        let clr = WireEnvelope(id: "c1", senderID: "mac", nonce: "n", ciphertext: "c")
        let pClr = ClipboardPayload(op: "clear", text: "", targetID: nil, sender: "Mac", ts: 150)

        let merged = store.mergeRemoteEnvelopes(
            [(del, pDel), (env3, p3), (env2, p2), (clr, pClr), (env1, p1)],
            groupID: "grp-1",
            localSenderID: "iphone"
        )
        #expect(merged.map(\.text) == ["keep"])
        #expect(merged.first?.remoteID == "e2")

        // Preserves local star/archive flags on subsequent merges.
        if let keepID = merged.first?.id {
            store.toggleStar(id: keepID, groupID: "grp-1")
            let remerged = store.mergeRemoteEnvelopes(
                [(env2, p2)],
                groupID: "grp-1",
                localSenderID: "iphone"
            )
            #expect(remerged.first?.isStarred == true)
            #expect(remerged.first?.id == keepID)
        }
    }

    @Test func searchRespectsCategoryAndPreservesOrder() {
        let link = ClipboardHistoryItem(text: "https://example.org/Guide", source: .pushed)
        let file = ClipboardHistoryItem(kind: .file, text: "", filename: "Guide.pdf",
                                        source: .pulled, deviceName: "Studio", isStarred: true)
        let old = ClipboardHistoryItem(text: "Guide", source: .pushed, isArchived: true)
        let items = [link, file, old]
        #expect(HistoryFilter.all.results(in: items, query: " guide\n") == [link, file])
        #expect(HistoryFilter.all.results(in: items, query: "STUDIO") == [file])
        #expect(HistoryFilter.starred.results(in: items, query: "guide") == [file])
        #expect(HistoryFilter.archived.results(in: items, query: "guide") == [old])
        #expect(HistoryFilter.all.results(in: items, query: "  ") == [link, file])
        #expect(HistoryFilter.archived.results(in: items, query: ".pdf").isEmpty)
    }

    @Test func mediaStoreEvictsOldestFilesWhenExceedingLRUCap() throws {
        let mediaDir = FileManager.default.temporaryDirectory
            .appending(path: "airclipboardkit-lru-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: mediaDir) }

        let mediaStore = ClipboardMediaStore(suite: nil, directory: mediaDir, maxTotalBytes: 250)
        let first = try #require(mediaStore.save(Data(repeating: 0x01, count: 100), mime: "video/mp4", filename: "a.mp4"))
        let firstURL = try #require(mediaStore.url(for: first))
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)],
            ofItemAtPath: firstURL.path
        )

        let second = try #require(mediaStore.save(Data(repeating: 0x02, count: 100), mime: "video/mp4", filename: "b.mp4"))
        let secondURL = try #require(mediaStore.url(for: second))
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1_700_000_100)],
            ofItemAtPath: secondURL.path
        )

        // Third file pushes total to 300 > 250 -> oldest ("a.mp4") must be evicted, "b.mp4" and "c.mp4" kept.
        let third = try #require(mediaStore.save(Data(repeating: 0x03, count: 100), mime: "video/mp4", filename: "c.mp4"))
        #expect(!mediaStore.exists(first))
        #expect(mediaStore.exists(second))
        #expect(mediaStore.exists(third))
    }

    @Test func mergesLANOnlyMetadataAndAttachesDownloadedMedia() throws {
        let suite = "airclipboardkit-lan-blob-\(UUID().uuidString)"
        let mediaDir = FileManager.default.temporaryDirectory
            .appending(path: "airclipboardkit-lan-blob-\(UUID().uuidString)", directoryHint: .isDirectory)
        let store = ClipboardHistoryStore(suite: suite, mediaDirectory: mediaDir)
        defer {
            cleanup(suite)
            try? FileManager.default.removeItem(at: mediaDir)
        }

        let env = WireEnvelope(id: "lan-vid-1", senderID: "mac", nonce: "n", ciphertext: "c")
        let payload = ClipboardPayload(
            kind: "file",
            text: "",
            mime: "video/mp4",
            filename: "demo.mp4",
            data: nil,
            byteSize: 18_500_000,
            width: 1920,
            height: 1080,
            duration: 14.5,
            thumbnail: Data([0xFF, 0xD8, 0xFF]).base64EncodedString(),
            blobID: "blob_xyz12345",
            lanOnly: true,
            directURLs: ["http://192.168.1.42:47890"],
            sender: "MacBook Pro",
            ts: 1_700_001_000
        )

        let merged = store.mergeRemoteEnvelopes([(env, payload)], groupID: "g-lan", localSenderID: "iphone")
        #expect(merged.count == 1)
        let item = merged[0]
        #expect(item.kind == .file)
        #expect(item.isVideo == true)
        #expect(item.lanOnly == true)
        #expect(item.needsDownload == true)
        #expect(item.blobID == "blob_xyz12345")
        #expect(item.byteSize == 18_500_000)
        #expect(item.duration == 14.5)
        #expect(item.thumbnailBase64 == payload.thumbnail)
        #expect(item.directURLs == ["http://192.168.1.42:47890"])

        // Simulate downloading the decrypted video to a temp file and attaching it.
        let tempVideo = FileManager.default.temporaryDirectory.appending(path: "downloaded-\(UUID().uuidString).mp4")
        let videoBytes = Data("fake-mp4-stream".utf8)
        try videoBytes.write(to: tempVideo)
        defer { try? FileManager.default.removeItem(at: tempVideo) }

        let updated = store.attachDownloadedMedia(forItemID: item.id, fileURL: tempVideo, filename: item.filename, groupID: "g-lan")
        let attached = try #require(updated.first { $0.id == item.id })
        #expect(attached.needsDownload == false)
        #expect(attached.mediaFileName != nil)
        #expect(store.mediaData(for: attached) == videoBytes)

        // Re-merging the same remote metadata envelope preserves the already-downloaded file.
        let remerged = store.mergeRemoteEnvelopes([(env, payload)], groupID: "g-lan", localSenderID: "iphone")
        #expect(remerged.first?.needsDownload == false)
        #expect(remerged.first?.mediaFileName == attached.mediaFileName)
    }

    @Test func detectsAudioVideoAndCreatesShareableURLWithOriginalFilename() throws {
        let audioByMime = ClipboardHistoryItem(
            kind: .file,
            text: "",
            mime: "audio/mpeg",
            filename: "track.bin",
            source: .pulled
        )
        #expect(audioByMime.isAudio == true)
        #expect(audioByMime.isVideo == false)

        let audioByExt = ClipboardHistoryItem(
            kind: .file,
            text: "",
            mime: "application/octet-stream",
            filename: "voice-note.m4a",
            source: .pulled
        )
        #expect(audioByExt.isAudio == true)

        let videoByExt = ClipboardHistoryItem(
            kind: .file,
            text: "",
            mime: nil,
            filename: "clip.mp4",
            source: .pulled
        )
        #expect(videoByExt.isVideo == true)
        #expect(videoByExt.isAudio == false)

        #expect(ClipboardMediaStore.fileExtension(mime: "audio/mpeg", filename: nil) == "mp3")
        #expect(ClipboardMediaStore.fileExtension(
            mime: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            filename: nil
        ) == "xlsx")

        let mediaDir = FileManager.default.temporaryDirectory
            .appending(path: "airclipboardkit-share-url-\(UUID().uuidString)", directoryHint: .isDirectory)
        let store = ClipboardMediaStore(suite: nil, directory: mediaDir)
        defer { try? FileManager.default.removeItem(at: mediaDir) }

        let bytes = Data("hello-sheet".utf8)
        let savedName = try #require(store.save(bytes, mime: "application/pdf", filename: "Q4 Report.pdf"))
        let shareURL = try #require(store.shareableURL(for: savedName, originalFilename: "Q4 Report.pdf"))
        defer { try? FileManager.default.removeItem(at: shareURL.deletingLastPathComponent()) }

        #expect(shareURL.lastPathComponent == "Q4 Report.pdf")
        #expect(try Data(contentsOf: shareURL) == bytes)

        // Repeated lookups (e.g. SwiftUI re-renders) keep the same shareable file instead of replacing it.
        let firstID = try shareURL.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject
        let again = try #require(store.shareableURL(for: savedName, originalFilename: "Q4 Report.pdf"))
        let secondID = try again.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject
        #expect(again == shareURL)
        #expect(firstID != nil && firstID == secondID)
        #expect(try Data(contentsOf: again) == bytes)

        let audioMp4 = ClipboardHistoryItem(kind: .file, text: "", mime: "audio/mp4", filename: "song.mp4", source: .pulled)
        #expect(audioMp4.isVideo == false)
        #expect(audioMp4.isAudio == true)

        let videoOgg = ClipboardHistoryItem(kind: .file, text: "", mime: "video/ogg", filename: "clip.ogg", source: .pulled)
        #expect(videoOgg.isVideo == true)
        #expect(videoOgg.isAudio == false)
    }
}
