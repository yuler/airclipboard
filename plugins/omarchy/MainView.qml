import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers

Column {
  id: root

  property var daemon: null
  property var strings: null
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  signal openPair()
  signal openGuest()

  spacing: Style.space(12)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  readonly property var latestItem: (daemon && daemon.recent && daemon.recent.length > 0) ? daemon.recent[0] : null
  readonly property var peers: daemon ? daemon.connectedPeers : []

  // ---------- Direct port conflict card ----------
  BorderSurface {
    visible: daemon !== null && daemon.hasDirectError
    width: parent.width
    implicitHeight: portErrCol.implicitHeight + Style.space(16)
    color: root.alpha(root.urgent, 0.12)
    borderSpec: Border.controlSpec("normal", root.urgent, root.urgent)
    radius: Style.cornerRadius

    Column {
      id: portErrCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.margins: Style.space(8)
      spacing: Style.space(4)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.t("error.directPortTitle")
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: (daemon && daemon.status && daemon.status.direct_error) ? String(daemon.status.direct_error) : ""
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }
  }

  // ---------- Skip warning card ----------
  BorderSurface {
    visible: daemon !== null && daemon.latestSkipWarning !== null
    width: parent.width
    implicitHeight: skipRow.implicitHeight + Style.space(16)
    color: root.alpha(root.accent, 0.12)
    borderSpec: Border.controlSpec("normal", root.accent, root.accent)
    radius: Style.cornerRadius

    RowLayout {
      id: skipRow
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.margins: Style.space(8)
      spacing: Style.space(8)

      Column {
        Layout.fillWidth: true
        spacing: Style.space(2)

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.t("warning.skippedTitle")
          color: root.accent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: {
            var w = daemon ? daemon.latestSkipWarning : null
            if (!w) return ""
            var reason = String(w.reason || "unknown")
            if (w.size && w.size > 0) {
              return strings ? strings.t("warning.skippedWithSize", "%1 (%2 bytes)").arg(reason).arg(w.size) : (reason + " (" + w.size + " B)")
            }
            return reason
          }
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
      }

      Button {
        text: "×"
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(3)
        onClicked: if (daemon) daemon.dismissSkipWarning()
      }
    }
  }

  // ---------- Connected devices ----------
  Column {
    visible: root.peers.length > 0
    width: parent.width
    spacing: Style.space(6)

    PanelSectionHeader {
      width: parent.width
      text: root.t("section.connectedDevices")
      foreground: root.foreground
      fontFamily: root.fontFamily
    }

    BorderSurface {
      width: parent.width
      implicitHeight: peersCol.implicitHeight + Style.space(14)
      color: root.alpha(root.foreground, 0.04)
      borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
      radius: Style.cornerRadius

      Column {
        id: peersCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Style.space(8)
        spacing: Style.space(6)

        Repeater {
          model: Math.min(root.peers.length, 3)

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
              text: peer ? String(peer.name || "") : ""
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              elide: Text.ElideRight
              Layout.maximumWidth: Style.space(130)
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

  // ---------- Current clipboard + Push / Pull ----------
  Column {
    width: parent.width
    spacing: Style.space(6)

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      PanelSectionHeader {
        Layout.fillWidth: true
        text: root.latestItem
          ? (strings ? strings.t("section.currentFrom", "Current · from %1").arg(String(root.latestItem.sender || "")) : String(root.latestItem.sender || ""))
          : root.t("section.currentClipboard")
        foreground: root.foreground
        fontFamily: root.fontFamily
        elide: Text.ElideRight
      }

      Text {
        visible: root.latestItem !== null
        textFormat: Text.PlainText
        text: (root.latestItem && daemon)
          ? Helpers.formatRelativeSeconds(root.latestItem.ts, daemon.nowSec, strings || { t: function(k) { return k } })
          : ""
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    BorderSurface {
      width: parent.width
      implicitHeight: Math.max(Style.space(44), previewText.implicitHeight + Style.space(16))
      color: root.alpha(root.foreground, 0.05)
      borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
      radius: Style.cornerRadius

      Text {
        id: previewText
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Style.space(8)
        textFormat: Text.PlainText
        text: root.latestItem ? Helpers.truncateText(root.latestItem.text, 240) : root.t("main.nothingYet")
        color: root.latestItem ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        maximumLineCount: 3
        wrapMode: Text.WrapAnywhere
        elide: Text.ElideRight
      }
    }

    RowLayout {
      width: parent.width
      spacing: Style.space(8)

      Button {
        Layout.fillWidth: true
        text: "↑ " + root.t("action.push")
        bordered: true
        selected: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        onClicked: if (daemon) daemon.pushClipboard()
      }

      Button {
        Layout.fillWidth: true
        text: "↓ " + root.t("action.pull")
        bordered: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        onClicked: if (daemon) daemon.pullClipboard()
      }
    }

    Text {
      visible: daemon !== null && daemon.actionError !== ""
      width: parent.width
      textFormat: Text.PlainText
      text: daemon ? daemon.actionError : ""
      color: root.urgent
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }
  }

  // ---------- Recent payloads ----------
  Column {
    visible: daemon !== null && daemon.recent && daemon.recent.length > 0
    width: parent.width
    spacing: Style.space(4)

    PanelSectionHeader {
      width: parent.width
      text: root.t("section.recentPayloads")
      foreground: root.foreground
      fontFamily: root.fontFamily
    }

    Repeater {
      model: daemon && daemon.recent ? Math.min(daemon.recent.length, 6) : 0

      BorderSurface {
        id: recentRow
        required property int index
        readonly property var item: daemon.recent[index]
        width: parent.width
        implicitHeight: recentInner.implicitHeight + Style.space(10)
        color: recentMouse.containsMouse ? Style.hoverFillFor(root.foreground, root.accent) : "transparent"
        radius: Style.cornerRadius

        RowLayout {
          id: recentInner
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(8)
          anchors.rightMargin: Style.space(8)
          spacing: Style.space(8)

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: item ? Helpers.singleLinePreview(item.text, 80) : ""
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }

          Text {
            textFormat: Text.PlainText
            text: item ? String(item.sender || "") : ""
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        MouseArea {
          id: recentMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: if (daemon && item && item.id) daemon.writeRecent(item.id)
        }
      }
    }
  }

  PanelSeparator {
    width: parent.width
    foreground: root.foreground
  }

  // ---------- Bottom actions: Pair & Guest ----------
  RowLayout {
    width: parent.width
    spacing: Style.space(8)

    Button {
      Layout.fillWidth: true
      text: root.t("action.pair")
      bordered: true
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      onClicked: root.openPair()
    }

    Button {
      Layout.fillWidth: true
      text: (daemon && daemon.guestActive) ? root.t("action.guestActive") : root.t("action.guest")
      bordered: true
      active: daemon !== null && daemon.guestActive
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      onClicked: root.openGuest()
    }
  }
}
