import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import "Helpers.js" as Helpers

// Left-hand scrollable history list pane for HistoryOverlay.qml.
Item {
  id: root

  property var daemon: null
  property var strings: null
  property var items: []
  property int selectedIndex: 0
  property string query: ""
  property bool showHints: false
  property color foreground: Commons.Color.menu.text
  property color accent: Commons.Color.accent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  signal itemSelected(int index)
  signal itemActivated(int index)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  function ensureVisible(idx) {
    listView.positionViewAtIndex(idx, ListView.Contain)
  }

  Text {
    visible: root.items.length === 0
    anchors.centerIn: parent
    width: parent.width - Style.space(24)
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    text: root.query.trim() !== "" ? root.t("overlay.noMatches") : root.t("main.emptyTitle")
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
  }

  ListView {
    id: listView
    anchors.fill: parent
    anchors.topMargin: Style.space(4)
    anchors.bottomMargin: Style.space(4)
    clip: true
    model: root.items
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    delegate: Item {
      id: rowItem
      required property var modelData
      required property int index
      readonly property bool isSel: index === root.selectedIndex
      readonly property bool isSent: String(modelData.direction || "") === "sent"
      readonly property bool isImage: Helpers.isImageItem(modelData)
      readonly property string imageUrl: Helpers.itemImageUrl(modelData)

      width: listView.width
      height: Style.space(34)

      Rectangle {
        anchors.fill: parent
        color: rowItem.isSel
          ? root.alpha(root.accent, 0.18)
          : (rowMouse.containsMouse ? root.alpha(root.foreground, 0.06) : "transparent")
      }

      RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Style.space(12)
        anchors.rightMargin: Style.space(12)
        spacing: Style.space(8)

        SvgIcon {
          name: rowItem.isSent ? "arrow-up" : "arrow-down-left"
          size: Style.space(11)
          color: rowItem.isSent ? root.dim : root.accent
        }

        Rectangle {
          visible: rowItem.isImage
          Layout.preferredWidth: Style.space(22)
          Layout.preferredHeight: Style.space(22)
          radius: Math.min(2, Style.cornerRadius)
          color: root.alpha(root.foreground, 0.08)
          border.width: 1
          border.color: root.alpha(root.foreground, 0.14)
          clip: true

          Image {
            id: listThumb
            anchors.fill: parent
            source: rowItem.imageUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            smooth: true
            sourceSize.width: 48
            sourceSize.height: 48
            visible: status === Image.Ready
          }

          SvgIcon {
            anchors.centerIn: parent
            visible: listThumb.status !== Image.Ready
            name: "image"
            size: Style.space(11)
            color: root.dim
          }
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: Helpers.itemSummaryLabel(modelData, 80, strings)
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: rowItem.isSel
          elide: Text.ElideRight
        }

        Text {
          textFormat: Text.PlainText
          text: daemon ? Helpers.formatCompactRelative(modelData.ts, daemon.nowSec) : ""
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Math.max(10, Style.font.caption - 1)
          opacity: 0.75
        }
      }

      HotkeyBadge {
        label: String(rowItem.index + 1)
        shown: root.showHints && rowItem.index < 9
        mode: "row"
        accent: root.accent
        fontFamily: root.fontFamily
      }

      MouseArea {
        id: rowMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.itemSelected(rowItem.index)
        onDoubleClicked: root.itemActivated(rowItem.index)
      }
    }
  }

  Rectangle {
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.right: parent.right
    width: 1
    color: root.alpha(root.foreground, 0.12)
  }
}
