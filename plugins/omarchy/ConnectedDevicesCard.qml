import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers

// Compact list of connected peer devices shown in MainView.
Column {
  id: root

  property var daemon: null
  property var strings: null
  property var peers: []
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  visible: peers.length > 0
  spacing: Style.space(5)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  PanelSectionHeader {
    width: parent.width
    text: root.t("section.connectedDevices")
    foreground: root.foreground
    fontFamily: root.fontFamily
  }

  BorderSurface {
    width: parent.width
    implicitHeight: peersCol.implicitHeight + Style.space(12)
    color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.04)
    borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
    radius: Style.cornerRadius

    Column {
      id: peersCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.margins: Style.space(7)
      spacing: Style.space(5)

      Repeater {
        model: Math.min(root.peers.length, 4)

        RowLayout {
          required property int index
          readonly property var peer: root.peers[index]
          width: peersCol.width
          spacing: Style.space(6)

          Rectangle {
            width: Style.space(6)
            height: Style.space(6)
            radius: width / 2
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
            Layout.maximumWidth: Style.space(140)
          }

          Text {
            textFormat: Text.PlainText
            text: peer ? Helpers.routeLabel(peer.route, strings || { t: function(k) { return k } }) : ""
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
            Layout.fillWidth: true
          }

          Text {
            textFormat: Text.PlainText
            text: (peer && daemon) ? Helpers.formatRelativeSeconds(peer.last_seen_unix, daemon.nowSec, strings || { t: function(k) { return k } }) : ""
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }
    }
  }
}
