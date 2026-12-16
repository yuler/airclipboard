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
}
