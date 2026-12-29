.pragma library

// Formatting and sanitization helpers for the AirClipboard Omarchy plugin.

function neutralizeMarkup(text) {
  if (text === undefined || text === null) return ""
  return String(text)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
}

function truncateText(text, maxLen) {
  var s = String(text || "")
  if (s.length <= maxLen) return s
  return s.slice(0, Math.max(0, maxLen - 1)) + "…"
}

function singleLinePreview(text, maxLen) {
  var s = String(text || "").replace(/\s+/g, " ").trim()
  return truncateText(s, maxLen || 120)
}

function formatCountdown(remainingSec) {
  var clamped = Math.max(0, Math.floor(remainingSec))
  var minutes = Math.floor(clamped / 60)
  var seconds = clamped % 60
  var mm = minutes < 10 ? "0" + minutes : String(minutes)
  var ss = seconds < 10 ? "0" + seconds : String(seconds)
  return mm + ":" + ss
}

function formatRelativeSeconds(unixSec, nowSec, strings) {
  if (!unixSec || unixSec <= 0) return ""
  var diff = Math.max(0, Math.floor(nowSec - unixSec))
  if (diff < 10) return strings.t("time.justNow")
  if (diff < 60) return strings.t("time.secondsAgo").arg(diff)
  var mins = Math.floor(diff / 60)
  if (mins < 60) return strings.t("time.minutesAgo").arg(mins)
  var hours = Math.floor(mins / 60)
  if (hours < 24) return strings.t("time.hoursAgo").arg(hours)
  var days = Math.floor(hours / 24)
  return strings.t("time.daysAgo").arg(days)
}

function formatCompactRelative(unixSec, nowSec) {
  if (!unixSec || unixSec <= 0) return ""
  var diff = Math.max(0, Math.floor(nowSec - unixSec))
  if (diff < 60) return diff + "s"
  var mins = Math.floor(diff / 60)
  if (mins < 60) return mins + "m"
  var hours = Math.floor(mins / 60)
  if (hours < 24) return hours + "h"
  return Math.floor(hours / 24) + "d"
}

function utf8ByteLength(text) {
  var s = String(text || "")
  var bytes = 0
  for (var i = 0; i < s.length; i++) {
    var code = s.charCodeAt(i)
    if (code < 0x80) bytes += 1
    else if (code < 0x800) bytes += 2
    else if (code >= 0xd800 && code <= 0xdbff) { bytes += 4; i++ }
    else bytes += 3
  }
  return bytes
}

var MAX_INLINE_MEDIA_BYTES = 4 * 1024 * 1024
var MAX_LAN_FILE_BYTES = 1024 * 1024 * 1024

function formatByteCount(b) {
  var n = Math.max(0, Number(b || 0))
  if (n < 1024) return n + " B"
  if (n < 1024 * 1024) return (n / 1024).toFixed(1) + " KB"
  if (n < 1024 * 1024 * 1024) return (n / (1024 * 1024)).toFixed(1) + " MB"
  return (n / (1024 * 1024 * 1024)).toFixed(2) + " GB"
}

function formatBytes(text) {
  return formatByteCount(utf8ByteLength(text))
}

function isImageItem(item) {
  return !!item && String(item.kind || "") === "image"
}

function isFileItem(item) {
  return !!item && String(item.kind || "") === "file"
}

function isVideoItem(item) {
  if (!isFileItem(item)) return false
  var mime = String(item.mime || "").toLowerCase()
  if (mime.indexOf("video/") === 0) return true
  var name = String(item.filename || "").toLowerCase()
  return /\.(mp4|mov|m4v|mkv|webm|avi|wmv|flv|mpeg|mpg|3gp)$/.test(name)
}

function formatDuration(seconds) {
  var s = Number(seconds || 0)
  if (!isFinite(s) || s <= 0) return ""
  var total = Math.max(1, Math.round(s))
  var hours = Math.floor(total / 3600)
  var minutes = Math.floor((total % 3600) / 60)
  var secs = total % 60
  var ss = secs < 10 ? "0" + secs : String(secs)
  if (hours > 0) {
    var mm = minutes < 10 ? "0" + minutes : String(minutes)
    return hours + ":" + mm + ":" + ss
  }
  return minutes + ":" + ss
}

function itemThumbnailUrl(item) {
  if (!item) return ""
  var b64 = String(item.thumbnail || "").trim()
  if (!b64) return ""
  return "data:image/jpeg;base64," + b64
}

function needsLANDownload(item) {
  if (!isFileItem(item)) return false
  if (item.lan_only !== true) return false
  if (!item.id) return false
  var sp = String(item.saved_path || item.local_path || "").trim()
  return sp.length === 0
}

function isOversizedForBroadcast(item) {
  if (!isFileItem(item)) return false
  return Number(item.byte_size || 0) > MAX_LAN_FILE_BYTES
}

