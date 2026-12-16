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
        #expect(decoded[0].text == "legacy item")
        #expect(decoded[0].isStarred == false)
        #expect(decoded[0].isArchived == false)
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
}
