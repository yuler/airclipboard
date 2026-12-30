import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "Helpers.js" as Helpers

// Manages the long-lived daemon_bridge.py watcher (Unix socket HTTP + SSE),
// one-shot RPC commands, daemon startup, clipboard writes, and desktop notifications.
Item {
  id: root

  property string pluginDir: ""
  property var settings: ({})
  property var strings: null

  // Connection & daemon state
  property bool daemonConnected: false
  property string connectionError: ""
  property var status: null
  property var recent: []
  property var guests: []
  property var latestSkipWarning: null

  // Ephemeral UI state
  property string pairingURI: ""
  property string pairingError: ""
  property string guestError: ""
  property string actionError: ""
  property string broadcastNotice: ""
  property string configError: ""
  property string configSavedNotice: ""
  // Systemd, UFW, and relay-probe helpers (see SystemServiceHelper.qml)
  readonly property bool relayTesting: sysHelper.relayTesting
  property alias relayTestMessage: sysHelper.relayTestMessage
  readonly property bool relayTestOk: sysHelper.relayTestOk
  readonly property bool systemdEnabled: sysHelper.systemdEnabled
  readonly property bool systemdBusy: sysHelper.systemdBusy
  readonly property string systemdError: sysHelper.systemdError
  readonly property int firewallBlockedPort: sysHelper.firewallBlockedPort
  readonly property bool firewallDismissed: sysHelper.firewallDismissed
  readonly property bool firewallBusy: sysHelper.firewallBusy
  readonly property string firewallError: sysHelper.firewallError
  readonly property string firewallCommand: sysHelper.firewallCommand
  readonly property var devInfo: sysHelper.devInfo
  readonly property bool pluginReloading: sysHelper.pluginReloading
  property bool busy: false
  property int nowSec: Math.floor(Date.now() / 1000)

  SystemServiceHelper {
    id: sysHelper
    pluginDir: root.pluginDir
    strings: root.strings
    onFirewallUpdated: {
      root.checkFirewall()
      root.refresh()
    }
  }

  readonly property bool paired: status !== null && status.paired === true
  readonly property bool paused: status !== null && status.paused === true
  readonly property bool hasDirectError: Helpers.hasDirectError(status)
  readonly property bool guestActive: guests && guests.length > 0
  readonly property var connectedPeers: (status && Array.isArray(status.peers)) ? status.peers : []
  readonly property var allGroups: (status && Array.isArray(status.groups)) ? status.groups : []
  readonly property string activeGroupName: {
    if (!status) return "Default"
    if (status.group_name && String(status.group_name).trim() !== "") return String(status.group_name)
    if (Array.isArray(status.groups)) {
      for (var i = 0; i < status.groups.length; i++) {
        if (status.groups[i] && status.groups[i].active && status.groups[i].name) {
          return String(status.groups[i].name)
        }
      }
    }
    return "Default"
  }
  readonly property bool autoBroadcast: status !== null && status.auto_broadcast === true
  readonly property bool autoWriteClipboard: status !== null && status.auto_write_clipboard === true

  readonly property bool notifyOnReceive: settings && settings.notifyOnReceive !== undefined ? settings.notifyOnReceive === true : true
  readonly property bool notifyOnPeer: settings && settings.notifyOnPeer !== undefined ? settings.notifyOnPeer === true : true

  signal stateUpdated()
  signal channelCreated()

  // Periodic clock tick so relative timestamps and guest countdowns stay live
  Timer {
    interval: 1000
    repeat: true
    running: root.daemonConnected
    onTriggered: root.nowSec = Math.floor(Date.now() / 1000)
  }

  Timer {
    id: watcherRestartTimer
    interval: 3000
    repeat: false
    onTriggered: {
      if (!watcherProc.running && root.pluginDir !== "") {
        watcherProc.running = true
      }
    }
  }

  Process {
    id: watcherProc
    command: ["python3", "-u", root.pluginDir + "/daemon_bridge.py", "watch"]
    running: root.pluginDir !== ""
    stdout: SplitParser {
      onRead: function(line) {
        var trimmed = String(line || "").trim()
        if (!trimmed) return
        try {
          var msg = JSON.parse(trimmed)
          if (msg.kind === "state") {
            root.daemonConnected = msg.connected === true
            root.connectionError = msg.connected ? "" : String(msg.error || "daemon_not_running")
            if (msg.connected) {
              root.status = msg.status || null
              root.recent = Array.isArray(msg.recent) ? msg.recent : []
              root.guests = Array.isArray(msg.guests) ? msg.guests : []
              sysHelper.applyBlockedPort(Number(msg.ufw_blocked_port || 0))
              root.nowSec = Math.floor(Date.now() / 1000)
            } else {
              root.status = null
              root.recent = []
              root.guests = []
              root.pairingURI = ""
              sysHelper.resetFirewall()
            }
            root.stateUpdated()
          } else if (msg.kind === "event" && msg.event) {
            root._handleEvent(msg.event)
          }
        } catch (e) {
          // Ignore malformed line
        }
      }
    }
    onExited: function(exitCode, exitStatus) {
      root.daemonConnected = false
      root.connectionError = "watcher_exited"
      watcherRestartTimer.start()
    }
  }

  function _handleEvent(ev) {
    var t = String(ev.type || "")
    if (t === "payload_skipped") {
      root.latestSkipWarning = {
        reason: String(ev.reason || "unknown"),
        size: ev.size || 0,
        ts: ev.ts || Math.floor(Date.now() / 1000)
      }
    } else if (t === "clipboard_received" && root.notifyOnReceive) {
      var who = String(ev.sender || "") || (root.strings ? root.strings.t("notify.anotherDevice") : "another device")
      var route = root.strings ? Helpers.routeLabel(ev.route, root.strings) : String(ev.route || "")
      var title = root.strings ? root.strings.t("notify.receivedTitle") : "Clipboard received"
      var body = root.strings
        ? root.strings.t("notify.receivedBody").arg(who).arg(route)
        : ("From " + who + " via " + route)
      // Privacy invariant: never include clipboard plaintext in notifications.
      root._sendNotification(title, body)
    } else if (t === "peer_connected" && root.notifyOnPeer) {
      var peer = String(ev.sender || "") || (root.strings ? root.strings.t("notify.aDevice") : "A device")
      var pRoute = root.strings ? Helpers.routeLabel(ev.route, root.strings) : String(ev.route || "")
      var pTitle = root.strings ? root.strings.t("notify.peerTitle") : "Device connected"
      var pBody = root.strings
        ? root.strings.t("notify.peerBody").arg(peer).arg(pRoute)
        : (peer + " connected via " + pRoute)
      root._sendNotification(pTitle, pBody)
    }
  }

  function _sendNotification(title, body) {
    Quickshell.execDetached([
      "notify-send",
      "-a", "AirClipboard",
      "-t", "3500",
      String(title),
      String(body)
    ])
  }

  // Serialized one-shot RPC runner (passes JSON body via stdin so secrets never appear in argv)
  property var _rpcQueue: []
  property var _activeRpc: null

  Process {
    id: rpcProc
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var req = root._activeRpc
        root._activeRpc = null
        var res = { ok: false, status: 0, error: "empty_response", body: null }
        var trimmed = String(text || "").trim()
        if (trimmed) {
          try { res = JSON.parse(trimmed) } catch (e) { res.error = "invalid_json" }
        }
        if (req && typeof req.callback === "function") {
          req.callback(res)
        }
        root._drainRpc()
      }
    }
    onExited: function(exitCode, exitStatus) {
      if (root._activeRpc) {
        var req = root._activeRpc
        root._activeRpc = null
        if (typeof req.callback === "function") {
          req.callback({ ok: false, status: 0, error: "rpc_failed", body: null })
        }
      }
      root._drainRpc()
    }
  }

  function _drainRpc() {
    if (rpcProc.running || _activeRpc !== null) return
    if (_rpcQueue.length === 0) {
      root.busy = false
      return
    }
    var next = _rpcQueue.shift()
    _activeRpc = next
    root.busy = true
    var cmd = ["python3", "-u", root.pluginDir + "/daemon_bridge.py", "call", next.method, next.path]
    var hasPayload = next.payload !== null && next.payload !== undefined
    if (hasPayload) {
      cmd.push("--stdin")
    }
    rpcProc.command = cmd
    rpcProc.stdinEnabled = hasPayload
    rpcProc.running = true
    if (hasPayload) {
      rpcProc.write(JSON.stringify(next.payload) + "\n")
    }
  }

  function rpc(method, path, payload, callback) {
    _rpcQueue.push({ method: method, path: path, payload: payload, callback: callback })
    _drainRpc()
  }

  // Public actions
  function refresh() {
    rpc("GET", "/status", null, function(r) {
      if (r.ok && r.body) {
        root.daemonConnected = true
        root.connectionError = ""
        root.status = r.body
        root.checkFirewall()
      }
    })
    rpc("GET", "/recent", null, function(r) {
      if (r.ok && Array.isArray(r.body)) root.recent = r.body
    })
    rpc("GET", "/guest", null, function(r) {
      if (r.ok && Array.isArray(r.body)) root.guests = r.body
    })
  }

  Timer {
    id: broadcastNoticeTimer
    interval: 2500
    repeat: false
    onTriggered: root.broadcastNotice = ""
  }

  Timer {
    id: configNoticeTimer
    interval: 2500
    repeat: false
    onTriggered: root.configSavedNotice = ""
  }

  function checkFirewall() {
    var addr = (root.status && (root.status.direct_addr || root.status.listen_addr)) ? String(root.status.direct_addr || root.status.listen_addr) : ""
    sysHelper.checkFirewall(addr, root.status !== null && root.status.direct_ready === true)
  }

  function allowFirewallPort() { sysHelper.allowFirewallPort() }
  function dismissFirewallWarning() { sysHelper.dismissFirewallWarning() }
  function refreshSystemdStatus() { sysHelper.refreshSystemdStatus() }
  function refreshDevInfo() { sysHelper.refreshDevInfo() }
  function reloadPlugin() { sysHelper.reloadPlugin() }
  function setSystemdEnabled(enabled) { sysHelper.setSystemdEnabled(enabled) }

  function startDaemon() {
    root.actionError = ""
    Quickshell.execDetached([
      "sh", "-c",
      "if systemctl --user is-enabled --quiet airclipboard.service 2>/dev/null; then " +
      "pkill -x airclipboard 2>/dev/null || true; sleep 0.2; systemctl --user start airclipboard.service; " +
      "else exec airclipboard daemon >/dev/null 2>&1; fi"
    ])
  }

  function restartDaemon() {
    root.actionError = ""
    Quickshell.execDetached([
      "sh", "-c",
      "if systemctl --user is-active --quiet airclipboard.service 2>/dev/null || systemctl --user is-enabled --quiet airclipboard.service 2>/dev/null; then " +
      "systemctl --user stop airclipboard.service 2>/dev/null || true; pkill -x airclipboard 2>/dev/null || true; sleep 0.2; systemctl --user start airclipboard.service; " +
      "else pkill -x airclipboard 2>/dev/null || true; sleep 0.2; exec airclipboard daemon >/dev/null 2>&1; fi"
    ])
  }

  function togglePause() {
    if (!root.daemonConnected || !root.paired) return
    var path = root.paused ? "/resume" : "/pause"
    rpc("POST", path, null, function(r) {
      if (r.ok && r.body) root.status = r.body
      else root.actionError = String(r.error || "")
    })
  }

  function formatBroadcastNotice(body) {
    if (body && body.queued === true) {
      return root.strings
        ? root.strings.t("main.broadcastQueued", "Queued · No devices online")
        : "Queued · No devices online"
    }
    if (body && typeof body.delivered_count === "number" && body.delivered_count > 0) {
      return root.strings
        ? root.strings.t("main.broadcastDelivered", "Sent to %1 online").arg(body.delivered_count)
        : ("Sent to " + body.delivered_count + " online")
    }
    return root.strings
      ? root.strings.t("main.broadcastSent", "Sent to %1").arg(root.activeGroupName)
      : ("Sent to " + root.activeGroupName)
  }

  function broadcast() {
    root.actionError = ""
    root.broadcastNotice = ""
    rpc("POST", "/push", {}, function(r) {
      if (!r.ok) {
        root.actionError = String(r.error || "broadcast failed")
      } else {
        root.broadcastNotice = formatBroadcastNotice(r.body)
        broadcastNoticeTimer.restart()
        root.refresh()
      }
    })
  }

  function broadcastText(text, onDone) {
    root.actionError = ""
    root.broadcastNotice = ""
    rpc("POST", "/push", { text: String(text || "") }, function(r) {
      if (!r.ok) {
        root.actionError = String(r.error || "broadcast failed")
        if (typeof onDone === "function") onDone(false)
      } else {
        root.broadcastNotice = formatBroadcastNotice(r.body)
        broadcastNoticeTimer.restart()
        root.refresh()
        if (typeof onDone === "function") onDone(true)
      }
    })
  }

  function broadcastImage(imagePath, mime, onDone) {
    var path = String(imagePath || "").trim()
    if (!path) {
      if (typeof onDone === "function") onDone(false)
      return
    }
    root.actionError = ""
    root.broadcastNotice = ""
    var payload = { image_path: path }
    if (mime) payload.mime = String(mime)
    rpc("POST", "/push", payload, function(r) {
      if (!r.ok) {
        root.actionError = String(r.error || "broadcast image failed")
        if (typeof onDone === "function") onDone(false)
      } else {
        root.broadcastNotice = formatBroadcastNotice(r.body)
        broadcastNoticeTimer.restart()
        root.refresh()
        if (typeof onDone === "function") onDone(true)
      }
    })
  }

  function broadcastFile(filePath, metaOrDone, maybeDone) {
    var path = String(filePath || "").trim()
    var meta = (metaOrDone && typeof metaOrDone === "object") ? metaOrDone : null
    var onDone = (typeof metaOrDone === "function") ? metaOrDone : maybeDone
    if (!path) {
      if (typeof onDone === "function") onDone(false)
      return
    }
    root.actionError = ""
    root.broadcastNotice = ""
    var payload = { file_path: path }
    if (meta) {
      if (meta.mime) payload.mime = String(meta.mime)
      if (meta.filename) payload.filename = String(meta.filename)
      if (meta.width && Number(meta.width) > 0) payload.width = Number(meta.width)
      if (meta.height && Number(meta.height) > 0) payload.height = Number(meta.height)
      if (meta.duration && Number(meta.duration) > 0) payload.duration = Number(meta.duration)
      if (meta.thumbnail) payload.thumbnail_base64 = String(meta.thumbnail)
    }
    rpc("POST", "/push", payload, function(r) {
      if (!r.ok) {
        root.actionError = String(r.error || "broadcast file failed")
        if (typeof onDone === "function") onDone(false)
      } else {
        root.broadcastNotice = formatBroadcastNotice(r.body)
        broadcastNoticeTimer.restart()
        root.refresh()
        if (typeof onDone === "function") onDone(true)
      }
    })
  }

  function downloadRecent(id, onDone) {
    if (!id) {
      if (typeof onDone === "function") onDone(false, "", "missing item id")
      return
    }
    root.actionError = ""
    rpc("POST", "/recent/" + encodeURIComponent(String(id)) + "/download", null, function(r) {
      if (r.ok && r.body) {
        root.refresh()
        if (typeof onDone === "function") onDone(true, String(r.body.saved_path || ""), "")
      } else {
        var err = String(r.error || "download failed")
        root.actionError = err
        if (typeof onDone === "function") onDone(false, "", err)
      }
    })
  }

  function pushClipboard() {
    root.broadcast()
  }

  function pullClipboard() {
    root.actionError = ""
    rpc("POST", "/pull", null, function(r) {
      if (!r.ok) root.actionError = String(r.error || "pull failed")
      else root.refresh()
    })
  }

  function writeRecent(id, onDone) {
    root.actionError = ""
    rpc("POST", "/recent/" + encodeURIComponent(String(id)) + "/write", null, function(r) {
      if (!r.ok) {
        root.actionError = String(r.error || "write failed")
        if (typeof onDone === "function") onDone(false)
      } else {
        root.refresh()
        if (typeof onDone === "function") onDone(true)
      }
    })
  }

  function rebroadcastRecent(id, onDone) {
    root.actionError = ""
    root.broadcastNotice = ""
    rpc("POST", "/recent/" + encodeURIComponent(String(id)) + "/rebroadcast", null, function(r) {
      if (!r.ok) {
        root.actionError = String(r.error || "rebroadcast failed")
        if (typeof onDone === "function") onDone(false)
      } else {
        root.broadcastNotice = formatBroadcastNotice(r.body)
        broadcastNoticeTimer.restart()
        root.refresh()
        if (typeof onDone === "function") onDone(true)
      }
    })
  }

  function deleteRecent(id) {
    root.actionError = ""
    rpc("DELETE", "/recent/" + encodeURIComponent(String(id)), null, function(r) {
      if (!r.ok) root.actionError = String(r.error || "delete failed")
      else root.refresh()
    })
  }

  function clearHistory() {
    root.actionError = ""
    rpc("DELETE", "/recent", null, function(r) {
      if (!r.ok) root.actionError = String(r.error || "clear failed")
      else root.refresh()
    })
  }

  function switchGroup(id) {
    if (!id) return
    root.actionError = ""
    rpc("POST", "/groups/" + encodeURIComponent(String(id)) + "/activate", null, function(r) {
      if (r.ok) {
        root.pairingURI = ""
        root.refresh()
      } else {
        root.actionError = String(r.error || "switch group failed")
      }
    })
  }

  function createGroup(name, onDone) {
    var trimmed = String(name || "").trim()
    if (!trimmed) return
    root.actionError = ""
    rpc("POST", "/groups", { name: trimmed }, function(r) {
      if (r.ok) {
        root.pairingURI = ""
        root.refresh()
        if (typeof onDone === "function") onDone(true)
      } else {
        root.actionError = String(r.error || "create group failed")
        if (typeof onDone === "function") onDone(false)
      }
    })
  }

  function updateConfig(patch, onDone) {
    root.configError = ""
    root.configSavedNotice = ""
    rpc("POST", "/config", patch, function(r) {
      if (r.ok && r.body) {
        root.status = r.body
        root.checkFirewall()
        root.configSavedNotice = root.strings ? root.strings.t("settings.saved") : "Saved"
        configNoticeTimer.restart()
        if (typeof onDone === "function") onDone(true)
      } else {
        root.configError = String(r.error || "failed to update config")
        if (typeof onDone === "function") onDone(false)
      }
    })
  }

  function dismissSkipWarning() {
    root.latestSkipWarning = null
  }

  function initNewChannel() {
    root.pairingError = ""
    rpc("POST", "/init", null, function(r) {
      if (r.ok && r.body) {
        root.status = r.body
        root.channelCreated()
        root.loadPairingURI()
        root.refresh()
      } else {
        root.pairingError = String(r.error || "init failed")
      }
    })
  }

  function pairWithURI(uri) {
    var trimmed = String(uri || "").trim()
    if (!trimmed) return
    root.pairingError = ""
    rpc("POST", "/pair", { uri: trimmed }, function(r) {
      if (r.ok && r.body) {
        root.status = r.body
        root.refresh()
      } else {
        root.pairingError = String(r.error || "pair failed")
      }
    })
  }

  function loadPairingURI() {
    root.pairingError = ""
    rpc("GET", "/pairing-uri", null, function(r) {
      if (r.ok && r.body && r.body.pairing_uri) {
        root.pairingURI = String(r.body.pairing_uri)
      } else {
        root.pairingError = String(r.error || "failed to load pairing URI")
      }
    })
  }

  function resetKey() {
    root.pairingError = ""
    rpc("POST", "/reset", null, function(r) {
      if (r.ok && r.body) {
        root.status = r.body
        root.pairingURI = ""
        root.loadPairingURI()
        root.refresh()
      } else {
        root.pairingError = String(r.error || "reset failed")
      }
    })
  }

  function refreshGuests() {
    rpc("GET", "/guest", null, function(r) {
      if (r.ok && Array.isArray(r.body)) {
        root.guests = r.body
      }
    })
  }

  function joinGroup(uri, onDone) {
    var trimmed = String(uri || "").trim()
    if (!trimmed) return
    root.actionError = ""
    rpc("POST", "/groups", { uri: trimmed }, function(r) {
      if (r.ok) {
        root.pairingURI = ""
        root.refresh()
        if (typeof onDone === "function") onDone(true)
      } else {
        root.actionError = String(r.error || "join group failed")
        if (typeof onDone === "function") onDone(false)
      }
    })
  }

  function createGuest(mode) {
    root.guestError = ""
    rpc("POST", "/guest", { mode: mode, ttl_seconds: 300 }, function(r) {
      if (r.ok) {
        root.refreshGuests()
      } else {
        root.guestError = String(r.error || "failed to create guest link")
      }
    })
  }

  function createGuestForText(text, onDone) {
    var payloadText = String(text || "")
    if (!payloadText) {
      if (typeof onDone === "function") onDone(false, null, "empty text")
      return
    }
    root.guestError = ""
    rpc("POST", "/guest", { mode: "read-once", ttl_seconds: 300, text: payloadText }, function(r) {
      if (r.ok && r.body) {
        root.refreshGuests()
        if (typeof onDone === "function") onDone(true, r.body, "")
      } else {
        var err = String(r.error || "failed to create guest link")
        root.guestError = err
        if (typeof onDone === "function") onDone(false, null, err)
      }
    })
  }

  function closeGuest(channelId) {
    root.guestError = ""
    rpc("DELETE", "/guest/" + encodeURIComponent(String(channelId)), null, function(r) {
      if (r.ok) {
        root.refreshGuests()
      } else {
        root.guestError = String(r.error || "failed to close guest session")
      }
    })
  }

  function pushBatch(paths, onDone) {
    if (!Array.isArray(paths) || paths.length === 0) return
    root.actionError = ""
    rpc("POST", "/push-batch", { paths: paths }, function(r) {
      if (r.ok && r.body) {
        root.refresh()
        if (typeof onDone === "function") onDone(true, r.body)
      } else {
        root.actionError = String(r.error || "batch push failed")
        if (typeof onDone === "function") onDone(false, null)
      }
    })
  }

  function saveBatch(batchId, dir, onDone) {
    if (!batchId) return
    root.actionError = ""
    var payload = dir ? { dir: String(dir) } : {}
    rpc("POST", "/recent/batch/" + encodeURIComponent(String(batchId)) + "/save", payload, function(r) {
      if (r.ok && r.body) {
        root.refresh()
        if (typeof onDone === "function") onDone(true, r.body)
      } else {
        root.actionError = String(r.error || "save batch failed")
        if (typeof onDone === "function") onDone(false, null)
      }
    })
  }

  function writeBatchToClipboard(batchId, onDone) {
    if (!batchId) return
    root.actionError = ""
    rpc("POST", "/recent/batch/" + encodeURIComponent(String(batchId)) + "/write", null, function(r) {
      if (r.ok) {
        if (typeof onDone === "function") onDone(true)
      } else {
        root.actionError = String(r.error || "copy batch failed")
        if (typeof onDone === "function") onDone(false)
      }
    })
  }

  function testRelay(url, token, onDone) { sysHelper.testRelay(url, token, onDone) }

  // Copy helper via daemon_bridge.py copy (never puts sensitive URIs in argv)
  Process {
    id: copyProc
    command: ["python3", "-u", root.pluginDir + "/daemon_bridge.py", "copy"]
    stdinEnabled: true
    running: false
  }

  function copyText(text) {
    var s = String(text || "")
    if (!s) return
    copyProc.running = false
    copyProc.stdinEnabled = true
    copyProc.running = true
    copyProc.write(JSON.stringify(s) + "\n")
  }
}
