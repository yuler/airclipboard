import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import "Helpers.js" as Helpers

// Flat list of connected peer devices matching 01-bar-panel.js (zero nested cards).
Column {
  id: root

  property var daemon: null
  property var strings: null
  property var peers: []
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  spacing: Style.space(2)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  RowLayout {
    width: parent.width
    spacing: Style.space(6)

    Text {
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: root.t("section.devices").toUpperCase()
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
      font.bold: true
      font.letterSpacing: 0.8
    }

    Text {
      textFormat: Text.PlainText
      text: strings
        ? strings.t("main.onlineCount", "%1 online").arg(root.peers.length)
        : (root.peers.length + " online")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
      opacity: 0.75
    }
  }

  Repeater {
    model: Math.min(root.peers.length, 4)

    RowLayout {
      required property int index
      readonly property var peer: root.peers[index]
      width: parent.width
      spacing: Style.space(8)
      height: Style.space(24)

      SvgIcon {
        Layout.leftMargin: Style.space(6)
        name: "smartphone"
        size: Style.space(12)
        color: root.accent
      }

      Text {
        textFormat: Text.PlainText
        text: peer ? String(peer.name || root.t("main.deviceFallback")) : ""
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        elide: Text.ElideRight
        Layout.maximumWidth: Style.space(145)
      }

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: peer ? Helpers.routeLabel(peer.route, strings || { t: function(k) { return k } }) : ""
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
        elide: Text.ElideRight
      }

      Text {
        Layout.rightMargin: Style.space(6)
        textFormat: Text.PlainText
        text: (peer && daemon) ? Helpers.formatCompactRelative(peer.last_seen_unix, daemon.nowSec) : ""
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
        opacity: 0.75
      }
    }
  }
}
