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
  property bool systemdEnabled: false
  property bool systemdBusy: false
  property string systemdError: ""
  property int firewallBlockedPort: 0
  property bool firewallDismissed: false
  property bool firewallBusy: false
  property string firewallError: ""
  property bool busy: false
  property int nowSec: Math.floor(Date.now() / 1000)

  readonly property string firewallCommand: firewallBlockedPort > 0
    ? ("sudo ufw allow " + firewallBlockedPort + "/tcp comment 'AirClipboard'")
    : ""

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
              var blocked = Number(msg.ufw_blocked_port || 0)
              if (blocked !== root.firewallBlockedPort) {
                root.firewallBlockedPort = blocked
                root.firewallDismissed = false
                if (blocked === 0) root.firewallError = ""
              }
              root.nowSec = Math.floor(Date.now() / 1000)
            } else {
              root.status = null
              root.recent = []
              root.guests = []
              root.pairingURI = ""
              root.firewallBlockedPort = 0
              root.firewallDismissed = false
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

  Process {
    id: systemdCheckProc
    command: ["systemctl", "--user", "is-enabled", "airclipboard.service"]
    running: false
    onExited: function(exitCode, exitStatus) {
      root.systemdEnabled = (exitCode === 0)
      root.systemdBusy = false
    }
  }

  Process {
    id: systemdActionProc
    running: false
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim()
        if (msg) root._lastSystemdStderr = msg
      }
    }
    onExited: function(exitCode, exitStatus) {
      if (exitCode !== 0) {
        root.systemdError = root._lastSystemdStderr || "systemctl failed"
      } else {
        root.systemdError = ""
      }
      root._lastSystemdStderr = ""
      root.refreshSystemdStatus()
    }
  }
  property string _lastSystemdStderr: ""

  Process {
    id: firewallCheckProc
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var trimmed = String(text || "").trim()
        if (!trimmed) return
        try {
          var res = JSON.parse(trimmed)
          var blocked = Number(res.blocked_port || 0)
          if (blocked !== root.firewallBlockedPort) {
            root.firewallBlockedPort = blocked
            root.firewallDismissed = false
          }
          if (blocked === 0) root.firewallError = ""
        } catch (e) {}
      }
    }
  }

  Process {
    id: firewallAllowProc
    running: false
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim()
        if (msg) root._lastFirewallStderr = msg
      }
    }
    onExited: function(exitCode, exitStatus) {
      root.firewallBusy = false
      if (exitCode !== 0) {
        root.firewallError = root._lastFirewallStderr || (root.strings ? root.strings.t("firewall.allowFailed") : "Authorization cancelled or failed")
      } else {
        root.firewallError = ""
      }
      root._lastFirewallStderr = ""
      root.checkFirewall()
      root.refresh()
    }
  }
  property string _lastFirewallStderr: ""

  function checkFirewall() {
    if (!root.pluginDir || firewallCheckProc.running) return
    var addr = (root.status && (root.status.direct_addr || root.status.listen_addr)) ? String(root.status.direct_addr || root.status.listen_addr) : ""
    if (!addr || !root.status || !root.status.direct_ready) {
      root.firewallBlockedPort = 0
      return
    }
    firewallCheckProc.command = ["python3", "-u", root.pluginDir + "/daemon_bridge.py", "ufw-check", addr]
    firewallCheckProc.running = true
  }

  function allowFirewallPort() {
    if (root.firewallBusy || firewallAllowProc.running || root.firewallBlockedPort <= 0) return
    root.firewallBusy = true
    root.firewallError = ""
    root._lastFirewallStderr = ""
    firewallAllowProc.command = [
      "pkexec", "ufw", "allow",
      String(root.firewallBlockedPort) + "/tcp",
      "comment", "AirClipboard"
    ]
    firewallAllowProc.running = true
  }

  function dismissFirewallWarning() {
    root.firewallDismissed = true
  }

  function refreshSystemdStatus() {
    if (systemdCheckProc.running) return
    systemdCheckProc.running = true
  }

  function setSystemdEnabled(enabled) {
    if (root.systemdBusy || systemdActionProc.running) return
    root.systemdBusy = true
    root.systemdError = ""
    root._lastSystemdStderr = ""
    if (enabled) {
      var unitSrc = root.pluginDir + "/systemd/airclipboard.service"
      systemdActionProc.command = [
        "sh", "-c",
        "mkdir -p \"$HOME/.config/systemd/user\" && " +
        "if [ ! -f \"$HOME/.config/systemd/user/airclipboard.service\" ] && [ -f \"$1\" ]; then cp \"$1\" \"$HOME/.config/systemd/user/airclipboard.service\"; fi && " +
        "systemctl --user daemon-reload && systemctl --user enable --now airclipboard.service",
        "sh", unitSrc
      ]
    } else {
      systemdActionProc.command = ["systemctl", "--user", "disable", "airclipboard.service"]
    }
    systemdActionProc.running = true
  }

  function startDaemon() {
    root.actionError = ""
    Quickshell.execDetached(["sh", "-c", "exec airclipboard daemon >/dev/null 2>&1"])
  }

  function restartDaemon() {
    root.actionError = ""
    Quickshell.execDetached([
      "sh", "-c",
      "if systemctl --user is-active --quiet airclipboard.service 2>/dev/null; then " +
      "systemctl --user restart airclipboard.service; " +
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

  function broadcast() {
    root.actionError = ""
    root.broadcastNotice = ""
    rpc("POST", "/push", {}, function(r) {
      if (!r.ok) {
        root.actionError = String(r.error || "broadcast failed")
      } else {
        root.broadcastNotice = root.strings
          ? root.strings.t("main.broadcastSent", "Sent to %1").arg(root.activeGroupName)
          : ("Sent to " + root.activeGroupName)
        broadcastNoticeTimer.restart()
        root.refresh()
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

  function writeRecent(id) {
    root.actionError = ""
    rpc("POST", "/recent/" + encodeURIComponent(String(id)) + "/write", null, function(r) {
      if (!r.ok) root.actionError = String(r.error || "write failed")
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
    rpc("POST", "/pair", { pairing_uri: trimmed }, function(r) {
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

  function createGuest(mode) {
    root.guestError = ""
    rpc("POST", "/guest", { mode: mode, ttl_seconds: 600 }, function(r) {
      if (r.ok) {
        root.refreshGuests()
      } else {
        root.guestError = String(r.error || "failed to create guest link")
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
