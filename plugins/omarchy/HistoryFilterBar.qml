import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Filter chips (All / Local / Received / Sent), Clear All trigger, and inline confirmation bar.
Column {
  id: root

  property var strings: null
  property string filterMode: "all"
  property int allCount: 0
  property int localCount: 0
  property int receivedCount: 0
  property int sentCount: 0
  property bool syncReady: true
  property bool showHints: false
  property bool confirmingClear: false
  property color foreground: Commons.Color.menu.text
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  signal filterSelected(string mode)
  signal clearRequested()
  signal clearCancelled()
  signal clearConfirmed()

  spacing: 0

  function t(key, fallback) {
    if (!strings) return fallback || key
    var val = strings.t(key)
    return (val && val !== key) ? val : (fallback || key)
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  // ---------- Filter chips + Clear all ----------
  Rectangle {
    width: parent.width
    height: Style.space(40)
    color: "transparent"

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(16)
      anchors.rightMargin: Style.space(16)
      spacing: Style.space(8)

      Item {
        implicitWidth: chipsRow.implicitWidth
        implicitHeight: chipsRow.implicitHeight

        Row {
          id: chipsRow
          spacing: Style.space(6)

          Repeater {
            model: [
              { key: "all", num: "1", label: root.t("overlay.filterAll", "All") + " (" + root.allCount + ")", dimmed: false },
              { key: "local", num: "2", label: root.t("overlay.filterLocal", "Local") + " (" + root.localCount + ")", dimmed: false },
              { key: "received", num: "3", label: root.t("overlay.filterReceived", "Received") + " (" + root.receivedCount + ")", dimmed: !root.syncReady },
              { key: "sent", num: "4", label: root.t("overlay.filterSent", "Sent") + " (" + root.sentCount + ")", dimmed: !root.syncReady }
            ]

            Rectangle {
              required property var modelData
              readonly property bool isOn: root.filterMode === modelData.key
              implicitWidth: chipTxt.implicitWidth + Style.space(14)
              implicitHeight: chipTxt.implicitHeight + Style.space(6)
              radius: Math.min(2, Style.cornerRadius)
              opacity: modelData.dimmed && !isOn ? 0.5 : 1.0
              color: isOn
                ? root.alpha(root.accent, 0.18)
                : (chipMouse.containsMouse ? root.alpha(root.foreground, 0.08) : "transparent")

              Text {
                id: chipTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData.label
                color: parent.isOn ? root.accent : root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: parent.isOn
              }

              HotkeyBadge {
                label: modelData.num
                shown: root.showHints
                mode: "corner"
                accent: root.accent
                fontFamily: root.fontFamily
              }

              MouseArea {
                id: chipMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.filterSelected(modelData.key)
              }
            }
          }
        }
      }

      Item { Layout.fillWidth: true }

      Item {
        visible: root.allCount > 0 && !root.confirmingClear
        implicitWidth: clearRow.implicitWidth + Style.space(10)
        implicitHeight: clearRow.implicitHeight + Style.space(6)

        Rectangle {
          anchors.fill: parent
          radius: Math.min(2, Style.cornerRadius)
          color: clearMouse.containsMouse ? root.alpha(root.urgent, 0.12) : "transparent"
        }

        Row {
          id: clearRow
          anchors.centerIn: parent
          spacing: Style.space(5)

          SvgIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: "trash"
            size: Style.space(11)
            color: root.urgent
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.t("overlay.clearAll", "Clear all")
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        HotkeyBadge {
          label: "Shift+Del"
          shown: root.showHints
          mode: "above"
          accent: root.accent
          fontFamily: root.fontFamily
        }

        MouseArea {
          id: clearMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.clearRequested()
        }
      }
    }

    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 1
      color: root.alpha(root.foreground, 0.12)
    }
  }

  // ---------- Inline clear confirmation bar ----------
  Rectangle {
    visible: root.confirmingClear
    width: parent.width
    height: visible ? Style.space(34) : 0
    color: root.alpha(root.urgent, 0.12)

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: Style.space(14)
      anchors.rightMargin: Style.space(14)
      spacing: Style.space(8)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("overlay.clearAllConfirm", "Clear local and synced clipboard history?")
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }

      Rectangle {
        implicitWidth: cancelTxt.implicitWidth + Style.space(12)
        implicitHeight: cancelTxt.implicitHeight + Style.space(4)
        radius: Math.min(2, Style.cornerRadius)
        color: cancelMouse.containsMouse ? root.alpha(root.foreground, 0.12) : "transparent"
        border.width: 1
        border.color: root.alpha(root.foreground, 0.2)

        Text {
          id: cancelTxt
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.t("action.cancel", "Cancel") + " (Esc)"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Math.max(10, Style.font.caption - 1)
        }

        MouseArea {
          id: cancelMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.clearCancelled()
        }
      }

      Rectangle {
        implicitWidth: confirmTxt.implicitWidth + Style.space(12)
        implicitHeight: confirmTxt.implicitHeight + Style.space(4)
        radius: Math.min(2, Style.cornerRadius)
        color: root.urgent

        Text {
          id: confirmTxt
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: root.t("action.clearAll", "Clear All") + " (↵)"
          color: "#1a1b26"
          font.family: root.fontFamily
          font.pixelSize: Math.max(10, Style.font.caption - 1)
          font.bold: true
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.clearConfirmed()
        }
      }
    }

    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: 1
      color: root.alpha(root.urgent, 0.35)
    }
  }
}
