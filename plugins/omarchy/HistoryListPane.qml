import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import "Helpers.js" as Helpers

// Left-hand scrollable unified history list pane for HistoryOverlay.qml.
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
  property color warningColor: "#e0af68"
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  signal itemSelected(int index)
  signal itemActivated(int index)

  function t(key, fallback) {
    if (!strings) return fallback || key
    var val = strings.t(key)
    return (val && val !== key) ? val : (fallback || key)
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
    text: root.query.trim() !== ""
      ? root.t("overlay.noMatches", "No matching history items")
      : root.t("main.emptyTitle", "Clipboard history is empty")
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
      readonly property bool isPinned: modelData.pinned === true
      readonly property string dir: String(modelData.direction || "local")
      readonly property bool isLocal: dir === "local"
      readonly property bool isSent: dir === "sent"
      readonly property bool isReceived: dir === "received"
      readonly property bool isImage: Helpers.isImageItem(modelData)
      readonly property bool isFile: Helpers.isFileItem(modelData)
      readonly property bool isVideo: Helpers.isVideoItem(modelData)
      readonly property bool isLANOnly: isFile && modelData.lan_only === true
      readonly property bool isOversized: Helpers.isOversizedForBroadcast(modelData)
      readonly property bool isQueued: !isLocal && !isReceived && !!modelData.queued
      readonly property string imageUrl: Helpers.itemImageUrl(modelData)
      readonly property string videoThumbUrl: isVideo ? Helpers.itemThumbnailUrl(modelData) : ""
      readonly property string senderTag: (isReceived && modelData.sender) ? String(modelData.sender) : ""

      width: listView.width
      height: Style.space(42)

      Rectangle {
        anchors.fill: parent
        color: rowItem.isSel
          ? root.alpha(root.accent, 0.18)
          : (rowMouse.containsMouse ? root.alpha(root.foreground, 0.06) : "transparent")
      }

      // Subtle amber edge marker for pinned items
      Rectangle {
        visible: rowItem.isPinned
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 2
        color: root.warningColor
      }

      RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Style.space(12)
        anchors.rightMargin: Style.space(10)
        spacing: Style.space(7)

        SvgIcon {
          visible: rowItem.isPinned
          name: "pin"
          size: Style.space(13)
          color: root.warningColor
        }

        Rectangle {
          visible: rowItem.isImage || rowItem.isFile
          Layout.preferredWidth: Style.space(26)
          Layout.preferredHeight: Style.space(26)
          radius: Math.min(2, Style.cornerRadius)
          color: root.alpha(root.foreground, 0.08)
          border.width: 1
          border.color: root.alpha(root.foreground, 0.14)
          clip: true

          Image {
            id: listThumb
            anchors.fill: parent
            source: rowItem.isImage ? rowItem.imageUrl : rowItem.videoThumbUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            smooth: true
            sourceSize.width: 48
            sourceSize.height: 48
            visible: source !== "" && status === Image.Ready
          }

          SvgIcon {
            anchors.centerIn: parent
            visible: !listThumb.visible
            name: rowItem.isImage ? "image" : (rowItem.isVideo ? "film" : "file")
            size: Style.space(12)
            color: rowItem.isFile ? root.accent : root.dim
          }
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: Helpers.itemSummaryLabel(modelData, 80, strings)
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: rowItem.isSel
          elide: Text.ElideRight
        }

        Rectangle {
          visible: rowItem.isQueued
          implicitWidth: queuedBadgeTxt.implicitWidth + Style.space(8)
          implicitHeight: queuedBadgeTxt.implicitHeight + Style.space(4)
          radius: Math.min(2, Style.cornerRadius)
          color: root.alpha(root.warningColor, 0.16)

          Text {
            id: queuedBadgeTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.t("overlay.queued", "Queued")
            color: root.warningColor
            font.family: root.fontFamily
            font.pixelSize: Math.max(9, Style.font.caption - 2)
            font.bold: true
          }
        }

        Rectangle {
          visible: rowItem.isOversized || rowItem.isLANOnly
          implicitWidth: lanBadgeTxt.implicitWidth + Style.space(8)
          implicitHeight: lanBadgeTxt.implicitHeight + Style.space(4)
          radius: Math.min(2, Style.cornerRadius)
          color: root.alpha(rowItem.isOversized ? root.warningColor : root.accent, 0.16)

          Text {
            id: lanBadgeTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: rowItem.isOversized ? ">1 GB" : "LAN"
            color: rowItem.isOversized ? root.warningColor : root.accent
            font.family: root.fontFamily
            font.pixelSize: Math.max(9, Style.font.caption - 2)
            font.bold: true
          }
        }

        SvgIcon {
          visible: rowItem.isSent
          name: "arrow-up"
          size: Style.space(11)
          color: root.dim
          opacity: 0.72
        }

        Rectangle {
          visible: rowItem.senderTag.length > 0
          implicitWidth: Math.min(Style.space(76), senderBadgeTxt.implicitWidth + Style.space(10))
          implicitHeight: senderBadgeTxt.implicitHeight + Style.space(4)
          radius: Math.min(2, Style.cornerRadius)
          color: root.alpha(root.accent, 0.12)

          Text {
            id: senderBadgeTxt
            anchors.centerIn: parent
            width: Math.min(implicitWidth, Style.space(66))
            textFormat: Text.PlainText
            text: rowItem.senderTag
            color: root.accent
            font.family: root.fontFamily
            font.pixelSize: Math.max(10, Style.font.caption - 1)
            elide: Text.ElideRight
          }
        }

        Text {
          textFormat: Text.PlainText
          text: {
            if (rowItem.isPinned) return "PIN"
            if (modelData.ts && Number(modelData.ts) > 0 && daemon) {
              return Helpers.formatCompactRelative(modelData.ts, daemon.nowSec)
            }
            if (modelData.capturedAt) return String(modelData.capturedAt)
            return ""
          }
          color: rowItem.isPinned ? root.warningColor : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          opacity: rowItem.isPinned ? 0.95 : 0.72
        }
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
