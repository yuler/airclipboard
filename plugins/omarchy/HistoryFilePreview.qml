import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Helpers.js" as Helpers

// File and video preview card with LAN download, Open, and Save to Downloads actions.
Item {
  id: root

  property var strings: null
  property var currentItem: null
  property bool fileDownloading: false
  property string fileDownloadError: ""
  property string fileSavedNotice: ""
  property color foreground: Commons.Color.menu.text
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color warningColor: "#e0af68"
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  signal downloadRequested()
  signal openRequested()
  signal saveRequested()

  readonly property bool isVideo: Helpers.isVideoItem(currentItem)
  readonly property string thumbUrl: Helpers.itemThumbnailUrl(currentItem)
  readonly property string durationLabel: Helpers.formatDuration(currentItem ? currentItem.duration : 0)
  readonly property bool needsDownload: Helpers.needsLANDownload(currentItem)
  readonly property bool isOversized: Helpers.isOversizedForBroadcast(currentItem)
  readonly property string localFilePath: currentItem ? String(currentItem.saved_path || currentItem.local_path || "") : ""

  function t(key, fallback) {
    if (!strings) return fallback || key
    var val = strings.t(key)
    return (val && val !== key) ? val : (fallback || key)
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  Column {
    anchors.centerIn: parent
    width: parent.width
    spacing: Style.space(10)

    // Video cover or file icon
    Item {
      anchors.horizontalCenter: parent.horizontalCenter
      width: root.isVideo ? Math.min(parent.width, Style.space(240)) : Style.space(52)
      height: root.isVideo ? Style.space(136) : Style.space(52)

      Rectangle {
        anchors.fill: parent
        radius: Style.space(6)
        color: root.alpha(root.foreground, 0.07)
        border.width: 1
        border.color: root.alpha(root.foreground, 0.14)
        clip: true

        Image {
          id: videoCoverImg
          anchors.fill: parent
          source: root.isVideo ? root.thumbUrl : ""
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          cache: false
          smooth: true
          visible: source !== "" && status === Image.Ready
        }

        SvgIcon {
          anchors.centerIn: parent
          visible: !videoCoverImg.visible
          name: root.isVideo ? "film" : "file"
          size: Style.space(28)
          color: root.accent
        }

        Rectangle {
          visible: root.isVideo && root.durationLabel.length > 0
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.margins: Style.space(6)
          implicitWidth: durTxt.implicitWidth + Style.space(10)
          implicitHeight: durTxt.implicitHeight + Style.space(4)
          radius: Style.space(4)
          color: Qt.rgba(0, 0, 0, 0.75)

          Text {
            id: durTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.durationLabel
            color: "#ffffff"
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }
      }
    }

    // Filename
    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.WrapAnywhere
      maximumLineCount: 2
      elide: Text.ElideMiddle
      textFormat: Text.PlainText
      text: root.currentItem ? String(root.currentItem.filename || root.t("media.file", "File")) : ""
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
    }

    // Metadata subtitle
    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      text: {
        if (!root.currentItem) return ""
        var parts = []
        var dur = Helpers.formatDuration(root.currentItem.duration)
        if (dur) parts.push(dur)
        var dim = Helpers.itemDimensionsLabel(root.currentItem)
        if (dim) parts.push(dim)
        var sz = Helpers.formatByteCount(root.currentItem.byte_size || 0)
        if (sz && sz !== "0 B") parts.push(sz)
        if (!Helpers.isVideoItem(root.currentItem) && root.currentItem.mime) {
          parts.push(String(root.currentItem.mime))
        }
        return parts.join(" · ")
      }
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    // LAN only badge
    Rectangle {
      visible: root.currentItem && root.currentItem.lan_only === true
      anchors.horizontalCenter: parent.horizontalCenter
      implicitWidth: lanRow.implicitWidth + Style.space(12)
      implicitHeight: lanRow.implicitHeight + Style.space(4)
      radius: Style.space(10)
      color: root.alpha(root.accent, 0.14)

      Row {
        id: lanRow
        anchors.centerIn: parent
        spacing: Style.space(4)

        SvgIcon {
          anchors.verticalCenter: parent.verticalCenter
          name: "wifi"
          size: Style.space(11)
          color: root.accent
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.t("media.lanOnly", "LAN only")
          color: root.accent
          font.family: root.fontFamily
          font.pixelSize: Math.max(10, Style.font.caption - 1)
          font.bold: true
        }
      }
    }

    // Action buttons: Download (LAN) OR Open + Save to Downloads
    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: Style.space(8)

      IconButton {
        visible: root.needsDownload
        iconName: "download"
        iconSize: Style.space(12)
        text: root.fileDownloading
          ? root.t("media.downloading", "Downloading…")
          : root.t("media.downloadLan", "Download (LAN)")
        bordered: true
        selected: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(10)
        verticalPadding: Style.space(5)
        opacity: root.fileDownloading ? 0.65 : 1.0
        onClicked: if (!root.fileDownloading) root.downloadRequested()
      }

      IconButton {
        visible: !root.needsDownload && root.localFilePath.length > 0
        iconName: root.isVideo ? "play" : "arrow-up-right"
        iconSize: Style.space(12)
        text: root.t("action.open", "Open")
        bordered: true
        selected: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(10)
        verticalPadding: Style.space(5)
        onClicked: root.openRequested()
      }

      IconButton {
        visible: !root.needsDownload && root.localFilePath.length > 0
        iconName: root.fileSavedNotice.length > 0 ? "check" : "folder"
        iconSize: Style.space(12)
        text: root.fileSavedNotice.length > 0
          ? root.t("media.savedToDownloads", "Saved")
          : root.t("media.saveToDownloads", "Save to Downloads")
        bordered: true
        active: root.fileSavedNotice.length > 0
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(10)
        verticalPadding: Style.space(5)
        onClicked: root.saveRequested()
      }
    }

    Text {
      visible: root.fileDownloadError.length > 0
      anchors.horizontalCenter: parent.horizontalCenter
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      text: root.fileDownloadError
      color: root.urgent
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Text {
      visible: root.isOversized
      anchors.horizontalCenter: parent.horizontalCenter
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      text: root.t("media.oversized", "Files over 1 GB stay local and cannot be broadcast.")
      color: root.warningColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }
}
