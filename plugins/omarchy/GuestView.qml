import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers

// Flat Guest Share view matching prototypes/04-omarchy-redesign/screens/05-guest-share.js.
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

  property string selectedMode: "write-only"
  property bool copied: false

  readonly property int defaultTtlSec: 300

  signal backRequested()
  signal toggleHints()

  spacing: Style.space(8)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  // Match active session for the currently selected mode tab
  readonly property var activeSession: {
    if (!daemon || !Array.isArray(daemon.guests) || daemon.guests.length === 0) return null
    for (var i = 0; i < daemon.guests.length; i++) {
      if (daemon.guests[i] && daemon.guests[i].mode === root.selectedMode) return daemon.guests[i]
    }
    return null
  }

  readonly property int remainingSec: {
    if (!activeSession || !daemon) return 0
    return Math.max(0, Math.floor((activeSession.expires_at || 0) - daemon.nowSec))
  }

  readonly property real progressRatio: {
    if (!activeSession) return 0
    return Math.max(0, Math.min(1, remainingSec / root.defaultTtlSec))
  }

  readonly property bool sessionExpired: activeSession !== null && remainingSec <= 0

  function copyGuestUrl() {
    if (!daemon || !root.activeSession || !root.activeSession.guest_url) return
    daemon.copyText(root.activeSession.guest_url)
    root.copied = true
    copiedTimer.restart()
  }

  function endActiveSession() {
    if (!daemon || !root.activeSession || !root.activeSession.channel_id) return
    daemon.closeGuest(root.activeSession.channel_id)
  }

  function createSession() {
    if (!daemon || daemon.busy) return
    daemon.createGuest(root.selectedMode)
  }

  function handleKey(event) {
    var text = String(event.text || "")
    if (text === "1") { root.selectedMode = "write-only"; return true }
    if (text === "2") { root.selectedMode = "read-once"; return true }
    if (root.activeSession) {
      if (text === "c") { root.copyGuestUrl(); return true }
      if (text === "x") { root.endActiveSession(); return true }
    } else {
      if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        root.createSession()
        return true
      }
    }
    return false
  }

  onVisibleChanged: {
    if (visible && daemon && Array.isArray(daemon.guests) && daemon.guests.length > 0 && !root.activeSession) {
      if (daemon.guests[0] && daemon.guests[0].mode) root.selectedMode = daemon.guests[0].mode
    }
    if (!visible) copied = false
  }

  onSessionExpiredChanged: {
    if (sessionExpired && daemon) daemon.refreshGuests()
  }

  Timer {
    id: copiedTimer
    interval: 1500
    repeat: false
    onTriggered: root.copied = false
  }

  // ---------- Single-row flat header ----------
  RowLayout {
    width: parent.width
    spacing: Style.space(6)

    Item {
      implicitWidth: backRow.implicitWidth + Style.space(6)
      implicitHeight: Style.space(24)

      Rectangle {
        anchors.fill: parent
        radius: Math.min(2, Style.cornerRadius)
        color: backMouse.containsMouse ? root.alpha(root.foreground, 0.08) : "transparent"
      }

      Row {
        id: backRow
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: Style.space(2)
        spacing: Style.space(6)

        SvgIcon {
          anchors.verticalCenter: parent.verticalCenter
          name: "arrow-left"
          size: Style.space(12)
          color: backMouse.containsMouse ? root.foreground : root.dim
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.t("guest.title")
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
        }
      }

      HotkeyBadge {
        label: "Esc"
        shown: root.showHints
        mode: "corner"
        accent: root.accent
        fontFamily: root.fontFamily
      }

      MouseArea {
        id: backMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.backRequested()
      }
    }

    Item { Layout.fillWidth: true }

    Text {
      visible: root.activeSession !== null
      textFormat: Text.PlainText
      text: root.sessionExpired
        ? root.t("guest.expired")
        : (Helpers.formatCountdown(root.remainingSec) + " / 05:00")
      color: root.sessionExpired ? root.urgent : root.accent
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
      font.bold: true
    }
  }

  // ---------- Flat underlined mode tabs ----------
  FlatTabBar {
    width: parent.width
    currentValue: root.selectedMode
    showHints: root.showHints
    foreground: root.foreground
    accent: root.accent
    dim: root.dim
    fontFamily: root.fontFamily
    tabs: [
      { value: "write-only", label: root.t("guest.writeOnly"), hotkey: "1" },
      { value: "read-once", label: root.t("guest.readOnce"), hotkey: "2" }
    ]
    onTabSelected: function(v) { root.selectedMode = v }
  }

  // ---------- Countdown progress bar (when session active) ----------
  Rectangle {
    visible: root.activeSession !== null
    width: parent.width
    height: 4
    radius: 1
    color: root.alpha(root.foreground, 0.12)
    clip: true

    Rectangle {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: Math.round(parent.width * root.progressRatio)
      color: root.sessionExpired ? root.urgent : root.accent
    }
  }

  // ---------- Active guest session ----------
  Column {
    visible: root.activeSession !== null
    width: parent.width
    spacing: Style.space(8)

    Item {
      width: parent.width
      height: guestQr.height + Style.space(2)

      QRCodeView {
        id: guestQr
        anchors.centerIn: parent
        value: root.activeSession ? String(root.activeSession.guest_url || "") : ""
        qrSize: Style.space(172)
      }
    }

    Text {
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: (root.activeSession && root.activeSession.mode === "read-once")
        ? root.t("guest.readyReadOnce")
        : (strings
          ? strings.t("guest.activeWriteOnlyDesc", "Guest can push text to %1 without seeing history").arg(daemon ? daemon.activeGroupName : "Personal")
          : "Guest can push text without seeing history")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
      wrapMode: Text.WordWrap
    }

    // Hoverable single-line URL row + Copy [c]
    Item {
      width: parent.width
      implicitHeight: guestUrlRow.implicitHeight + Style.space(12)

      Rectangle {
        anchors.fill: parent
        radius: Math.min(2, Style.cornerRadius)
        color: urlMouse.containsMouse
          ? root.alpha(root.foreground, 0.10)
          : root.alpha(root.foreground, 0.05)
      }

      RowLayout {
        id: guestUrlRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        spacing: Style.space(8)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: root.activeSession ? String(root.activeSession.guest_url || "") : ""
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Math.max(10, Style.font.caption - 1)
          elide: Text.ElideRight
        }

        Row {
          spacing: Style.space(4)

          SvgIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: "copy"
            size: Style.space(11)
            color: root.accent
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.copied ? root.t("action.copied") : root.t("action.copy")
            color: root.accent
            font.family: root.fontFamily
            font.pixelSize: Math.max(10, Style.font.caption - 1)
            font.bold: true
          }
        }
      }

      HotkeyBadge {
        label: "c"
        shown: root.showHints
        mode: "row"
        accent: root.accent
        fontFamily: root.fontFamily
      }

      MouseArea {
        id: urlMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.copyGuestUrl()
      }
    }

    PanelSeparator {
      width: parent.width
      foreground: root.foreground
    }

    RowLayout {
      width: parent.width
      spacing: Style.space(8)

      Item {
        implicitWidth: endRow.implicitWidth + Style.space(8)
        implicitHeight: endRow.implicitHeight + Style.space(6)

        Row {
          id: endRow
          anchors.centerIn: parent
          spacing: Style.space(4)

          SvgIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: "x"
            size: Style.space(11)
            color: root.urgent
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.t("guest.endSession")
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Math.max(10, Style.font.caption - 1)
            font.bold: true
          }
        }

        HotkeyBadge {
          label: "x"
          shown: root.showHints
          mode: "corner"
          accent: root.accent
          fontFamily: root.fontFamily
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.endActiveSession()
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
  }

  // ---------- Empty state: manual create button ----------
  Column {
    visible: root.activeSession === null
    width: parent.width
    spacing: Style.space(10)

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

    Item {
      width: parent.width
      implicitHeight: createBtn.implicitHeight

      Button {
        id: createBtn
        width: parent.width
        text: root.t("guest.createLink")
        bordered: true
        selected: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        onClicked: root.createSession()
      }

      HotkeyBadge {
        label: "↵"
        shown: root.showHints
        mode: "corner"
        accent: root.accent
        fontFamily: root.fontFamily
      }
    }

    PanelSeparator {
      width: parent.width
      foreground: root.foreground
    }

    RowLayout {
      width: parent.width

      Item { Layout.fillWidth: true }

      HelpTrigger {
        active: root.showHints
        foreground: root.foreground
        accent: root.accent
        dim: root.dim
        onToggled: root.toggleHints()
      }
    }
  }

  Text {
    visible: daemon !== null && daemon.guestError !== ""
    width: parent.width
    textFormat: Text.PlainText
    text: daemon ? daemon.guestError : ""
    color: root.urgent
    font.family: root.fontFamily
    font.pixelSize: Math.max(10, Style.font.caption - 1)
    wrapMode: Text.WordWrap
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
      { key: "Tab", text: root.t("hint.nextPanel") }
    ]
  }
}
