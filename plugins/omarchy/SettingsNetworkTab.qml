import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers

// Flat Network settings tab matching prototypes/04-omarchy-redesign/screens/03-settings.js (settings-network).
Column {
  id: root

  property var daemon: null
  property var strings: null
  property bool showHints: false
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family
  property bool relayEnabled: false

  readonly property bool inputFocused: directPortField.activeFocus || relayUrlField.activeFocus || relayTokenField.activeFocus

  signal toggleHints()

  spacing: Style.space(8)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  function extractPortDisplay(addr) {
    var s = String(addr || "").trim()
    if (!s) return "47890"
    if (s.charAt(0) === ":") return s.slice(1)
    if (s.indexOf("0.0.0.0:") === 0 || s.indexOf("[::]:") === 0) {
      return s.slice(s.lastIndexOf(":") + 1)
    }
    return s
  }

  function normalizeListenAddr(input) {
    var s = String(input || "").trim()
    if (!s) return ":47890"
    if (/^[0-9]+$/.test(s)) return ":" + s
    return s
  }

  function normalizedPortDisplay(input) {
    var s = String(input || "").trim()
    var idx = s.lastIndexOf(":")
    if (idx >= 0) return s.slice(idx + 1) || "47890"
    return s || "47890"
  }

  function syncFromStatus() {
    if (!daemon || !daemon.status) return
    var st = daemon.status
    directPortField.text = extractPortDisplay(st.listen_addr || st.direct_addr || ":47890")
    var rUrl = String(st.relay_url || "").trim()
    root.relayEnabled = rUrl !== ""
    if (rUrl !== "") relayUrlField.text = rUrl
    relayTokenField.text = ""
  }

  function applyPort() {
    if (!daemon || daemon.busy) return
    daemon.updateConfig({ listen_addr: root.normalizeListenAddr(directPortField.text) }, function(ok) {
      if (ok) root.syncFromStatus()
    })
  }

  function saveRelay() {
    if (!daemon || daemon.busy) return
    var patch = {
      relay_url: root.relayEnabled ? relayUrlField.text.trim() : ""
    }
    if (root.relayEnabled && relayTokenField.text.length > 0) {
      patch.relay_token = relayTokenField.text
    }
    daemon.updateConfig(patch, function(ok) {
      if (ok) root.syncFromStatus()
    })
  }

  function runRelayTest() {
    if (!daemon || daemon.relayTesting) return
    daemon.testRelay(relayUrlField.text.trim(), relayTokenField.text)
  }

  function toggleRelay() {
    var next = !root.relayEnabled
    root.relayEnabled = next
    if (!next && daemon && !daemon.busy) {
      daemon.relayTestMessage = ""
      daemon.updateConfig({ relay_url: "" })
    }
  }

  function handleKey(event) {
    var text = String(event.text || "")
    if (!daemon || !daemon.daemonConnected || !daemon.paired) return false
    if (event.key === Qt.Key_Space) {
      root.toggleRelay()
      return true
    }
    if (text === "t" && root.relayEnabled) {
      root.runRelayTest()
      return true
    }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      root.saveRelay()
      return true
    }
    return false
  }

  Text {
    visible: !daemon || !daemon.daemonConnected
    width: parent.width
    textFormat: Text.PlainText
    text: root.t("settings.startDaemonToConfigure")
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
  }

  Column {
    visible: daemon !== null && daemon.daemonConnected && !daemon.paired
    width: parent.width
    spacing: Style.space(8)

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.t("settings.unpairedNetworkHint")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }

    Button {
      width: parent.width
      text: root.t("unpaired.createChannel")
      bordered: true
      selected: true
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      onClicked: if (daemon && !daemon.busy) daemon.initNewChannel()
    }
  }

  Column {
    visible: daemon !== null && daemon.daemonConnected && daemon.paired
    width: parent.width
    spacing: Style.space(8)

    // ---------- LAN Direct ----------
    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("settings.sectionLanDirect").toUpperCase()
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
        font.bold: true
        font.letterSpacing: 0.8
      }

      Text {
        textFormat: Text.PlainText
        text: (daemon && daemon.hasDirectError)
          ? ("● " + root.t("status.portConflict"))
          : ((daemon && daemon.status && Helpers.isDirectReady(daemon.status))
            ? ("● " + root.t("settings.listening"))
            : ("○ " + root.t("status.offline")))
        color: (daemon && daemon.hasDirectError) ? root.urgent : root.accent
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
      }
    }

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      Text {
        Layout.preferredWidth: Style.space(38)
        textFormat: Text.PlainText
        text: root.t("settings.port")
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      TextField {
        id: directPortField
        Layout.fillWidth: true
        placeholderText: "47890"
        foreground: root.foreground
        accent: root.accent
        onAccepted: root.applyPort()
      }

      Button {
        text: root.t("action.apply")
        bordered: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        opacity: (daemon && !daemon.busy) ? 1.0 : 0.45
        onClicked: root.applyPort()
      }
    }

    Text {
      visible: daemon !== null && daemon.hasDirectError
      width: parent.width
      textFormat: Text.PlainText
      text: (daemon && daemon.status && daemon.status.direct_error) ? String(daemon.status.direct_error) : ""
      color: root.urgent
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
      wrapMode: Text.WordWrap
    }

    Text {
      visible: daemon !== null && !daemon.hasDirectError && daemon.status !== null && Boolean(daemon.status.lan_ip)
      width: parent.width
      leftPadding: Style.space(44)
      textFormat: Text.PlainText
      text: {
        var ip = (daemon && daemon.status && daemon.status.lan_ip) ? String(daemon.status.lan_ip) : ""
        if (!ip) return ""
        var url = "http://" + ip + ":" + root.normalizedPortDisplay(directPortField.text)
        var ufw = (daemon && daemon.firewallBlockedPort > 0) ? root.t("settings.ufwBlocked") : root.t("settings.ufwAllowed")
        return url + " · " + ufw
      }
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
      elide: Text.ElideRight
    }

    FirewallWarningCard {
      visible: daemon !== null && !daemon.hasDirectError && daemon.firewallBlockedPort > 0
      width: parent.width
      daemon: root.daemon
      strings: root.strings
      dismissible: false
      foreground: root.foreground
      accent: root.accent
      urgent: root.urgent
      dim: root.dim
      fontFamily: root.fontFamily
    }

    PanelSeparator {
      width: parent.width
      foreground: root.foreground
    }

    // ---------- Blind Relay ----------
    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.t("settings.sectionRelay").toUpperCase()
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
      font.bold: true
      font.letterSpacing: 0.8
    }

    Rectangle {
      width: parent.width
      implicitHeight: relayToggleRow.implicitHeight + Style.space(10)
      radius: Math.min(2, Style.cornerRadius)
      color: root.showHints ? root.alpha(root.accent, 0.16) : "transparent"

      RowLayout {
        id: relayToggleRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.space(6)
        anchors.rightMargin: Style.space(6)
        spacing: Style.space(8)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: root.t("settings.enableRelay")
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        ToggleSwitch {
          checked: root.relayEnabled
          busy: daemon !== null && daemon.busy
          foreground: root.foreground
          accent: root.accent
          onToggled: root.toggleRelay()
        }
      }
    }

    Text {
      visible: !root.relayEnabled
      width: parent.width
      textFormat: Text.PlainText
      text: root.t("settings.relayDisabledLanOnly")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
      wrapMode: Text.WordWrap
    }

    TextField {
      id: relayUrlField
      visible: root.relayEnabled
      width: parent.width
      placeholderText: "https://relay.example.com"
      foreground: root.foreground
      accent: root.accent
      onAccepted: root.saveRelay()
    }

    TextField {
      id: relayTokenField
      visible: root.relayEnabled
      width: parent.width
      password: true
      placeholderText: (daemon && daemon.status && daemon.status.relay_token_set === true)
        ? root.t("settings.relayTokenConfigured")
        : root.t("settings.relayTokenOptional")
      foreground: root.foreground
      accent: root.accent
      onAccepted: root.saveRelay()
    }

    // Test result or live connection status
    Text {
      visible: root.relayEnabled && daemon !== null && (daemon.relayTestMessage !== "" || daemon.relayTesting)
      width: parent.width
      textFormat: Text.PlainText
      text: (daemon && daemon.relayTesting) ? root.t("settings.relayTesting") : (daemon ? daemon.relayTestMessage : "")
      color: (daemon && daemon.relayTesting)
        ? root.dim
        : ((daemon && daemon.relayTestOk) ? root.accent : root.urgent)
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
      wrapMode: Text.WordWrap
    }

    RowLayout {
      visible: root.relayEnabled
      width: parent.width
      spacing: Style.space(8)

      Item {
        Layout.fillWidth: true
        implicitHeight: testBtn.implicitHeight

        Button {
          id: testBtn
          width: parent.width
          text: (daemon && daemon.relayTesting) ? root.t("settings.testing") : root.t("settings.test")
          bordered: true
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          opacity: (daemon && !daemon.relayTesting && relayUrlField.text.trim().length > 0) ? 1.0 : 0.45
          onClicked: root.runRelayTest()
        }

        HotkeyBadge {
          label: "t"
          shown: root.showHints
          mode: "corner"
          accent: root.accent
          fontFamily: root.fontFamily
        }
      }

      Item {
        Layout.fillWidth: true
        implicitHeight: saveRelayBtn.implicitHeight

        Button {
          id: saveRelayBtn
          width: parent.width
          text: root.t("settings.save")
          bordered: true
          selected: true
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          opacity: (daemon && !daemon.busy) ? 1.0 : 0.45
          onClicked: root.saveRelay()
        }

        HotkeyBadge {
          label: "↵"
          shown: root.showHints
          mode: "corner"
          accent: root.accent
          fontFamily: root.fontFamily
        }
      }
    }

    PanelSeparator {
      width: parent.width
      foreground: root.foreground
    }

    // Network footer
    RowLayout {
      width: parent.width
      spacing: Style.space(8)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("settings.networkFooter")
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
        opacity: 0.75
      }

      HelpTrigger {
        active: root.showHints
        foreground: root.foreground
        accent: root.accent
        dim: root.dim
        onToggled: root.toggleHints()
      }
    }

    HotkeyTipBar {
      width: parent.width
      shown: root.showHints
      foreground: root.foreground
      accent: root.accent
      dim: root.dim
      fontFamily: root.fontFamily
      hideLabel: root.t("hint.hide")
      leftItems: [
        { key: "↑↓", text: root.t("hint.select") },
        { key: "Space", text: root.t("hint.toggle") }
      ]
    }
  }
}
