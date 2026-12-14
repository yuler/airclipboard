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

    @Test func autoCapturePreferenceDefaultsFalseAndPersists() {
        let (store, suite) = makeStore()
        defer { cleanup(suite) }

        #expect(store.autoCaptureClipboard == false)
        store.autoCaptureClipboard = true
        #expect(ClipboardHistoryStore(suite: suite).autoCaptureClipboard == true)
        store.autoCaptureClipboard = false
        #expect(ClipboardHistoryStore(suite: suite).autoCaptureClipboard == false)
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
    }
}
