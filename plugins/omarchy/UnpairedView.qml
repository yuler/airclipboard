import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Flat unpaired onboarding view (zero nested cards).
Column {
  id: root

  property var daemon: null
  property var strings: null
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  readonly property bool inputFocused: uriField.activeFocus

  spacing: Style.space(10)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  Text {
    width: parent.width
    textFormat: Text.PlainText
    text: root.t("unpaired.intro")
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    wrapMode: Text.WordWrap
  }

  Button {
    width: parent.width
    text: root.t("unpaired.createChannel")
    bordered: true
    selected: true
    foreground: root.foreground
    accent: root.accent
    fontFamily: root.fontFamily
    onClicked: if (daemon && !daemon.busy) daemon.initNewChannel()
  }

  RowLayout {
    width: parent.width
    spacing: Style.space(8)

    Rectangle {
      Layout.fillWidth: true
      height: 1
      color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)
    }

    Text {
      textFormat: Text.PlainText
      text: root.t("unpaired.or")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Rectangle {
      Layout.fillWidth: true
      height: 1
      color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)
    }
  }

  Column {
    width: parent.width
    spacing: Style.space(6)

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.t("unpaired.pasteLabel")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.WordWrap
    }

    TextField {
      id: uriField
      width: parent.width
      placeholderText: "airclipboard://pair?..."
      foreground: root.foreground
      accent: root.accent
      onAccepted: {
        if (daemon && !daemon.busy && text.trim().length > 0) {
          daemon.pairWithURI(text)
        }
      }
    }

    Button {
      width: parent.width
      text: root.t("unpaired.pairWithUri")
      bordered: true
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      opacity: uriField.text.trim().length > 0 ? 1.0 : 0.45
      onClicked: {
        if (daemon && !daemon.busy && uriField.text.trim().length > 0) {
          daemon.pairWithURI(uriField.text)
        }
      }
    }
  }

  Text {
    visible: daemon !== null && daemon.pairingError !== ""
    width: parent.width
    textFormat: Text.PlainText
    text: daemon ? daemon.pairingError : ""
    color: root.urgent
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
  }
}
