import QtQuick
import Quickshell
import Quickshell.Io

// Manages Linux systemd user service status/toggle and UFW port check/allow via pkexec.
Item {
  id: root

  property string pluginDir: ""
  property var strings: null

  property bool systemdEnabled: false
  property bool systemdBusy: false
  property string systemdError: ""

  property int firewallBlockedPort: 0
  property bool firewallDismissed: false
  property bool firewallBusy: false
  property string firewallError: ""

  property bool relayTesting: false
  property string relayTestMessage: ""
  property bool relayTestOk: false
  property var _relayTestCb: null

  property var devInfo: null
  property bool pluginReloading: false

  onPluginDirChanged: {
    if (root.pluginDir !== "") root.refreshDevInfo()
  }

  readonly property string firewallCommand: firewallBlockedPort > 0
    ? ("sudo ufw allow " + firewallBlockedPort + "/tcp comment 'AirClipboard'")
    : ""

  signal firewallUpdated()

  property string _lastSystemdStderr: ""
  property string _lastFirewallStderr: ""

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
      root.systemdError = exitCode !== 0 ? (root._lastSystemdStderr || "systemctl failed") : ""
      root._lastSystemdStderr = ""
      root.refreshSystemdStatus()
    }
  }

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
          root.applyBlockedPort(Number(res.blocked_port || 0))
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
      root.firewallUpdated()
    }
  }

  function applyBlockedPort(blocked) {
    if (blocked !== root.firewallBlockedPort) {
      root.firewallBlockedPort = blocked
      root.firewallDismissed = false
    }
    if (blocked === 0) root.firewallError = ""
  }

  function resetFirewall() {
    root.firewallBlockedPort = 0
    root.firewallDismissed = false
    root.firewallError = ""
  }

  function checkFirewall(addr, directReady) {
    if (!root.pluginDir || firewallCheckProc.running) return
    if (!addr || !directReady) {
      root.firewallBlockedPort = 0
      return
    }
    firewallCheckProc.command = ["python3", "-u", root.pluginDir + "/daemon_bridge.py", "ufw-check", String(addr)]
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
        "pkill -x airclipboard 2>/dev/null || true; sleep 0.2; " +
        "systemctl --user daemon-reload && systemctl --user enable --now airclipboard.service",
        "sh", unitSrc
      ]
    } else {
      systemdActionProc.command = ["systemctl", "--user", "disable", "airclipboard.service"]
    }
    systemdActionProc.running = true
  }

  Process {
    id: relayTestProc
    command: ["python3", "-u", root.pluginDir + "/daemon_bridge.py", "test-relay"]
    stdinEnabled: true
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.relayTesting = false
        var res = { ok: false, status: 0, latency_ms: 0, error: "empty_response" }
        var trimmed = String(text || "").trim()
        if (trimmed) {
          try { res = JSON.parse(trimmed) } catch (e) { res.error = "invalid_json" }
        }
        root.relayTestOk = res.ok === true
        if (res.ok) {
          root.relayTestMessage = root.strings
            ? root.strings.t("settings.relayTestOk", "Reachable (%1 ms)").arg(res.latency_ms || 1)
            : ("Reachable (" + (res.latency_ms || 1) + " ms)")
        } else {
          root.relayTestMessage = root.strings
            ? root.strings.t("settings.relayTestFailed", "Failed: %1").arg(String(res.error || "unreachable"))
            : ("Failed: " + String(res.error || "unreachable"))
        }
        var cb = root._relayTestCb
        root._relayTestCb = null
        if (typeof cb === "function") cb(res)
      }
    }
    onExited: function(exitCode, exitStatus) {
      if (root.relayTesting) {
        root.relayTesting = false
        root.relayTestOk = false
        root.relayTestMessage = root.strings ? root.strings.t("settings.relayTestFailed", "Failed: %1").arg("process_error") : "Failed"
        var cb = root._relayTestCb
        root._relayTestCb = null
        if (typeof cb === "function") cb({ ok: false, error: "process_error" })
      }
    }
  }

  function testRelay(url, token, onDone) {
    var trimmed = String(url || "").trim()
    if (!trimmed) {
      root.relayTestOk = false
      root.relayTestMessage = root.strings ? root.strings.t("settings.relayTestEmpty", "Enter a Relay URL first") : "Enter a Relay URL first"
      if (typeof onDone === "function") onDone({ ok: false, error: "empty_url" })
      return
    }
    root.relayTesting = true
    root.relayTestOk = false
    root.relayTestMessage = ""
    root._relayTestCb = onDone || null
    relayTestProc.running = false
    relayTestProc.stdinEnabled = true
    relayTestProc.running = true
    relayTestProc.write(JSON.stringify({ url: trimmed, token: String(token || "") }) + "\n")
  }

  Process {
    id: devInfoProc
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var trimmed = String(text || "").trim()
        if (!trimmed) return
        try {
          root.devInfo = JSON.parse(trimmed)
        } catch (e) {}
      }
    }
  }

  Process {
    id: pluginReloadProc
    command: ["omarchy-shell", "-q", "shell", "rescanPlugins"]
    running: false
    onExited: function(exitCode, exitStatus) {
      root.pluginReloading = false
      root.refreshDevInfo()
    }
  }

  function refreshDevInfo() {
    if (!root.pluginDir || devInfoProc.running) return
    devInfoProc.command = ["python3", "-u", root.pluginDir + "/daemon_bridge.py", "dev-info"]
    devInfoProc.running = true
  }

  function reloadPlugin() {
    if (root.pluginReloading || pluginReloadProc.running) return
    root.pluginReloading = true
    pluginReloadProc.running = true
  }
}
