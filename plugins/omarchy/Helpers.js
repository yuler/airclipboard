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

function formatBytes(text) {
  var b = utf8ByteLength(text)
  if (b < 1024) return b + " B"
  if (b < 1024 * 1024) return (b / 1024).toFixed(1) + " KB"
  return (b / (1024 * 1024)).toFixed(1) + " MB"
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
