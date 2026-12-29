.pragma library

// Pure JS helpers for merging Omarchy local clipboard-history.json,
// AirClipboard daemon.recent items, and locally pinned entries.

function normalizeLocalEntry(value) {
  if (typeof value === "string") {
    return value.trim().length > 0 ? { type: "text", text: value } : null
  }
  if (!value || typeof value !== "object") return null

  var type = String(value.type || value.kind || "")
  if (type === "text") {
    var text = String(value.text || "")
    return text.trim().length > 0 ? { type: "text", text: text } : null
  }
  if (type === "image") {
    var path = String(value.path || "")
    if (!path) return null
    var entry = {
      type: "image",
      path: path,
      mime: String(value.mime || "image/png")
    }
    if (value.capturedAt !== undefined && value.capturedAt !== null) {
      entry.capturedAt = String(value.capturedAt)
    }
    return entry
  }
  if (type === "file") {
    var fpath = String(value.path || value.local_path || value.saved_path || "")
    if (!fpath) return null
    var fentry = {
      type: "file",
      path: fpath,
      filename: String(value.filename || filenameFromPath(fpath)),
      mime: String(value.mime || "application/octet-stream"),
      byte_size: Number(value.byte_size || 0)
    }
    if (value.width) fentry.width = Number(value.width)
    if (value.height) fentry.height = Number(value.height)
    if (value.duration) fentry.duration = Number(value.duration)
    if (value.thumbnail) fentry.thumbnail = String(value.thumbnail)
    if (value.capturedAt !== undefined && value.capturedAt !== null) {
      fentry.capturedAt = String(value.capturedAt)
    }
    return fentry
  }
  return null
}

function parseLocalHistory(raw) {
  try {
    var parsed = JSON.parse(String(raw || "[]"))
    if (!Array.isArray(parsed)) return []
    var out = []
    for (var i = 0; i < parsed.length; i++) {
      var e = normalizeLocalEntry(parsed[i])
      if (e) out.push(e)
    }
    return out
  } catch (e) {
    return []
  }
}

function entryKeyFromLocal(entry) {
  if (!entry) return ""
  if (entry.type === "image") return "image:" + String(entry.path || "")
  if (entry.type === "file") return "file:" + String(entry.path || "")
  return "text:" + String(entry.text || "")
}

function entryKeyFromItem(item) {
  if (!item) return ""
  if (item._entryKey) return String(item._entryKey)
  if (item.batch_id && Array.isArray(item._items)) return "batch:" + String(item.batch_id)
  if (String(item.kind || "") === "image") {
    var p = String(item.local_path || item.saved_path || item.path || "")
    return p ? ("image:" + p) : ("id:" + String(item.id || ""))
  }
  if (String(item.kind || "") === "file") {
    var fp = String(item.saved_path || item.local_path || "")
    return fp ? ("file:" + fp) : ("id:" + String(item.id || ""))
  }
  var t = String(item.text || "")
  return t ? ("text:" + t) : ("id:" + String(item.id || ""))
}

function addLocalEntry(history, entry, limit) {
  var normalized = normalizeLocalEntry(entry)
  var max = (limit === undefined || limit === null) ? 500 : Number(limit)
  if (isNaN(max) || max <= 0) return []
  if (!normalized) return Array.isArray(history) ? history.slice(0, max) : []

  var key = entryKeyFromLocal(normalized)
  var next = [normalized]
  var values = Array.isArray(history) ? history : []
  for (var i = 0; i < values.length && next.length < max; i++) {
    var existing = normalizeLocalEntry(values[i])
    if (!existing || entryKeyFromLocal(existing) === key) continue
    next.push(existing)
  }
  return next
}

function removeLocalIndex(history, index) {
  var values = Array.isArray(history) ? history : []
  var target = Number(index)
  if (isNaN(target) || target < 0 || target >= values.length) return values.slice()
  var next = values.slice()
  next.splice(target, 1)
  return next
}

function parsePinnedList(raw) {
  try {
    var parsed = JSON.parse(String(raw || "[]"))
    if (!Array.isArray(parsed)) return []
    var out = []
    for (var i = 0; i < parsed.length; i++) {
      var p = parsed[i]
      if (!p || typeof p !== "object" || !p.key) continue
      out.push(p)
    }
    return out
  } catch (e) {
    return []
  }
}

function filenameFromPath(path) {
  var s = String(path || "")
  var slash = s.lastIndexOf("/")
  return slash >= 0 ? s.slice(slash + 1) : s
}

function decodeFileUri(text) {
  var s = String(text || "").trim()
  if (s.indexOf("file://") !== 0) return ""
  var line = s.split(/\r?\n/)[0].trim()
  var body = line.slice("file://".length)
  if (body.indexOf("localhost/") === 0) body = body.slice("localhost".length)
  try {
    return decodeURIComponent(body)
  } catch (e) {
    return body
  }
}

