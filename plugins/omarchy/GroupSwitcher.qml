import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Flat inline group switcher (zero nested card) matching 01-bar-panel.js (bar-groups).
// Supports 1-9 group switch, n New group, j Join existing group via URI, Esc close.
Column {
  id: root

  property var daemon: null
  property var strings: null
  property bool showHints: false
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  // "" | "new" | "join"
  property string inlineMode: ""
  readonly property bool hasInlineForm: inlineMode !== ""
  readonly property bool inputFocused: newGroupField.activeFocus || joinUriField.activeFocus

  signal closed()

  spacing: Style.space(4)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function startNewGroup() {
    root.inlineMode = "new"
    newGroupField.text = ""
    newGroupField.forceActiveFocus()
  }

  function startJoinGroup() {
    root.inlineMode = "join"
    joinUriField.text = ""
    joinUriField.forceActiveFocus()
  }

  function cancelInlineForm() {
    root.inlineMode = ""
    newGroupField.text = ""
    joinUriField.text = ""
  }

  function handleKey(event) {
    var text = String(event.text || "")
    if (text === "n") {
      startNewGroup()
      return true
    }
    if (text === "j") {
      startJoinGroup()
      return true
    }
    if (text >= "1" && text <= "9") {
      var idx = parseInt(text, 10) - 1
      var groups = daemon ? daemon.allGroups : []
      if (idx >= 0 && idx < groups.length && groups[idx]) {
        root.closed()
        if (!groups[idx].active) daemon.switchGroup(groups[idx].id)
      }
      return true
    }
    return false
  }

  onVisibleChanged: {
    if (!visible) cancelInlineForm()
  }

  Repeater {
    model: daemon ? daemon.allGroups : []

    Item {
      id: grpRow
      required property var modelData
      required property int index

      width: parent.width
      implicitHeight: grpRowLayout.implicitHeight + Style.space(10)

      Rectangle {
        anchors.fill: parent
        radius: Math.min(2, Style.cornerRadius)
        color: modelData.active
          ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.16)
          : (grpMouse.containsMouse ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) : "transparent")
      }

      RowLayout {
        id: grpRowLayout
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        spacing: Style.space(8)

        Item {
          Layout.preferredWidth: Style.space(13)
          Layout.preferredHeight: Style.space(13)

          SvgIcon {
            visible: modelData.active === true
            anchors.centerIn: parent
            name: "check"
            size: Style.space(12)
            color: root.accent
          }
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: String(modelData.name || "Default")
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: modelData.active === true
          elide: Text.ElideRight
        }

        Text {
          visible: modelData.active === true && daemon !== null
          textFormat: Text.PlainText
          text: {
            var count = (daemon ? daemon.connectedPeers.length : 0) + 1
            return strings
              ? strings.t("group.devicesCount", "%1 devices").arg(count)
              : (count + " devices")
          }
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Math.max(10, Style.font.caption - 1)
        }
      }

      HotkeyBadge {
        label: String(grpRow.index + 1)
        shown: root.showHints && grpRow.index < 9
        mode: "row"
        accent: root.accent
        fontFamily: root.fontFamily
      }

      MouseArea {
        id: grpMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          root.closed()
          if (daemon && !modelData.active) {
            daemon.switchGroup(modelData.id)
          }
        }
      }
    }
  }

  // Inline form: New group
  Column {
    visible: root.inlineMode === "new"
    width: parent.width
    spacing: Style.space(6)
    topPadding: Style.space(4)

    TextField {
      id: newGroupField
      width: parent.width
      placeholderText: root.t("group.namePlaceholder")
      foreground: root.foreground
      accent: root.accent
      onAccepted: {
        var name = text.trim()
        if (daemon && name.length > 0) {
          root.cancelInlineForm()
          root.closed()
          daemon.createGroup(name)
        }
      }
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
        onClicked: root.cancelInlineForm()
      }

      Button {
        Layout.fillWidth: true
        text: root.t("group.create")
        bordered: true
        selected: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        opacity: newGroupField.text.trim().length > 0 ? 1.0 : 0.45
        onClicked: {
          var name = newGroupField.text.trim()
          if (daemon && name.length > 0) {
            root.cancelInlineForm()
            root.closed()
            daemon.createGroup(name)
          }
        }
      }
    }
  }

  // Inline form: Join existing group via Pairing URI
  Column {
    visible: root.inlineMode === "join"
    width: parent.width
    spacing: Style.space(6)
    topPadding: Style.space(4)

    TextField {
      id: joinUriField
      width: parent.width
      placeholderText: "airclipboard://pair?..."
      foreground: root.foreground
      accent: root.accent
      onAccepted: {
        var uri = text.trim()
        if (daemon && uri.length > 0) {
          root.cancelInlineForm()
          root.closed()
          daemon.joinGroup(uri)
        }
      }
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
        onClicked: root.cancelInlineForm()
      }

      Button {
        Layout.fillWidth: true
        text: root.t("group.join")
        bordered: true
        selected: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        opacity: joinUriField.text.trim().length > 0 ? 1.0 : 0.45
        onClicked: {
          var uri = joinUriField.text.trim()
          if (daemon && uri.length > 0) {
            root.cancelInlineForm()
            root.closed()
            daemon.joinGroup(uri)
          }
        }
      }
    }
  }

  // Flat action rows when no inline form is open
  Item {
    visible: root.inlineMode === ""
    width: parent.width
    implicitHeight: newRowLayout.implicitHeight + Style.space(10)

    Rectangle {
      anchors.fill: parent
      radius: Math.min(2, Style.cornerRadius)
      color: newMouse.containsMouse ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) : "transparent"
    }

    RowLayout {
      id: newRowLayout
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(8)

      SvgIcon {
        name: "plus"
        size: Style.space(12)
        color: newMouse.containsMouse ? root.foreground : root.dim
      }

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("group.newEllipsis")
        color: newMouse.containsMouse ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    HotkeyBadge {
      label: "n"
      shown: root.showHints
      mode: "row"
      accent: root.accent
      fontFamily: root.fontFamily
    }

    MouseArea {
      id: newMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.startNewGroup()
    }
  }

  Item {
    visible: root.inlineMode === ""
    width: parent.width
    implicitHeight: joinRowLayout.implicitHeight + Style.space(10)

    Rectangle {
      anchors.fill: parent
      radius: Math.min(2, Style.cornerRadius)
      color: joinMouse.containsMouse ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) : "transparent"
    }

    RowLayout {
      id: joinRowLayout
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(8)

      SvgIcon {
        name: "qr-code"
        size: Style.space(12)
        color: joinMouse.containsMouse ? root.foreground : root.dim
      }

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("group.joinExisting")
        color: joinMouse.containsMouse ? root.foreground : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    HotkeyBadge {
      label: "j"
      shown: root.showHints
      mode: "row"
      accent: root.accent
      fontFamily: root.fontFamily
    }

    MouseArea {
      id: joinMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.startJoinGroup()
    }
  }

  PanelSeparator {
    width: parent.width
    foreground: root.foreground
  }
}