function isBatchEntry(item) {
  return !!item && item._is_batch === true && Array.isArray(item._items)
}

function groupRecentWithBatches(items) {
  if (!Array.isArray(items)) return []
  var out = []
  var batchMap = {}
  for (var i = 0; i < items.length; i++) {
    var it = items[i]
    if (!it) continue
    var bid = String(it.batch_id || "")
    if (bid) {
      if (batchMap[bid] !== undefined) {
        var entry = out[batchMap[bid]]
        entry._items.push(it)
        entry.byte_size = (entry.byte_size || 0) + Number(it.byte_size || 0)
      } else {
        batchMap[bid] = out.length
        out.push({
          _is_batch: true,
          _items: [it],
          id: "batch-" + bid,
          batch_id: bid,
          batch_total: Number(it.batch_total || 1),
          kind: "batch",
          direction: it.direction || "received",
          sender: it.sender || "",
          route: it.route || "",
          ts: it.ts || 0,
          byte_size: Number(it.byte_size || 0)
        })
      }
    } else {
      out.push(it)
    }
  }
  return out
}

function itemImageUrl(item) {
  if (!isImageItem(item)) return ""
  var p = String(item.saved_path || item.local_path || item.path || "")
  if (!p) return ""
  if (p.indexOf("file://") === 0) return p
  return "file://" + p
}

function itemDimensionsLabel(item) {
  if (!item) return ""
  var w = Number(item.width || 0)
  var h = Number(item.height || 0)
  if (w > 0 && h > 0) return w + "×" + h
  return ""
}

function itemSizeLabel(item) {
  if (!item) return "0 B"
  if (isBatchEntry(item) || isImageItem(item) || isFileItem(item)) {
    return formatByteCount(item.byte_size || 0)
  }
  return formatBytes(item.text || "")
}

function itemSummaryLabel(item, maxLen, strings) {
  if (!item) return ""
  if (isBatchEntry(item)) {
    var count = item._items.length
    var total = Number(item.batch_total || count)
    var countText = count < total ? (count + "/" + total) : String(count)
    var label = "📦 " + countText + " files"
    if (Number(item.byte_size || 0) > 0) label += " · " + formatByteCount(item.byte_size)
    return truncateText(label, maxLen || 90)
  }
  if (isImageItem(item)) {
    var parts = []
    var name = String(item.filename || "").trim()
    parts.push(name || (strings ? strings.t("media.image") : "Image"))
    var dims = itemDimensionsLabel(item)
    if (dims) parts.push(dims)
    if (Number(item.byte_size || 0) > 0) parts.push(formatByteCount(item.byte_size))
    return truncateText(parts.join(" · "), maxLen || 90)
  }
  if (isFileItem(item)) {
    var fParts = []
    var fname = String(item.filename || "").trim()
    fParts.push(fname || (strings ? strings.t("media.file") : "File"))
    if (Number(item.byte_size || 0) > 0) fParts.push(formatByteCount(item.byte_size))
    return truncateText(fParts.join(" · "), maxLen || 90)
  }
  return singleLinePreview(item.text, maxLen || 90)
}

function maskPairingUri(uri) {
  var s = String(uri || "")
  if (!s) return ""
  return s.replace(/([?&](?:s|k|key|secret|t|token)=)[^&]+/gi, "$1••••")
}

function routeLabel(route, strings) {
  switch (String(route || "")) {
    case "direct":
      return strings.t("route.direct")
    case "relay":
    case "relay_connected":
      return strings.t("route.relay")
    case "direct+relay":
      return strings.t("route.directRelay")
    case "guest":
      return strings.t("route.guest")
    default:
      return route ? String(route) : strings.t("route.idle")
  }
}

function isDirectReady(status) {
  if (!status) return false
  if (typeof status.direct_ready === "boolean") return status.direct_ready
  var addr = String(status.direct_addr || "")
  var err = String(status.direct_error || "")
  return addr.length > 0 && err.length === 0
}

function hasDirectError(status) {
  if (!status) return false
  return String(status.direct_error || "").length > 0
}

function statusBadgeInfo(status, strings) {
  if (!status) {
    return { label: strings.t("status.offline"), tone: "muted" }
  }
  if (status.paused) {
    return { label: strings.t("status.paused"), tone: "warning" }
  }
  if (hasDirectError(status)) {
    return { label: strings.t("status.portConflict"), tone: "error" }
  }
  var direct = isDirectReady(status)
  var relay = status.connected === true
  if (direct && relay) {
    return { label: strings.t("status.lanRelay"), tone: "ok" }
  }
  if (direct) {
    return { label: strings.t("status.lanReady"), tone: "ok" }
  }
  if (relay) {
    return { label: strings.t("status.relay"), tone: "ok" }
  }
  return { label: strings.t("status.offline"), tone: "muted" }
}
