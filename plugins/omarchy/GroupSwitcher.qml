import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Inline collapsible group switcher drawer rendered below the Panel header.
BorderSurface {
  id: root

  property var daemon: null
  property var strings: null
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  property bool showingNewGroup: false

  signal closed()
  signal openPairRequested()

  implicitHeight: groupDrawerCol.implicitHeight + Style.space(16)
  color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.05)
  borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
  radius: Style.cornerRadius

  function t(key) {
    return strings ? strings.t(key) : key
  }

  onVisibleChanged: {
    if (!visible) {
      root.showingNewGroup = false
      newGroupField.text = ""
    }
  }

  Column {
    id: groupDrawerCol
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    anchors.margins: Style.space(8)
    spacing: Style.space(4)

    Repeater {
      model: daemon ? daemon.allGroups : []

      BorderSurface {
        required property var modelData
        width: groupDrawerCol.width
        implicitHeight: grpRowLayout.implicitHeight + Style.space(10)
        color: grpMouse.containsMouse
          ? Style.hoverFillFor(root.foreground, root.accent)
          : (modelData.active ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.12) : "transparent")
        radius: Style.cornerRadius

        RowLayout {
          id: grpRowLayout
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(8)
          anchors.rightMargin: Style.space(8)
          spacing: Style.space(6)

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

    PanelSeparator {
      visible: daemon !== null && daemon.allGroups.length > 0
      width: parent.width
      foreground: root.foreground
    }

    Column {
      visible: root.showingNewGroup
      width: parent.width
      spacing: Style.space(6)

      TextField {
        id: newGroupField
        width: parent.width
        placeholderText: root.t("group.namePlaceholder")
        foreground: root.foreground
        accent: root.accent
        onAccepted: {
          if (daemon && text.trim().length > 0) {
            var name = text.trim()
            text = ""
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
          onClicked: {
            newGroupField.text = ""
            root.showingNewGroup = false
          }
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
            if (daemon && newGroupField.text.trim().length > 0) {
              var name = newGroupField.text.trim()
              newGroupField.text = ""
              root.closed()
              daemon.createGroup(name)
            }
          }
        }
      }
    }

    RowLayout {
      visible: !root.showingNewGroup
      width: parent.width
      spacing: Style.space(6)

      IconButton {
        Layout.fillWidth: true
        iconName: "plus"
        iconSize: Style.space(12)
        text: root.t("group.new")
        bordered: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        onClicked: {
          root.showingNewGroup = true
          newGroupField.forceActiveFocus()
        }
      }

      IconButton {
        Layout.fillWidth: true
        iconName: "qrcode"
        iconSize: Style.space(12)
        text: root.t("group.inviteJoinQr")
        bordered: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        onClicked: {
          root.closed()
          root.openPairRequested()
        }
      }
    }
  }
}
