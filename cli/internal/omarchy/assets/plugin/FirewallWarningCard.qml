import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Warning card shown when UFW is enabled on Linux and the active LAN Direct TCP port is not allowed.
BorderSurface {
  id: root

  property var daemon: null
  property var strings: null
  property bool dismissible: false
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  property bool copied: false

  implicitHeight: fwCol.implicitHeight + Style.space(16)
  color: Qt.rgba(root.urgent.r, root.urgent.g, root.urgent.b, 0.10)
  borderSpec: Border.controlSpec("normal", root.urgent, root.urgent)
  radius: Style.cornerRadius

  function t(key) {
    return strings ? strings.t(key) : key
  }

  Timer {
    id: copiedTimer
    interval: 1500
    repeat: false
    onTriggered: root.copied = false
  }

  Column {
    id: fwCol
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    anchors.margins: Style.space(8)
    spacing: Style.space(6)

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("firewall.title")
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        elide: Text.ElideRight
      }

      IconButton {
        visible: root.dismissible
        iconName: "x"
        iconSize: Style.space(12)
        foreground: root.dim
        accent: root.urgent
        horizontalPadding: Style.space(4)
        verticalPadding: Style.space(3)
        onClicked: if (daemon) daemon.dismissFirewallWarning()
      }
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: strings
        ? strings.t("firewall.body", "UFW is enabled and TCP port %1 is not allowed, so other devices on your LAN cannot reach this PC.").arg(daemon ? daemon.firewallBlockedPort : 47890)
        : ("UFW is enabled and TCP port " + (daemon ? daemon.firewallBlockedPort : 47890) + " is not allowed.")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: daemon ? daemon.firewallCommand : ""
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
      wrapMode: Text.WrapAnywhere
    }

    Text {
      visible: daemon !== null && daemon.firewallError !== ""
      width: parent.width
      textFormat: Text.PlainText
      text: daemon ? daemon.firewallError : ""
      color: root.urgent
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      Button {
        Layout.fillWidth: true
        text: (daemon && daemon.firewallBusy) ? root.t("firewall.allowing") : root.t("firewall.allowPort")
        bordered: true
        selected: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        opacity: (daemon && daemon.firewallBusy) ? 0.55 : 1.0
        onClicked: if (daemon) daemon.allowFirewallPort()
      }

      Button {
        Layout.fillWidth: true
        text: root.copied ? root.t("action.copied") : root.t("firewall.copyCommand")
        bordered: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        onClicked: {
          if (daemon && daemon.firewallCommand) {
            daemon.copyText(daemon.firewallCommand)
            root.copied = true
            copiedTimer.restart()
          }
        }
      }
    }
  }
}
