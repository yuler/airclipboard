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

  property string selectedMode: "write-only"
  property bool copied: false

  signal backRequested()

  spacing: Style.space(10)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  readonly property var activeSession: {
    if (!daemon || !Array.isArray(daemon.guests) || daemon.guests.length === 0) return null
    for (var i = 0; i < daemon.guests.length; i++) {
      if (daemon.guests[i].mode === root.selectedMode) return daemon.guests[i]
    }
    return daemon.guests[0]
  }

  readonly property int remainingSec: {
    if (!activeSession || !daemon) return 0
    return Math.max(0, Math.floor((activeSession.expires_at || 0) - daemon.nowSec))
  }

  readonly property bool sessionExpired: activeSession !== null && remainingSec <= 0

  onVisibleChanged: {
    if (visible && activeSession && activeSession.mode) {
      selectedMode = activeSession.mode
    }
    if (!visible) copied = false
  }

  onSessionExpiredChanged: {
    if (sessionExpired && daemon) {
      daemon.refreshGuests()
    }
  }

  Timer {
    id: copiedTimer
    interval: 1500
    repeat: false
    onTriggered: root.copied = false
  }

  // Header row
  RowLayout {
    width: parent.width
    spacing: Style.space(8)

    Text {
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: root.t("guest.title")
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
    }

    IconButton {
      iconName: "arrow-left"
      iconSize: Style.space(12)
      text: root.t("action.back")
      foreground: root.dim
      accent: root.accent
      fontFamily: root.fontFamily
      fontSize: Style.font.caption
      horizontalPadding: Style.space(6)
      verticalPadding: Style.space(3)
      onClicked: root.backRequested()
    }
  }

  // Mode selector (Write-Only / Read-Once)
  ButtonGroup {
    width: parent.width
    foreground: root.foreground
    accent: root.accent
    fontFamily: root.fontFamily
    fontSize: Style.font.caption
    focusable: false
    value: root.activeSession ? root.activeSession.mode : root.selectedMode
    options: [
      { value: "write-only", label: root.t("guest.writeOnly") },
      { value: "read-once", label: root.t("guest.readOnce") }
    ]
    onChanged: function(v) {
      if (!root.activeSession) {
        root.selectedMode = v
      }
    }
  }

  // Active guest session
  Column {
    visible: root.activeSession !== null
    width: parent.width
    spacing: Style.space(8)

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: (root.activeSession && root.activeSession.mode === "read-once")
          ? root.t("guest.readOnce")
          : root.t("guest.writeOnly")
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      BorderSurface {
        implicitWidth: countdownText.implicitWidth + Style.space(12)
        implicitHeight: countdownText.implicitHeight + Style.space(4)
        color: root.alpha(root.sessionExpired ? root.urgent : root.accent, 0.16)
        borderSpec: Border.controlSpec("normal", root.sessionExpired ? root.urgent : root.accent, root.accent)
        radius: Style.cornerRadius

        Text {
          id: countdownText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.sessionExpired
            ? root.t("guest.expired")
            : (strings ? strings.t("guest.expiresIn", "Expires in %1").arg(Helpers.formatCountdown(root.remainingSec)) : Helpers.formatCountdown(root.remainingSec))
          color: root.sessionExpired ? root.urgent : root.accent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }
    }

    Item {
      width: parent.width
      height: guestQr.height

      QRCodeView {
        id: guestQr
        anchors.horizontalCenter: parent.horizontalCenter
        value: root.activeSession ? String(root.activeSession.guest_url || "") : ""
        qrSize: Style.space(184)
      }
    }

    BorderSurface {
      width: parent.width
      implicitHeight: guestUrlText.implicitHeight + Style.space(12)
      color: root.alpha(root.foreground, 0.05)
      borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
      radius: Style.cornerRadius

      Text {
        id: guestUrlText
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Style.space(6)
        textFormat: Text.PlainText
        text: root.activeSession ? String(root.activeSession.guest_url || "") : ""
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        maximumLineCount: 2
        wrapMode: Text.WrapAnywhere
        elide: Text.ElideMiddle
      }
    }

    Text {
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: (root.activeSession && root.activeSession.mode === "read-once")
        ? root.t("guest.readyReadOnce")
        : root.t("guest.listeningWriteOnly")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }

    RowLayout {
      width: parent.width
      spacing: Style.space(8)

      Button {
        Layout.fillWidth: true
        text: root.copied ? root.t("action.copied") : root.t("guest.copyLink")
        bordered: true
        selected: root.copied
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        onClicked: {
          if (daemon && root.activeSession && root.activeSession.guest_url) {
            daemon.copyText(root.activeSession.guest_url)
            root.copied = true
            copiedTimer.restart()
          }
        }
      }

      Button {
        Layout.fillWidth: true
        text: root.t("guest.close")
        bordered: true
        foreground: root.urgent
        accent: root.urgent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        onClicked: {
          if (daemon && root.activeSession && root.activeSession.channel_id) {
            daemon.closeGuest(root.activeSession.channel_id)
          }
        }
      }
    }
  }

  // Empty state: create new guest link
  Column {
    visible: root.activeSession === null
    width: parent.width
    spacing: Style.space(8)

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.selectedMode === "read-once"
        ? root.t("guest.emptyReadOnce")
        : root.t("guest.emptyWriteOnly")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }

    Button {
      width: parent.width
      text: root.t("guest.createLink")
      bordered: true
      selected: true
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      onClicked: if (daemon && !daemon.busy) daemon.createGuest(root.selectedMode)
    }
  }

  Text {
    visible: daemon !== null && daemon.guestError !== ""
    width: parent.width
    textFormat: Text.PlainText
    text: daemon ? daemon.guestError : ""
    color: root.urgent
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
  }
}
