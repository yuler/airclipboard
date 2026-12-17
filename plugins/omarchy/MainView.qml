import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers

// Flat, zero-nested-card bar panel body matching prototypes/04-omarchy-redesign/screens/01-bar-panel.js.
Column {
  id: root

  property var daemon: null
  property var strings: null
  property bool showHints: false
  property bool dimmed: false
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  property string copiedItemId: ""

  signal openPair()
  signal openGuest()
  signal openSettings(string tab)
  signal openOverlay()
  signal toggleHints()

  spacing: Style.space(6)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  function flashCopied(id) {
    copiedItemId = String(id || "")
    copiedTimer.restart()
  }

  Timer {
    id: copiedTimer
    interval: 1200
    repeat: false
    onTriggered: root.copiedItemId = ""
  }

  readonly property var peers: daemon ? daemon.connectedPeers : []
  readonly property var allItems: (daemon && Array.isArray(daemon.recent)) ? daemon.recent : []
  readonly property var topItems: allItems.slice(0, 3)

  // ---------- Flat inline alerts (only rendered when active) ----------
  RowLayout {
    visible: !root.dimmed && daemon !== null && daemon.hasDirectError
    width: parent.width
    spacing: Style.space(6)

    Rectangle {
      width: 2
      Layout.fillHeight: true
      color: root.urgent
    }

    Column {
      Layout.fillWidth: true
      spacing: Style.space(2)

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
        font.pixelSize: Math.max(10, Style.font.caption - 1)
        wrapMode: Text.WordWrap
      }
    }

    Button {
      text: root.t("settings.title")
      bordered: true
      foreground: root.urgent
      accent: root.urgent
      fontFamily: root.fontFamily
      fontSize: Math.max(10, Style.font.caption - 1)
      horizontalPadding: Style.space(6)
      verticalPadding: Style.space(3)
      onClicked: root.openSettings("network")
    }
  }

  FirewallWarningCard {
    visible: !root.dimmed && daemon !== null && !daemon.hasDirectError && daemon.firewallBlockedPort > 0 && !daemon.firewallDismissed
    width: parent.width
    daemon: root.daemon
    strings: root.strings
    dismissible: true
    foreground: root.foreground
    accent: root.accent
    urgent: root.urgent
    dim: root.dim
    fontFamily: root.fontFamily
  }

  RowLayout {
    visible: !root.dimmed && daemon !== null && daemon.latestSkipWarning !== null
    width: parent.width
    spacing: Style.space(6)

    Rectangle {
      width: 2
      Layout.fillHeight: true
      color: root.accent
    }

    Text {
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: {
        var w = daemon ? daemon.latestSkipWarning : null
        if (!w) return ""
        var reason = String(w.reason || "unknown")
        return root.t("warning.skippedTitle") + ": " + reason
      }
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
      elide: Text.ElideRight
    }

    IconButton {
      iconName: "x"
      iconSize: Style.space(11)
      foreground: root.dim
      accent: root.accent
      horizontalPadding: Style.space(4)
      verticalPadding: Style.space(2)
      onClicked: if (daemon) daemon.dismissSkipWarning()
    }
  }

  // ---------- Primary row: Broadcast Clipboard ----------
  Item {
    width: parent.width
    implicitHeight: broadcastInner.implicitHeight + Style.space(12)
    opacity: root.dimmed ? 0.45 : 1.0

    Rectangle {
      anchors.fill: parent
      radius: Math.min(2, Style.cornerRadius)
      color: broadcastMouse.containsMouse
        ? root.alpha(root.foreground, 0.10)
        : root.alpha(root.foreground, 0.05)
    }

    RowLayout {
      id: broadcastInner
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(8)

      SvgIcon {
        name: "send"
        size: Style.space(12)
        color: root.dimmed ? root.dim : root.accent
      }

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: (daemon && daemon.broadcastNotice !== "")
          ? daemon.broadcastNotice
          : root.t("main.broadcastTitle")
        color: (daemon && daemon.broadcastNotice !== "") ? root.accent : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
        elide: Text.ElideRight
      }

      Text {
        textFormat: Text.PlainText
        text: (daemon && daemon.autoBroadcast) ? root.t("main.modeAuto") : root.t("main.modeManual")
        color: (daemon && daemon.autoBroadcast) ? root.accent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
        font.bold: true
      }
    }

    HotkeyBadge {
      label: "b"
      shown: root.showHints && !root.dimmed
      mode: "row"
      accent: root.accent
      fontFamily: root.fontFamily
    }

    MouseArea {
      id: broadcastMouse
      anchors.fill: parent
      enabled: !root.dimmed
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: if (daemon && !daemon.busy) daemon.broadcast()
    }
  }

  Text {
    visible: !root.dimmed && daemon !== null && daemon.actionError !== ""
    width: parent.width
    textFormat: Text.PlainText
    text: daemon ? daemon.actionError : ""
    color: root.urgent
    font.family: root.fontFamily
    font.pixelSize: Math.max(10, Style.font.caption - 1)
    wrapMode: Text.WordWrap
  }

  // ---------- Connected devices (flat, hidden when group switcher expanded) ----------
  ConnectedDevicesCard {
    visible: !root.dimmed && root.peers.length > 0
    width: parent.width
    daemon: root.daemon
    strings: root.strings
    peers: root.peers
    foreground: root.foreground
    accent: root.accent
    dim: root.dim
    fontFamily: root.fontFamily
  }

  // ---------- Recent (top 3 flat rows, hidden when group switcher expanded) ----------
  Column {
    visible: !root.dimmed
    width: parent.width
    spacing: Style.space(2)

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("section.recent").toUpperCase()
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
        font.bold: true
        font.letterSpacing: 0.8
      }

      Text {
        textFormat: Text.PlainText
        text: strings
          ? strings.t("main.itemsCount", "%1 items").arg(root.allItems.length)
          : (root.allItems.length + " items")
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
      }
    }

    Text {
      visible: root.topItems.length === 0
      width: parent.width
      topPadding: Style.space(4)
      bottomPadding: Style.space(4)
      textFormat: Text.PlainText
      text: root.t("main.emptyTitle")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Repeater {
      model: root.topItems

      Item {
        id: recentRow
        required property var modelData
        required property int index
        readonly property bool isSent: String(modelData.direction || "") === "sent"
        readonly property bool isImage: Helpers.isImageItem(modelData)
        readonly property string imageUrl: Helpers.itemImageUrl(modelData)
        readonly property bool justCopied: root.copiedItemId !== "" && root.copiedItemId === String(modelData.id || "")

        width: parent.width
        implicitHeight: Math.max(recentRowLayout.implicitHeight + Style.space(10), recentRow.isImage ? Style.space(28) : 0)

        Rectangle {
          anchors.fill: parent
          radius: Math.min(2, Style.cornerRadius)
          color: recentMouse.containsMouse
            ? root.alpha(root.foreground, 0.08)
            : (recentRow.justCopied ? root.alpha(root.accent, 0.14) : "transparent")
        }

        RowLayout {
          id: recentRowLayout
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(6)
          anchors.rightMargin: Style.space(6)
          spacing: Style.space(8)

          SvgIcon {
            name: recentRow.isSent ? "arrow-up" : "arrow-down-left"
            size: Style.space(11)
            color: recentRow.isSent ? root.dim : root.accent
          }

          Rectangle {
            visible: recentRow.isImage
            Layout.preferredWidth: Style.space(20)
            Layout.preferredHeight: Style.space(20)
            radius: Math.min(2, Style.cornerRadius)
            color: root.alpha(root.foreground, 0.08)
            border.width: 1
            border.color: root.alpha(root.foreground, 0.14)
            clip: true

            Image {
              id: recentThumb
              anchors.fill: parent
              source: recentRow.imageUrl
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              cache: false
              smooth: true
              sourceSize.width: 48
              sourceSize.height: 48
              visible: status === Image.Ready
            }

            SvgIcon {
              anchors.centerIn: parent
              visible: recentThumb.status !== Image.Ready
              name: "image"
              size: Style.space(11)
              color: root.dim
            }
          }

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: recentRow.justCopied
              ? root.t("action.copied")
              : Helpers.itemSummaryLabel(modelData, 90, strings)
            color: recentRow.justCopied ? root.accent : root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          Text {
            textFormat: Text.PlainText
            text: daemon ? Helpers.formatCompactRelative(modelData.ts, daemon.nowSec) : ""
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Math.max(10, Style.font.caption - 1)
            opacity: 0.75
          }
        }

        HotkeyBadge {
          label: String(recentRow.index + 1)
          shown: root.showHints
          mode: "row"
          accent: root.accent
          fontFamily: root.fontFamily
        }

        MouseArea {
          id: recentMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            if (daemon && modelData.id) {
              daemon.writeRecent(modelData.id)
              root.flashCopied(modelData.id)
            }
          }
        }
      }
    }
  }

  // ---------- Shared History overlay trigger row ----------
  Item {
    width: parent.width
    implicitHeight: historyRowLayout.implicitHeight + Style.space(12)
    opacity: root.dimmed ? 0.45 : 1.0

    Rectangle {
      anchors.fill: parent
      radius: Math.min(2, Style.cornerRadius)
      color: root.dimmed
        ? "transparent"
        : (historyMouse.containsMouse ? root.alpha(root.accent, 0.22) : root.alpha(root.accent, 0.13))
    }

    RowLayout {
      id: historyRowLayout
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(8)

      SvgIcon {
        name: "history"
        size: Style.space(12)
        color: root.dimmed ? root.dim : root.accent
      }

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("section.sharedHistory")
        color: root.dimmed ? root.dim : root.accent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      SvgIcon {
        visible: !root.dimmed
        name: "arrow-up-right"
        size: Style.space(11)
        color: root.accent
      }
    }

    HotkeyBadge {
      label: "h"
      shown: root.showHints && !root.dimmed
      mode: "row"
      accent: root.accent
      fontFamily: root.fontFamily
    }

    MouseArea {
      id: historyMouse
      anchors.fill: parent
      enabled: !root.dimmed
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.openOverlay()
    }
  }

  PanelSeparator {
    width: parent.width
    foreground: root.foreground
  }

  // ---------- Flat footer: Invite QR, Guest, ? toggle ----------
  RowLayout {
    width: parent.width
    spacing: Style.space(8)

    Item {
      implicitWidth: qrBtnRow.implicitWidth + Style.space(12)
      implicitHeight: qrBtnRow.implicitHeight + Style.space(8)

      Rectangle {
        anchors.fill: parent
        radius: Math.min(2, Style.cornerRadius)
        color: qrMouse.containsMouse ? root.alpha(root.foreground, 0.08) : "transparent"
      }

      Row {
        id: qrBtnRow
        anchors.centerIn: parent
        spacing: Style.space(6)

        SvgIcon {
          anchors.verticalCenter: parent.verticalCenter
          name: "qr-code"
          size: Style.space(12)
          color: qrMouse.containsMouse ? root.foreground : root.dim
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.t("action.inviteQr")
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }

      HotkeyBadge {
        label: "q"
        shown: root.showHints && !root.dimmed
        mode: "corner"
        accent: root.accent
        fontFamily: root.fontFamily
      }

      MouseArea {
        id: qrMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.openPair()
      }
    }

    Item {
      implicitWidth: guestBtnRow.implicitWidth + Style.space(12)
      implicitHeight: guestBtnRow.implicitHeight + Style.space(8)

      Rectangle {
        anchors.fill: parent
        radius: Math.min(2, Style.cornerRadius)
        color: (daemon && daemon.guestActive)
          ? root.alpha(root.accent, 0.14)
          : (guestMouse.containsMouse ? root.alpha(root.foreground, 0.08) : "transparent")
      }

      Row {
        id: guestBtnRow
        anchors.centerIn: parent
        spacing: Style.space(6)

        SvgIcon {
          anchors.verticalCenter: parent.verticalCenter
          name: "link"
          size: Style.space(12)
          color: (daemon && daemon.guestActive) ? root.accent : (guestMouse.containsMouse ? root.foreground : root.dim)
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: (daemon && daemon.guestActive) ? root.t("action.guestActive") : root.t("action.guest")
          color: (daemon && daemon.guestActive) ? root.accent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }
      }

      HotkeyBadge {
        label: "x"
        shown: root.showHints && !root.dimmed
        mode: "corner"
        accent: root.accent
        fontFamily: root.fontFamily
      }

      MouseArea {
        id: guestMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.openGuest()
      }
    }

    Item { Layout.fillWidth: true }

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
    shown: root.showHints && !root.dimmed
    foreground: root.foreground
    accent: root.accent
    dim: root.dim
    fontFamily: root.fontFamily
    hideLabel: root.t("hint.hide")
    leftItems: [
      { key: "Tab", text: root.t("hint.nextPanel") },
      { key: "Esc", text: root.t("hint.close") }
    ]
  }
}
