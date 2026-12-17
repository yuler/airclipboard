import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers

// Flat Pair / Invite QR view matching prototypes/04-omarchy-redesign/screens/04-pair-qr.js.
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

  property bool copied: false
  property bool confirmingReset: false

  signal backRequested()
  signal toggleHints()

  spacing: Style.space(8)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  function copyUri() {
    if (!daemon || !daemon.pairingURI) return
    daemon.copyText(daemon.pairingURI)
    root.copied = true
    copiedTimer.restart()
  }

  function handleEscape() {
    if (root.confirmingReset) {
      root.confirmingReset = false
      return true
    }
    return false
  }

  function handleKey(event) {
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var text = String(event.text || "")

    if (root.confirmingReset) {
      if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        root.confirmingReset = false
        if (daemon) daemon.resetKey()
        return true
      }
      return false
    }

    if (text === "c") {
      root.copyUri()
      return true
    }
    if (shift && (event.key === Qt.Key_R || text === "R")) {
      if (daemon && daemon.pairingURI !== "") root.confirmingReset = true
      return true
    }
    return false
  }

  onVisibleChanged: {
    if (!visible) {
      confirmingReset = false
      copied = false
    }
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
          text: strings
            ? strings.t("pair.inviteTo", "Invite to %1").arg(daemon ? daemon.activeGroupName : "Personal")
            : ("Invite to " + (daemon ? daemon.activeGroupName : "Personal"))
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

    Row {
      spacing: Style.space(4)

      SvgIcon {
        anchors.verticalCenter: parent.verticalCenter
        name: "shield"
        size: Style.space(11)
        color: root.accent
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "AES-256-GCM"
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
      }
    }
  }

  PanelSeparator {
    width: parent.width
    foreground: root.foreground
  }

  // ---------- Loaded QR + masked URI row ----------
  Column {
    visible: daemon !== null && daemon.pairingURI !== ""
    width: parent.width
    spacing: Style.space(8)

    Item {
      width: parent.width
      height: qr.height + Style.space(4)

      QRCodeView {
        id: qr
        anchors.centerIn: parent
        value: daemon ? daemon.pairingURI : ""
        qrSize: Style.space(184)
      }
    }

    Column {
      width: parent.width
      spacing: Style.space(2)

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: root.t("pair.scanSubtitle")
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: root.t("pair.secretSubtitle")
        color: root.urgent
        opacity: 0.88
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
        wrapMode: Text.WordWrap
      }
    }

    // Hoverable single-line URI + Copy URI [c]
    Item {
      width: parent.width
      implicitHeight: uriRow.implicitHeight + Style.space(12)

      Rectangle {
        anchors.fill: parent
        radius: Math.min(2, Style.cornerRadius)
        color: uriMouse.containsMouse
          ? root.alpha(root.foreground, 0.10)
          : root.alpha(root.foreground, 0.05)
      }

      RowLayout {
        id: uriRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        spacing: Style.space(8)

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: daemon ? Helpers.maskPairingUri(daemon.pairingURI) : ""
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
            text: root.copied ? root.t("action.copied") : root.t("pair.copyUriShort")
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
        id: uriMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.copyUri()
      }
    }

    PanelSeparator {
      width: parent.width
      foreground: root.foreground
    }

    // Inline reset confirmation
    Column {
      visible: root.confirmingReset
      width: parent.width
      spacing: Style.space(6)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.t("pair.resetConfirmTitle") + " — " + root.t("pair.resetConfirmBody")
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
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
          onClicked: root.confirmingReset = false
        }

        Button {
          Layout.fillWidth: true
          text: root.t("pair.resetKey")
          bordered: true
          selected: true
          foreground: root.urgent
          accent: root.urgent
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          onClicked: {
            root.confirmingReset = false
            if (daemon) daemon.resetKey()
          }
        }
      }
    }

    // Footer: Reset Key [Shift+R] + ?
    RowLayout {
      visible: !root.confirmingReset
      width: parent.width
      spacing: Style.space(8)

      Item {
        implicitWidth: resetRow.implicitWidth + Style.space(8)
        implicitHeight: resetRow.implicitHeight + Style.space(6)

        Row {
          id: resetRow
          anchors.centerIn: parent
          spacing: Style.space(4)

          SvgIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: "refresh"
            size: Style.space(11)
            color: root.urgent
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.t("pair.resetKeyEllipsis")
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Math.max(10, Style.font.caption - 1)
          }
        }

        HotkeyBadge {
          label: "Shift+R"
          shown: root.showHints
          mode: "above"
          accent: root.accent
          fontFamily: root.fontFamily
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.confirmingReset = true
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

  // ---------- Loading or error state ----------
  Column {
    visible: !daemon || daemon.pairingURI === ""
    width: parent.width
    spacing: Style.space(8)

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: (daemon && daemon.pairingError !== "") ? daemon.pairingError : root.t("common.loading")
      color: (daemon && daemon.pairingError !== "") ? root.urgent : root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }

    Button {
      visible: daemon !== null && daemon.pairingError !== ""
      text: root.t("action.retry")
      bordered: true
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      fontSize: Style.font.caption
      onClicked: if (daemon) daemon.loadPairingURI()
    }
  }
}
