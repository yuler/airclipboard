import QtQuick
import QtQuick.Controls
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

  property bool confirmingClear: false

  signal openPair()
  signal openGuest()
  signal openSettings(string tab)

  spacing: Style.space(10)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  readonly property var peers: daemon ? daemon.connectedPeers : []
  readonly property var items: (daemon && Array.isArray(daemon.recent)) ? daemon.recent : []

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
      spacing: Style.space(6)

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

      Button {
        text: root.t("error.changePortInSettings")
        bordered: true
        foreground: root.urgent
        accent: root.urgent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        onClicked: root.openSettings("network")
      }
    }
  }

  // ---------- UFW firewall warning card (see FirewallWarningCard.qml) ----------
  FirewallWarningCard {
    visible: daemon !== null && !daemon.hasDirectError && daemon.firewallBlockedPort > 0 && !daemon.firewallDismissed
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

      IconButton {
        iconName: "x"
        iconSize: Style.space(12)
        foreground: root.foreground
        accent: root.accent
        horizontalPadding: Style.space(5)
        verticalPadding: Style.space(4)
        onClicked: if (daemon) daemon.dismissSkipWarning()
      }
    }
  }

  // ---------- Primary action: Broadcast Clipboard (macOS-aligned) ----------
  BorderSurface {
    id: broadcastCard
    width: parent.width
    implicitHeight: broadcastRow.implicitHeight + Style.space(16)
    color: broadcastMouse.containsMouse ? root.alpha(root.accent, 0.22) : root.alpha(root.accent, 0.13)
    borderSpec: Border.controlSpec(broadcastMouse.containsMouse ? "focus" : "normal", root.accent, root.accent)
    radius: Style.cornerRadius

    RowLayout {
      id: broadcastRow
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(10)

      Rectangle {
        width: Style.space(26)
        height: Style.space(26)
        radius: Style.cornerRadius > 0 ? width / 2 : 0
        color: root.alpha(root.accent, 0.22)

        SvgIcon {
          anchors.centerIn: parent
          name: "arrow-up-right"
          size: Style.space(14)
          color: root.accent
        }
      }

      Column {
        Layout.fillWidth: true
        spacing: Style.space(2)

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.t("main.broadcastTitle")
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: (daemon && daemon.broadcastNotice !== "")
            ? daemon.broadcastNotice
            : (strings
              ? strings.t("main.broadcastSubtitle", "Send current clipboard to %1").arg(daemon ? daemon.activeGroupName : "Default")
              : ("Send current clipboard to " + (daemon ? daemon.activeGroupName : "Default")))
          color: (daemon && daemon.broadcastNotice !== "") ? root.accent : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      Rectangle {
        implicitWidth: modeBadgeText.implicitWidth + Style.space(10)
        implicitHeight: Style.space(19)
        radius: Style.cornerRadius > 0 ? implicitHeight / 2 : 0
        color: root.alpha((daemon && daemon.autoBroadcast) ? root.accent : root.foreground, 0.16)

        Text {
          id: modeBadgeText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: (daemon && daemon.autoBroadcast) ? root.t("main.modeAuto") : root.t("main.modeManual")
          color: (daemon && daemon.autoBroadcast) ? root.accent : root.dim
          font.family: root.fontFamily
          font.pixelSize: Math.max(10, Style.font.caption - 1)
          font.bold: true
        }
      }
    }

    MouseArea {
      id: broadcastMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: if (daemon && !daemon.busy) daemon.broadcast()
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

  // ---------- Connected devices (see ConnectedDevicesCard.qml) ----------
  ConnectedDevicesCard {
    width: parent.width
    daemon: root.daemon
    strings: root.strings
    peers: root.peers
    foreground: root.foreground
    accent: root.accent
    dim: root.dim
    fontFamily: root.fontFamily
  }

  // ---------- Shared History (macOS-aligned) ----------
  Column {
    width: parent.width
    spacing: Style.space(6)

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      PanelSectionHeader {
        text: root.t("section.sharedHistory")
        foreground: root.foreground
        fontFamily: root.fontFamily
      }

      Text {
        visible: root.peers.length > 0
        textFormat: Text.PlainText
        text: strings
          ? strings.t("main.devicesCount", "· %1 devices").arg(root.peers.length + 1)
          : ("· " + (root.peers.length + 1) + " devices")
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      Item { Layout.fillWidth: true }

      Button {
        visible: root.items.length > 0 && !root.confirmingClear
        text: root.t("action.clearAll")
        foreground: root.urgent
        accent: root.urgent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(2)
        onClicked: root.confirmingClear = true
      }
    }

    // Inline confirmation bar for Clear All
    BorderSurface {
      visible: root.confirmingClear && root.items.length > 0
      width: parent.width
      implicitHeight: clearConfirmCol.implicitHeight + Style.space(14)
      color: root.alpha(root.urgent, 0.10)
      borderSpec: Border.controlSpec("normal", root.urgent, root.urgent)
      radius: Style.cornerRadius

      Column {
        id: clearConfirmCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Style.space(7)
        spacing: Style.space(6)

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.t("main.clearConfirmBody")
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          Button {
            Layout.fillWidth: true
            text: root.t("action.cancel")
            bordered: true
            foreground: root.foreground
            accent: root.accent
            fontFamily: root.fontFamily
            fontSize: Style.font.caption
            onClicked: root.confirmingClear = false
          }

          Button {
            Layout.fillWidth: true
            text: root.t("main.clearConfirmAction")
            bordered: true
            foreground: root.urgent
            accent: root.urgent
            fontFamily: root.fontFamily
            fontSize: Style.font.caption
            onClicked: {
              root.confirmingClear = false
              if (daemon) daemon.clearHistory()
            }
          }
        }
      }
    }

    // Empty state
    BorderSurface {
      visible: root.items.length === 0
      width: parent.width
      implicitHeight: emptyCol.implicitHeight + Style.space(24)
      color: root.alpha(root.foreground, 0.04)
      borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
      radius: Style.cornerRadius

      Column {
        id: emptyCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Style.space(10)
        spacing: Style.space(4)

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: root.t("main.emptyTitle")
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }

        Text {
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: root.t("main.emptyHint")
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
          opacity: 0.8
        }
      }
    }

    // Scrollable history list
    Flickable {
      visible: root.items.length > 0
      width: parent.width
      height: Math.min(historyListCol.implicitHeight, Style.space(240))
      contentWidth: width
      contentHeight: historyListCol.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

      Column {
        id: historyListCol
        width: parent.width
        spacing: Style.space(5)

        Repeater {
          model: root.items

          BorderSurface {
            id: recentRow
            required property var modelData
            readonly property bool isSent: String(modelData.direction || "") === "sent"
            width: historyListCol.width
            implicitHeight: recentInner.implicitHeight + Style.space(12)
            color: recentMouse.containsMouse
              ? Style.hoverFillFor(root.foreground, root.accent)
              : root.alpha(root.foreground, 0.05)
            borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
            radius: Style.cornerRadius

            RowLayout {
              id: recentInner
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(6)
              spacing: Style.space(6)

              Column {
                Layout.fillWidth: true
                spacing: Style.space(3)

                Text {
                  width: parent.width
                  textFormat: Text.PlainText
                  text: Helpers.singleLinePreview(modelData.text, 100)
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  elide: Text.ElideRight
                }

                RowLayout {
                  width: parent.width
                  spacing: Style.space(5)

                  Rectangle {
                    implicitWidth: senderLbl.implicitWidth + Style.space(8)
                    implicitHeight: senderLbl.implicitHeight + Style.space(3)
                    radius: Style.cornerRadius > 0 ? implicitHeight / 2 : 0
                    color: root.alpha(recentRow.isSent ? root.dim : root.accent, 0.18)

                    Text {
                      id: senderLbl
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: String(modelData.sender || "") || root.t("main.deviceFallback")
                      color: recentRow.isSent ? root.dim : root.accent
                      font.family: root.fontFamily
                      font.pixelSize: Math.max(10, Style.font.caption - 1)
                      font.bold: true
                    }
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: "·"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: daemon
                      ? Helpers.formatRelativeSeconds(modelData.ts, daemon.nowSec, strings || { t: function(k) { return k } })
                      : ""
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    elide: Text.ElideRight
                  }
                }
              }

              IconButton {
                iconName: "x"
                iconSize: Style.space(12)
                foreground: root.dim
                accent: root.urgent
                horizontalPadding: Style.space(5)
                verticalPadding: Style.space(4)
                z: 2
                onClicked: if (daemon && modelData.id) daemon.deleteRecent(modelData.id)
              }
            }

            MouseArea {
              id: recentMouse
              anchors.fill: parent
              anchors.rightMargin: Style.space(28)
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: if (daemon && modelData.id) daemon.writeRecent(modelData.id)
            }
          }
        }
      }
    }
  }

  PanelSeparator {
    width: parent.width
    foreground: root.foreground
  }

  // ---------- Bottom actions: Invite QR & Guest ----------
  RowLayout {
    width: parent.width
    spacing: Style.space(8)

    IconButton {
      Layout.fillWidth: true
      iconName: "qrcode"
      iconSize: Style.space(13)
      text: root.t("action.inviteQr")
      bordered: true
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      onClicked: root.openPair()
    }

    IconButton {
      Layout.fillWidth: true
      iconName: "link"
      iconSize: Style.space(13)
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
