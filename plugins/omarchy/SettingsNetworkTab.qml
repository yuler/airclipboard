import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers

// Network settings tab (LAN Direct listener & Blind Relay configuration).
Column {
  id: root

  property var daemon: null
  property var strings: null
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family
  property bool relayEnabled: false

  spacing: Style.space(10)

  function t(key) {
    return strings ? strings.t(key) : key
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
    if (rUrl !== "") {
      relayUrlField.text = rUrl
    }
    relayTokenField.text = ""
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
    spacing: Style.space(10)

    Column {
      width: parent.width
      spacing: Style.space(6)

      PanelSectionHeader {
        width: parent.width
        text: root.t("settings.sectionLanDirect")
        foreground: root.foreground
        fontFamily: root.fontFamily
      }

      TextField {
        id: directPortField
        width: parent.width
        placeholderText: "47890"
        foreground: root.foreground
        accent: root.accent
      }

      Text {
        visible: daemon !== null && daemon.hasDirectError
        width: parent.width
        textFormat: Text.PlainText
        text: (daemon && daemon.status && daemon.status.direct_error) ? String(daemon.status.direct_error) : ""
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      Text {
        visible: daemon !== null && !daemon.hasDirectError && daemon.status !== null && Helpers.isDirectReady(daemon.status)
        width: parent.width
        textFormat: Text.PlainText
        text: {
          var addr = (daemon && daemon.status) ? (daemon.status.direct_addr || daemon.status.listen_addr || ":47890") : ":47890"
          return strings ? strings.t("settings.listeningOn", "Listening on %1").arg(String(addr)) : ("Listening on " + addr)
        }
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      Text {
        visible: daemon !== null && daemon.status !== null && Boolean(daemon.status.lan_ip)
        width: parent.width
        textFormat: Text.PlainText
        text: (daemon && daemon.status && daemon.status.lan_ip)
          ? ("http://" + daemon.status.lan_ip + ":" + root.normalizedPortDisplay(directPortField.text))
          : ""
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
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
    }

    Column {
      width: parent.width
      spacing: Style.space(6)

      PanelSectionHeader {
        width: parent.width
        text: root.t("settings.sectionRelay")
        foreground: root.foreground
        fontFamily: root.fontFamily
      }

      RowLayout {
        width: parent.width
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
          onToggled: {
            var next = !root.relayEnabled
            root.relayEnabled = next
            if (!next && daemon && !daemon.busy) {
              daemon.updateConfig({ relay_url: "" })
            }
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
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }

      TextField {
        id: relayUrlField
        visible: root.relayEnabled
        width: parent.width
        placeholderText: "http://192.168.1.10:47891"
        foreground: root.foreground
        accent: root.accent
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
      }

      RowLayout {
        visible: root.relayEnabled
        width: parent.width
        spacing: Style.space(6)

        Rectangle {
          width: Style.space(7)
          height: Style.space(7)
          radius: width / 2
          color: (daemon && daemon.status && daemon.status.connected) ? root.accent : root.dim
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: (daemon && daemon.status && daemon.status.connected)
            ? root.t("settings.relayConnected")
            : root.t("settings.relayDisconnected")
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
      }
    }

    Button {
      width: parent.width
      text: root.t("settings.saveApply")
      bordered: true
      selected: true
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      opacity: (daemon && !daemon.busy) ? 1.0 : 0.45
      onClicked: {
        if (!daemon || daemon.busy) return
        var patch = {
          listen_addr: root.normalizeListenAddr(directPortField.text),
          relay_url: root.relayEnabled ? relayUrlField.text.trim() : ""
        }
        if (root.relayEnabled && relayTokenField.text.length > 0) {
          patch.relay_token = relayTokenField.text
        }
        daemon.updateConfig(patch, function(ok) {
          if (ok) root.syncFromStatus()
        })
      }
    }
  }
}
