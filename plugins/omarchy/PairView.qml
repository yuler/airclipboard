import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Column {
  id: root

  property var daemon: null
  property var strings: null
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  property bool copied: false
  property bool confirmingReset: false

  signal backRequested()

  spacing: Style.space(10)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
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

  // Header row
  RowLayout {
    width: parent.width
    spacing: Style.space(8)

    Text {
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: root.t("pair.title")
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

  // Loaded pairing URI + QR
  Column {
    visible: daemon !== null && daemon.pairingURI !== ""
    width: parent.width
    spacing: Style.space(10)

    Item {
      width: parent.width
      height: qr.height

      QRCodeView {
        id: qr
        anchors.horizontalCenter: parent.horizontalCenter
        value: daemon ? daemon.pairingURI : ""
        qrSize: Style.space(184)
      }
    }

    BorderSurface {
      width: parent.width
      implicitHeight: uriPreview.implicitHeight + Style.space(12)
      color: root.alpha(root.foreground, 0.05)
      borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
      radius: Style.cornerRadius

      Text {
        id: uriPreview
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Style.space(6)
        textFormat: Text.PlainText
        text: daemon ? daemon.pairingURI : ""
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        maximumLineCount: 2
        wrapMode: Text.WrapAnywhere
        elide: Text.ElideMiddle
      }
    }

    // Master Secret warning card
    BorderSurface {
      width: parent.width
      implicitHeight: warnText.implicitHeight + Style.space(14)
      color: root.alpha(root.accent, 0.12)
      borderSpec: Border.controlSpec("normal", root.accent, root.accent)
      radius: Style.cornerRadius

      Text {
        id: warnText
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Style.space(7)
        textFormat: Text.PlainText
        text: root.t("pair.secretWarning")
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }

    // Reset confirmation box
    BorderSurface {
      visible: root.confirmingReset
      width: parent.width
      implicitHeight: resetCol.implicitHeight + Style.space(16)
      color: root.alpha(root.urgent, 0.12)
      borderSpec: Border.controlSpec("normal", root.urgent, root.urgent)
      radius: Style.cornerRadius

      Column {
        id: resetCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Style.space(8)
        spacing: Style.space(6)

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.t("pair.resetConfirmTitle")
          color: root.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.t("pair.resetConfirmBody")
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
    }

    // Normal action buttons
    RowLayout {
      visible: !root.confirmingReset
      width: parent.width
      spacing: Style.space(8)

      Button {
        Layout.fillWidth: true
        text: root.copied ? root.t("action.copied") : root.t("pair.copyUri")
        bordered: true
        selected: root.copied
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        onClicked: {
          if (daemon && daemon.pairingURI) {
            daemon.copyText(daemon.pairingURI)
            root.copied = true
            copiedTimer.restart()
          }
        }
      }

      Button {
        Layout.fillWidth: true
        text: root.t("pair.resetKey")
        bordered: true
        foreground: root.urgent
        accent: root.urgent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        onClicked: root.confirmingReset = true
      }
    }
  }

  // Error or loading state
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
