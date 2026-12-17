import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// Flat underlined tab bar matching prototypes/04-omarchy-redesign (.om-tabs / .om-tab).
Item {
  id: root

  // Array of { value: "general", label: "General", hotkey: "1" }
  property var tabs: []
  property string currentValue: ""
  property bool showHints: false
  property string rightActionLabel: ""
  property string rightActionIcon: ""
  property string rightActionHotkey: ""
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  signal tabSelected(string value)
  signal rightActionClicked()

  implicitHeight: tabRow.implicitHeight + Style.space(2)

  Rectangle {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    height: 1
    color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)
  }

  RowLayout {
    id: tabRow
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    spacing: Style.space(14)

    Repeater {
      model: root.tabs

      Item {
        id: tabItem
        required property var modelData
        readonly property bool isActive: String(modelData.value || "") === root.currentValue
        implicitWidth: tabLabel.implicitWidth + Style.space(6)
        implicitHeight: tabLabel.implicitHeight + Style.space(10)

        Text {
          id: tabLabel
          anchors.left: parent.left
          anchors.leftMargin: Style.space(2)
          anchors.top: parent.top
          anchors.topMargin: Style.space(3)
          textFormat: Text.PlainText
          text: String(modelData.label || "")
          color: tabItem.isActive ? root.foreground : (tabMouse.containsMouse ? root.foreground : root.dim)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: tabItem.isActive
        }

        Rectangle {
          visible: tabItem.isActive
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          height: 2
          color: root.accent
        }

        HotkeyBadge {
          label: String(modelData.hotkey || "")
          shown: root.showHints
          mode: "corner"
          accent: root.accent
          fontFamily: root.fontFamily
        }

        MouseArea {
          id: tabMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.tabSelected(String(modelData.value || ""))
        }
      }
    }

    Item { Layout.fillWidth: true }

    Item {
      visible: root.rightActionLabel !== ""
      implicitWidth: rightRow.implicitWidth + Style.space(8)
      implicitHeight: rightRow.implicitHeight + Style.space(6)
      Layout.alignment: Qt.AlignVCenter

      Rectangle {
        anchors.fill: parent
        radius: Math.min(2, Style.cornerRadius)
        color: rightMouse.containsMouse ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) : "transparent"
      }

      Row {
        id: rightRow
        anchors.centerIn: parent
        spacing: Style.space(4)

        SvgIcon {
          visible: root.rightActionIcon !== ""
          anchors.verticalCenter: parent.verticalCenter
          name: root.rightActionIcon
          size: Style.space(11)
          color: rightMouse.containsMouse ? root.foreground : root.dim
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.rightActionLabel
          color: rightMouse.containsMouse ? root.foreground : root.dim
          font.family: root.fontFamily
          font.pixelSize: Math.max(10, Style.font.caption - 1)
        }
      }

      HotkeyBadge {
        label: root.rightActionHotkey
        shown: root.showHints
        mode: "corner"
        accent: root.accent
        fontFamily: root.fontFamily
      }

      MouseArea {
        id: rightMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.rightActionClicked()
      }
    }
  }
}
