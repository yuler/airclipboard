import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers

// Right-hand full preview, inline read-once Guest QR sheet, and compact action bar.
Item {
  id: root

  property var daemon: null
  property var strings: null
  property var currentItem: null
  property bool syncReady: false
  property bool showHints: false
  property bool pushSent: false
  property bool guestLoading: false
  property var guestSession: null
  property string guestError: ""
  property bool guestUrlCopied: false
  property bool fileDownloading: false
  property string fileDownloadError: ""
  property string fileSavedNotice: ""
  property string focusPane: "list"
  property int focusedActionIndex: 0
  property bool searchFocused: false
  property color foreground: Commons.Color.menu.text
  property color surface: Commons.Color.menu.background
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color warningColor: "#e0af68"
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  signal pasteRequested()
  signal copyRequested()
  signal pushRequested()
  signal openRequested()
  signal guestRequested()
  signal guestCopyRequested()
  signal guestCloseRequested()
  signal pinRequested()
  signal deleteRequested()
  signal downloadRequested()
  signal saveRequested()
  signal toggleHints()

  readonly property bool isLocalItem: currentItem !== null && String(currentItem.direction || "local") === "local"
  readonly property bool isPinnedItem: currentItem !== null && currentItem.pinned === true
  readonly property bool canPush: currentItem !== null && syncReady && !Helpers.isOversizedForBroadcast(currentItem) && !Helpers.needsLANDownload(currentItem)
  readonly property bool canGuest: currentItem !== null && syncReady && !Helpers.isImageItem(currentItem) && !Helpers.isFileItem(currentItem) && !Helpers.isBatchEntry(currentItem) && String(currentItem.text || "").length > 0

  function t(key, fallback) {
    if (!strings) return fallback || key
    var val = strings.t(key)
    return (val && val !== key) ? val : (fallback || key)
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  ColumnLayout {
    anchors.fill: parent
    anchors.margins: Style.space(14)
    spacing: Style.space(12)

    // Metadata header
    RowLayout {
      Layout.fillWidth: true
      spacing: Style.space(8)

      SvgIcon {
        visible: root.currentItem !== null
        Layout.alignment: Qt.AlignVCenter
        name: root.isLocalItem ? "clipboard" : "smartphone"
        size: Style.space(14)
        color: root.isLocalItem ? root.dim : root.accent
      }

      Text {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.alignment: Qt.AlignVCenter
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: {
          if (!root.currentItem) return root.t("overlay.noSelection", "No item selected")
          if (root.isLocalItem) return root.t("overlay.localSource", "Local clipboard")
          var sender = String(root.currentItem.sender || "") || root.t("main.deviceFallback", "Device")
          var route = root.currentItem.route
            ? Helpers.routeLabel(root.currentItem.route, strings || { t: function(k) { return k } })
            : ""
          return route ? (sender + " · " + route) : sender
        }
        color: !root.currentItem ? root.dim : (root.isLocalItem ? root.foreground : root.accent)
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        font.bold: root.currentItem !== null
      }

      Text {
        visible: root.currentItem !== null
        Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
        Layout.fillWidth: false
        textFormat: Text.PlainText
        text: {
          if (!root.currentItem) return ""
          var parts = []
          if (root.currentItem.ts && Number(root.currentItem.ts) > 0 && daemon) {
            var rel = Helpers.formatRelativeSeconds(root.currentItem.ts, daemon.nowSec, strings || { t: function(k) { return k } })
            if (rel) parts.push(rel)
          } else if (root.currentItem.capturedAt) {
            parts.push(String(root.currentItem.capturedAt))
          }
          var dims = Helpers.itemDimensionsLabel(root.currentItem)
          if (dims) parts.push(dims)
          var sz = Helpers.itemSizeLabel(root.currentItem)
          if (sz && sz !== "0 B") parts.push(sz)
          return parts.join(" · ")
        }
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    // Preview box: inline Guest QR sheet OR image preview OR scrollable text
    Rectangle {
      Layout.fillWidth: true
      Layout.fillHeight: true
      color: Qt.darker(root.surface, 1.18)
      border.width: 1
      border.color: root.alpha(root.foreground, 0.12)
      radius: Math.min(2, Style.cornerRadius)
      clip: true

      readonly property bool showingGuest: root.guestLoading || root.guestSession !== null || root.guestError !== ""
      readonly property bool showingImage: !showingGuest && Helpers.isImageItem(root.currentItem)
      readonly property bool showingFile: !showingGuest && !showingImage && Helpers.isFileItem(root.currentItem)
      readonly property string previewImageUrl: Helpers.itemImageUrl(root.currentItem)

      // Inline Read-Once Guest QR view (G)
      Item {
        visible: parent.showingGuest
        anchors.fill: parent
        anchors.margins: Style.space(12)

        Column {
          anchors.centerIn: parent
          width: parent.width
          spacing: Style.space(8)

          Text {
            visible: root.guestLoading
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: root.t("overlay.guestCreating", "Creating read-once Guest QR…")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            visible: !root.guestLoading && root.guestError !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: root.guestError
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          QRCodeView {
            visible: !root.guestLoading && root.guestSession !== null
            anchors.horizontalCenter: parent.horizontalCenter
            value: root.guestSession ? String(root.guestSession.guest_url || "") : ""
            qrSize: Style.space(164)
          }

          Text {
            visible: !root.guestLoading && root.guestSession !== null
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: root.t("overlay.guestReady", "Read-Once Guest QR · Scan to receive")
            color: root.accent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
          }

          Row {
            visible: !root.guestLoading
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(8)

            IconButton {
              visible: root.guestSession !== null
              iconName: root.guestUrlCopied ? "check" : "copy"
              iconSize: Style.space(11)
              text: root.guestUrlCopied ? root.t("action.copied", "Copied") : root.t("overlay.copyGuestLink", "Copy Link")
              shortcutKey: "C"
              bordered: true
              selected: true
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(4)
              onClicked: root.guestCopyRequested()
            }

            IconButton {
              iconName: "x"
              iconSize: Style.space(11)
              text: root.t("action.back", "Back")
              shortcutKey: "Esc"
              bordered: true
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(4)
              onClicked: root.guestCloseRequested()
            }
          }
        }
      }

      // Image preview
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
            text: root.t("media.previewUnavailable", "Preview unavailable")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }

      // File / video preview card (see HistoryFilePreview.qml)
      HistoryFilePreview {
        visible: parent.showingFile
        anchors.fill: parent
        anchors.margins: Style.space(16)
        strings: root.strings
        currentItem: root.currentItem
        fileDownloading: root.fileDownloading
        fileDownloadError: root.fileDownloadError
        fileSavedNotice: root.fileSavedNotice
        foreground: root.foreground
        accent: root.accent
        urgent: root.urgent
        warningColor: root.warningColor
        dim: root.dim
        fontFamily: root.fontFamily
        onDownloadRequested: root.downloadRequested()
        onOpenRequested: root.openRequested()
        onSaveRequested: root.saveRequested()
      }

      // Text preview
      Flickable {
        visible: !parent.showingGuest && !parent.showingImage && !parent.showingFile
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
              var fname = String(root.currentItem.filename || root.t("media.file", "File"))
              var sp = String(root.currentItem.saved_path || "")
              return sp ? (fname + "\n" + sp) : fname
            }
            return String(root.currentItem.text || "")
          }
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.WrapAnywhere
          lineHeight: 1.5
        }
      }
    }

    // Compact single-row icon+KBD action bar (content actions left, management + help right)
    RowLayout {
      Layout.fillWidth: true
      spacing: Style.space(6)

      IconButton {
        iconName: "clipboard"
        iconSize: Style.space(12)
        text: ""
        tooltip: root.t("action.paste", "Paste")
        shortcutKey: "↵"
        shortcutDimmed: root.searchFocused
        bordered: true
        selected: root.focusPane !== "actions"
        focused: root.focusPane === "actions" && root.focusedActionIndex === 0
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(5)
        opacity: root.currentItem ? 1.0 : 0.4
        onClicked: root.pasteRequested()
      }

      IconButton {
        iconName: "copy"
        iconSize: Style.space(12)
        text: ""
        tooltip: root.t("action.copy", "Copy")
        shortcutKey: "C"
        shortcutDimmed: root.searchFocused
        bordered: true
        focused: root.focusPane === "actions" && root.focusedActionIndex === 1
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(5)
        opacity: root.currentItem ? 1.0 : 0.4
        onClicked: root.copyRequested()
      }

      IconButton {
        iconName: root.pushSent ? "check" : "send"
        iconSize: Style.space(12)
        text: ""
        tooltip: root.pushSent ? root.t("overlay.pushed", "Sent") : root.t("action.broadcast", "Broadcast")
        shortcutKey: "B"
        shortcutDimmed: root.searchFocused
        bordered: true
        active: root.pushSent
        focused: root.focusPane === "actions" && root.focusedActionIndex === 2
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(5)
        opacity: root.canPush ? 1.0 : 0.35
        onClicked: if (root.canPush) root.pushRequested()
      }

      IconButton {
        iconName: "arrow-up-right"
        iconSize: Style.space(12)
        text: ""
        tooltip: root.t("action.open", "Open")
        shortcutKey: "O"
        shortcutDimmed: root.searchFocused
        bordered: true
        focused: root.focusPane === "actions" && root.focusedActionIndex === 3
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(5)
        opacity: root.currentItem ? 1.0 : 0.4
        onClicked: root.openRequested()
      }

      IconButton {
        iconName: "qr-code"
        iconSize: Style.space(12)
        text: ""
        tooltip: root.t("action.guest", "Guest")
        shortcutKey: "G"
        shortcutDimmed: root.searchFocused
        bordered: true
        active: root.guestSession !== null
        focused: root.focusPane === "actions" && root.focusedActionIndex === 4
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(5)
        opacity: root.canGuest ? 1.0 : 0.35
        onClicked: if (root.canGuest) root.guestRequested()
      }

      Item { Layout.fillWidth: true }

      IconButton {
        iconName: "pin"
        iconSize: Style.space(12)
        text: ""
        tooltip: root.isPinnedItem ? root.t("action.unpin", "Unpin") : root.t("action.pin", "Pin")
        shortcutKey: "P"
        shortcutDimmed: root.searchFocused
        bordered: true
        active: root.isPinnedItem
        focused: root.focusPane === "actions" && root.focusedActionIndex === 5
        foreground: root.isPinnedItem ? root.warningColor : root.foreground
        accent: root.warningColor
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(5)
        opacity: root.currentItem ? 1.0 : 0.4
        onClicked: root.pinRequested()
      }

      IconButton {
        iconName: "trash"
        iconSize: Style.space(12)
        text: ""
        tooltip: root.t("action.delete", "Delete")
        shortcutKey: "D"
        shortcutDimmed: root.searchFocused
        bordered: true
        focused: root.focusPane === "actions" && root.focusedActionIndex === 6
        foreground: root.urgent
        accent: root.urgent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(5)
        opacity: root.currentItem ? 1.0 : 0.4
        onClicked: root.deleteRequested()
      }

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