function extractUrl(text) {
  var s = String(text || "").trim()
  if (!s) return ""
  var m = s.match(/https?:\/\/[^\s"'<>]+/)
  if (m && m[0]) return m[0]
  if (/^[A-Za-z0-9][A-Za-z0-9.-]+\.[A-Za-z]{2,}(\/[^\s]*)?$/.test(s)) {
    return "https://" + s
  }
  return ""
}

function cloneObj(obj) {
  var out = {}
  if (!obj || typeof obj !== "object") return out
  for (var k in obj) out[k] = obj[k]
  return out
}

function buildLocalItem(entry, localIndex) {
  var key = entryKeyFromLocal(entry)
  if (entry.type === "image") {
    return {
      _entryKey: key,
      source: "local",
      direction: "local",
      localIndex: localIndex,
      kind: "image",
      mime: entry.mime || "image/png",
      local_path: entry.path || "",
      saved_path: entry.path || "",
      filename: filenameFromPath(entry.path || ""),
      capturedAt: entry.capturedAt || "",
      text: "",
      ts: 0,
      pinned: false
    }
  }
  if (entry.type === "file") {
    var sz = Number(entry.byte_size || 0)
    return {
      _entryKey: key,
      source: "local",
      direction: "local",
      localIndex: localIndex,
      kind: "file",
      mime: entry.mime || "application/octet-stream",
      local_path: entry.path || "",
      saved_path: entry.path || "",
      filename: entry.filename || filenameFromPath(entry.path || ""),
      byte_size: sz,
      lan_only: sz > 4 * 1024 * 1024,
      width: Number(entry.width || 0),
      height: Number(entry.height || 0),
      duration: Number(entry.duration || 0),
      thumbnail: entry.thumbnail || "",
      capturedAt: entry.capturedAt || "",
      text: "",
      ts: 0,
      pinned: false
    }
  }
  return {
    _entryKey: key,
    source: "local",
    direction: "local",
    localIndex: localIndex,
    kind: "text",
    text: entry.text || "",
    ts: 0,
    pinned: false
  }
}

// Merge local history, grouped synced items, and pinned items into a single
// deduplicated timeline. Pinned items stay at the top in pin order; synced
// entries fold matching local entries so metadata (sender/route/direction) is
// preserved while retaining localIndex for dual-source delete & native paste.
function mergeUnified(localHistory, groupedSynced, pinnedList) {
  var locals = Array.isArray(localHistory) ? localHistory : []
  var synced = Array.isArray(groupedSynced) ? groupedSynced : []
  var pins = Array.isArray(pinnedList) ? pinnedList : []

  var pinMap = {}
  for (var p = 0; p < pins.length; p++) {
    pinMap[String(pins[p].key)] = pins[p]
  }

  // Index synced items by content key
  var syncedByKey = {}
  var syncedConsumed = {}
  for (var s = 0; s < synced.length; s++) {
    var si = synced[s]
    if (!si) continue
    var sk = entryKeyFromItem(si)
    if (sk && !syncedByKey[sk]) {
      syncedByKey[sk] = { item: si, index: s }
    }
  }

  var byKey = {}
  var ordered = []

  // 1. Walk local history (most recent first, preserving Omarchy's recency order).
  //    If a local entry matches a synced item, enrich it with synced metadata.
  for (var i = 0; i < locals.length; i++) {
    var le = locals[i]
    var lk = entryKeyFromLocal(le)
    if (!lk || byKey[lk]) continue

    var matched = syncedByKey[lk]
    var merged
    if (matched) {
      syncedConsumed[matched.index] = true
      merged = cloneObj(matched.item)
      merged._entryKey = lk
      merged.source = "synced"
      merged.direction = String(matched.item.direction || "received")
      merged.localIndex = i
      if (le.type === "image" && !merged.local_path) merged.local_path = le.path || ""
    } else {
      merged = buildLocalItem(le, i)
    }
    merged.pinned = !!pinMap[lk]
    byKey[lk] = merged
    ordered.push(merged)
  }

  // 2. Append remaining synced items (e.g. files, batches, or items received while
  //    auto_write_clipboard was off) near the top/in order.
  var syncedOnly = []
  for (var j = 0; j < synced.length; j++) {
    if (syncedConsumed[j]) continue
    var item = synced[j]
    if (!item) continue
    var k = entryKeyFromItem(item)
    if (!k || byKey[k]) continue
    var copy = cloneObj(item)
    copy._entryKey = k
    copy.source = "synced"
    copy.direction = String(item.direction || "received")
    copy.localIndex = -1
    copy.pinned = !!pinMap[k]
    byKey[k] = copy
    syncedOnly.push(copy)
  }

  // Interleave synced-only items ahead of older local items so recently received
  // items (when auto-write is off) appear immediately visible.
  var combined = syncedOnly.concat(ordered)

  // 3. Ensure pinned items that aged out of the 500-item local cap still appear.
  var pinnedOut = []
  var pinnedSeen = {}
  for (var pi = 0; pi < pins.length; pi++) {
    var pk = String(pins[pi].key)
    if (pinnedSeen[pk]) continue
    pinnedSeen[pk] = true
    if (byKey[pk]) {
      byKey[pk].pinned = true
      pinnedOut.push(byKey[pk])
    } else if (pins[pi].snapshot) {
      var snap = cloneObj(pins[pi].snapshot)
      snap._entryKey = pk
      snap.pinned = true
      snap.localIndex = -1
      if (!snap.source) snap.source = "local"
      if (!snap.direction) snap.direction = "local"
      pinnedOut.push(snap)
    }
  }

  var unpinnedOut = []
  for (var u = 0; u < combined.length; u++) {
    if (!combined[u].pinned) unpinnedOut.push(combined[u])
  }

  return pinnedOut.concat(unpinnedOut)
}
