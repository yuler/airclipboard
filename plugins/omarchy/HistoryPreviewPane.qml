import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers

// Right-hand full-text preview & action pane for HistoryOverlay.qml.
Item {
  id: root

  property var daemon: null
  property var strings: null
  property var currentItem: null
  property bool showHints: false
  property bool rebroadcastSent: false
  property color foreground: Commons.Color.menu.text
  property color surface: Commons.Color.menu.background
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  signal copyRequested()
  signal rebroadcastRequested()
  signal deleteRequested()
  signal toggleHints()

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  ColumnLayout {
    anchors.fill: parent
    anchors.margins: Style.space(12)
    spacing: Style.space(10)

    // Metadata header
    RowLayout {
      Layout.fillWidth: true
      spacing: Style.space(8)

      Row {
        spacing: Style.space(6)

        SvgIcon {
          visible: root.currentItem !== null
          anchors.verticalCenter: parent.verticalCenter
          name: "smartphone"
          size: Style.space(12)
          color: root.accent
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: {
            if (!root.currentItem) return root.t("overlay.noSelection")
            var sender = String(root.currentItem.sender || "") || root.t("main.deviceFallback")
            var route = root.currentItem.route
              ? Helpers.routeLabel(root.currentItem.route, strings || { t: function(k) { return k } })
              : ""
            return route ? (sender + " · " + route) : sender
          }
          color: root.currentItem ? root.accent : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: root.currentItem !== null
        }
      }

      Item { Layout.fillWidth: true }

      Text {
        visible: root.currentItem !== null
        textFormat: Text.PlainText
        text: {
          if (!root.currentItem) return ""
          var parts = []
          var rel = daemon
            ? Helpers.formatRelativeSeconds(root.currentItem.ts, daemon.nowSec, strings || { t: function(k) { return k } })
            : ""
          if (rel) parts.push(rel)
          var dims = Helpers.itemDimensionsLabel(root.currentItem)
          if (dims) parts.push(dims)
          var sz = Helpers.itemSizeLabel(root.currentItem)
          if (sz) parts.push(sz)
          return parts.join(" · ")
        }
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
      }
    }

    // Full preview box (image or text)
    Rectangle {
      Layout.fillWidth: true
      Layout.fillHeight: true
      color: Qt.darker(root.surface, 1.18)
      border.width: 1
      border.color: root.alpha(root.foreground, 0.12)
      radius: Math.min(2, Style.cornerRadius)
      clip: true

      readonly property bool showingImage: Helpers.isImageItem(root.currentItem)
      readonly property string previewImageUrl: Helpers.itemImageUrl(root.currentItem)

      Item {
        visible: parent.showingImage
        anchors.fill: parent
        anchors.margins: Style.space(8)

        Image {
          id: previewImage
          anchors.fill: parent
          source: parent.parent.previewImageUrl
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          cache: false
          smooth: true
          visible: status === Image.Ready
        }

        Column {
          visible: previewImage.status !== Image.Ready
          anchors.centerIn: parent
          spacing: Style.space(6)

          SvgIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: "image"
            size: Style.space(24)
            color: root.dim
          }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: root.t("media.previewUnavailable")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }

      Flickable {
        visible: !parent.showingImage
        anchors.fill: parent
        anchors.margins: Style.space(10)
        contentWidth: width
        contentHeight: previewText.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Text {
          id: previewText
          width: parent.width
          textFormat: Text.PlainText
          text: {
            if (!root.currentItem) return ""
            if (Helpers.isFileItem(root.currentItem)) {
              var fname = String(root.currentItem.filename || root.t("media.file"))
              var sp = String(root.currentItem.saved_path || "")
              return sp ? (fname + "\n" + sp) : fname
            }
            return String(root.currentItem.text || "")
          }
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WrapAnywhere
          lineHeight: 1.45
        }
      }
    }

    // Action buttons row
    RowLayout {
      Layout.fillWidth: true
      spacing: Style.space(8)

      Item {
        implicitWidth: copyBtn.implicitWidth
        implicitHeight: copyBtn.implicitHeight

        IconButton {
          id: copyBtn
          iconName: "copy"
          iconSize: Style.space(11)
          text: root.t("action.copy")
          bordered: true
          selected: true
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(4)
          opacity: root.currentItem ? 1.0 : 0.45
          onClicked: root.copyRequested()
        }

        HotkeyBadge {
          label: "↵"
          shown: root.showHints
          mode: "corner"
          accent: root.accent
          fontFamily: root.fontFamily
        }
      }

      Item {
        implicitWidth: rebroadBtn.implicitWidth
        implicitHeight: rebroadBtn.implicitHeight

        IconButton {
          id: rebroadBtn
          iconName: "send"
          iconSize: Style.space(11)
          text: root.rebroadcastSent ? root.t("overlay.broadcasted") : root.t("overlay.rebroadcast")
          bordered: true
          active: root.rebroadcastSent
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(4)
          opacity: root.currentItem ? 1.0 : 0.45
          onClicked: root.rebroadcastRequested()
        }

        HotkeyBadge {
          label: "b"
          shown: root.showHints
          mode: "corner"
          accent: root.accent
          fontFamily: root.fontFamily
        }
      }

      Item {
        implicitWidth: delBtn.implicitWidth
        implicitHeight: delBtn.implicitHeight

        IconButton {
          id: delBtn
          iconName: "trash"
          iconSize: Style.space(11)
          text: root.t("action.delete")
          bordered: true
          foreground: root.urgent
          accent: root.urgent
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(4)
          opacity: root.currentItem ? 1.0 : 0.45
          onClicked: root.deleteRequested()
        }

        HotkeyBadge {
          label: "d"
          shown: root.showHints
          mode: "corner"
          accent: root.accent
          fontFamily: root.fontFamily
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
}
