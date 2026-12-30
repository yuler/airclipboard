import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Omarchy-styled button supporting a crisp SvgIcon, optional inline <kbd> keycap, and text label.
BorderSurface {
  id: root

  property string iconName: ""
  property string text: ""
  property string tooltip: ""
  property string shortcutKey: ""
  property bool shortcutDimmed: false
  property bool bordered: false
  property bool active: false
  property bool selected: false
  property bool focused: false
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family
  property real fontSize: Style.font.body
  property real iconSize: Math.max(12, fontSize)
  property real horizontalPadding: Style.spacing.controlPaddingX
  property real verticalPadding: Style.spacing.controlPaddingY

  signal clicked()

  readonly property bool hot: mouseArea.containsMouse
  readonly property bool highlighted: active || selected || focused
  readonly property bool hasShortcut: root.shortcutKey !== ""
  readonly property bool shortcutMatchesLeading: hasShortcut
    && root.text.length > 0
    && root.text.charAt(0).toLowerCase() === root.shortcutKey.toLowerCase()
  readonly property string displayShortcut: shortcutMatchesLeading ? root.text.charAt(0) : root.shortcutKey
  readonly property string displayText: shortcutMatchesLeading ? root.text.slice(1) : root.text
  readonly property var _spec: Border.controlSpec(
    (mouseArea.pressed || focused) ? "focus" : (hot ? "hover-cursor" : (bordered ? "normal" : "none")),
    root.foreground,
    root.accent
  )

  implicitWidth: row.implicitWidth + horizontalPadding * 2 + Border.left(_spec) + Border.right(_spec)
  implicitHeight: row.implicitHeight + verticalPadding * 2 + Border.top(_spec) + Border.bottom(_spec)
  radius: Style.cornerRadius
  borderSpec: _spec
  color: Style.controlFill(highlighted, hot, root.foreground, root.accent)

  Row {
    id: row
    anchors.centerIn: parent
    spacing: (root.iconName !== "" && (root.text !== "" || root.hasShortcut)) ? Style.space(5) : 0

    SvgIcon {
      visible: root.iconName !== ""
      anchors.verticalCenter: parent.verticalCenter
      name: root.iconName
      size: root.iconSize
      color: root.highlighted ? root.accent : root.foreground
    }

    Row {
      visible: root.text !== "" || root.hasShortcut
      anchors.verticalCenter: parent.verticalCenter
      spacing: (root.hasShortcut && root.displayText !== "")
        ? (root.shortcutMatchesLeading ? Style.space(1) : Style.space(4))
        : 0

      Rectangle {
        visible: root.hasShortcut
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: Math.max(Style.space(14), kbdText.implicitWidth + Style.space(5))
        implicitHeight: kbdText.implicitHeight + Style.space(1)
        width: implicitWidth
        height: implicitHeight
        radius: Math.min(2, Style.cornerRadius)
        color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, root.focused ? 0.24 : 0.14)
        border.width: 1
        border.color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, root.focused ? 0.85 : 0.50)
        opacity: root.shortcutDimmed ? 0.45 : 1.0

        Text {
          id: kbdText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.displayShortcut
          color: root.accent
          font.family: root.fontFamily
          font.pixelSize: Math.max(9, root.fontSize - 1)
          font.bold: true
        }
      }

      Text {
        visible: root.displayText !== ""
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.displayText
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
      }
    }
  }

  Rectangle {
    visible: root.tooltip !== "" && (root.hot || root.focused)
    z: 20
    anchors.bottom: parent.top
    anchors.bottomMargin: Style.space(6)
    anchors.horizontalCenter: parent.horizontalCenter
    implicitWidth: tooltipText.implicitWidth + Style.space(12)
    implicitHeight: tooltipText.implicitHeight + Style.space(6)
    width: implicitWidth
    height: implicitHeight
    radius: Math.min(2, Style.cornerRadius)
    color: Qt.darker(Commons.Color.menu.background, 1.25)
    border.width: 1
    border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.22)

    Text {
      id: tooltipText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: root.tooltip
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
    }
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
