import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers

// Global centered split-pane Shared History Overlay matching prototypes/04-omarchy-redesign/screens/02-history-overlay.js.
OverlayWindow {
  id: root

  property var bar: null
  property var daemon: null
  property var strings: null

  property string filterMode: "all" // "all" | "received" | "sent"
  property string query: ""
  property int selectedIndex: 0
  property bool showHints: false
  property bool confirmingClear: false
  property bool rebroadcastSent: false

  readonly property color foreground: Commons.Color.menu.text
  readonly property color surface: Commons.Color.menu.background
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.45)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  function open() {
    root.query = ""
    root.filterMode = "all"
    root.selectedIndex = 0
    root.confirmingClear = false
    root.rebroadcastSent = false
    if (daemon) daemon.refresh()
    root.shown = true
    Qt.callLater(function() {
      searchInput.text = ""
      searchInput.forceActiveFocus()
    })
  }

  function close() {
    root.confirmingClear = false
    root.shown = false
  }

  readonly property var allItems: (daemon && Array.isArray(daemon.recent)) ? daemon.recent : []
  readonly property int receivedCount: {
    var n = 0
    for (var i = 0; i < allItems.length; i++) {
      if (String(allItems[i].direction || "") !== "sent") n++
    }
    return n
  }
  readonly property int sentCount: allItems.length - receivedCount

  readonly property var filteredItems: {
    var q = root.query.trim().toLowerCase()
    var out = []
    for (var i = 0; i < allItems.length; i++) {
      var item = allItems[i]
      if (!item) continue
      var isSent = String(item.direction || "") === "sent"
      if (root.filterMode === "received" && isSent) continue
      if (root.filterMode === "sent" && !isSent) continue
      if (q !== "") {
        var hay = (
          String(item.text || "") + " " +
          String(item.sender || "") + " " +
          String(item.filename || "") + " " +
          String(item.kind || "") + " " +
          String(item.mime || "")
        ).toLowerCase()
        if (hay.indexOf(q) === -1) continue
      }
      out.push(item)
    }
    return Helpers.groupRecentWithBatches(out)
  }

  readonly property var currentItem: (selectedIndex >= 0 && selectedIndex < filteredItems.length)
    ? filteredItems[selectedIndex]
    : null

  onFilteredItemsChanged: {
    if (filteredItems.length === 0) selectedIndex = 0
    else if (selectedIndex >= filteredItems.length) selectedIndex = filteredItems.length - 1
  }

  Timer {
    id: rebroadcastTimer
    interval: 1500
    repeat: false
    onTriggered: root.rebroadcastSent = false
  }

  function cycleFilter() {
    if (filterMode === "all") filterMode = "received"
    else if (filterMode === "received") filterMode = "sent"
    else filterMode = "all"
    selectedIndex = 0
  }

  function moveSelection(delta) {
    if (filteredItems.length === 0) return
    var next = selectedIndex + delta
    if (next < 0) next = 0
    if (next >= filteredItems.length) next = filteredItems.length - 1
    selectedIndex = next
    listPane.ensureVisible(selectedIndex)
  }

  function copySelectedAndClose() {
    if (!currentItem || !daemon) return
    if (Helpers.isBatchEntry(currentItem)) {
      daemon.writeBatchToClipboard(currentItem.batch_id)
    } else if (currentItem.id) {
      daemon.writeRecent(currentItem.id)
    } else if (currentItem.text) {
      daemon.copyText(currentItem.text)
    }
    root.close()
  }

  function saveSelectedBatch() {
    if (!currentItem || !daemon || !Helpers.isBatchEntry(currentItem)) return
    daemon.saveBatch(currentItem.batch_id, "")
  }

  function rebroadcastSelected() {
    if (!currentItem || !daemon || daemon.busy) return
    var onDone = function(ok) {
      if (ok) {
        root.rebroadcastSent = true
        rebroadcastTimer.restart()
      }
    }
    if (currentItem.id) {
      daemon.rebroadcastRecent(currentItem.id, onDone)
    } else {
      daemon.broadcastText(currentItem.text || "", onDone)
    }
  }

  function deleteSelected() {
    if (!currentItem || !daemon || !currentItem.id) return
    daemon.deleteRecent(currentItem.id)
  }

  function _handleKey(event) {
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var text = String(event.text || "")

    // Inline clear confirmation mode
    if (root.confirmingClear) {
      if (event.key === Qt.Key_Escape) {
        root.confirmingClear = false
        event.accepted = true
        return
      }
      if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        root.confirmingClear = false
        if (daemon) daemon.clearHistory()
        event.accepted = true
        return
      }
    }

    // Keys that always work regardless of search focus
    if (event.key === Qt.Key_Down) {
      moveSelection(1); event.accepted = true; return
    }
    if (event.key === Qt.Key_Up) {
      moveSelection(-1); event.accepted = true; return
    }
    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      cycleFilter(); event.accepted = true; return
    }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      copySelectedAndClose(); event.accepted = true; return
    }
    if (shift && event.key === Qt.Key_Delete) {
      if (allItems.length > 0) root.confirmingClear = true
      event.accepted = true; return
    }
    if (event.key === Qt.Key_Escape) {
      if (searchInput.activeFocus && root.query.length > 0) {
        searchInput.text = ""
        root.query = ""
        overlayFocus.forceActiveFocus()
      } else if (searchInput.activeFocus) {
        root.close()
      } else {
        root.close()
      }
      event.accepted = true; return
    }

    // Allow ? to toggle hints when search is empty or not focused
    if (text === "?" && (!searchInput.activeFocus || root.query === "")) {
      root.showHints = !root.showHints
      event.accepted = true
      return
    }

    // If search input is focused, let normal typing go to the input
    if (searchInput.activeFocus) return

    // List-mode single-key shortcuts
    if (text === "/") {
      searchInput.forceActiveFocus(); event.accepted = true; return
    }
    if (text === "j") {
      moveSelection(1); event.accepted = true; return
    }
    if (text === "k") {
      moveSelection(-1); event.accepted = true; return
    }
    if (text === "b") {
      rebroadcastSelected(); event.accepted = true; return
    }
    if (text === "d") {
      deleteSelected(); event.accepted = true; return
    }
    if (text >= "1" && text <= "9") {
      var idx = parseInt(text, 10) - 1
      if (idx >= 0 && idx < filteredItems.length) {
        selectedIndex = idx
        listPane.ensureVisible(selectedIndex)
      }
      event.accepted = true; return
    }
  }

  // Fullscreen scrim + click outside to close
  Rectangle {
    id: overlayFocus
    anchors.fill: parent
    color: Commons.Color.menu.scrim
    focus: true
    Keys.priority: Keys.BeforeItem
    Keys.onPressed: function(event) { root._handleKey(event) }

    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }

    // Centered modal container
    Rectangle {
      id: modal
      anchors.centerIn: parent
      width: Math.min(Style.space(720), Math.max(Style.space(480), parent.width - Style.space(48)))
      height: Math.min(modalCol.implicitHeight, parent.height - Style.space(64))
      color: root.surface
      border.width: 2
      border.color: root.accent
      radius: Math.min(2, Style.cornerRadius)
      clip: true

      // Eat clicks inside the modal so scrim doesn't close it
      MouseArea {
        anchors.fill: parent
        onClicked: overlayFocus.forceActiveFocus()
      }

      Column {
        id: modalCol
        width: parent.width
        spacing: 0

        // ---------- Search header ----------
        Rectangle {
          width: parent.width
          height: Style.space(42)
          color: Qt.darker(root.surface, 1.15)

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(14)
            anchors.rightMargin: Style.space(14)
            spacing: Style.space(8)

            SvgIcon {
              name: "search"
              size: Style.space(13)
              color: root.accent
            }

            Item {
              Layout.fillWidth: true
              Layout.fillHeight: true

              Text {
                visible: searchInput.text.length === 0
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.t("overlay.searchPlaceholder")
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }

              TextInput {
                id: searchInput
                anchors.fill: parent
                verticalAlignment: TextInput.AlignVCenter
                color: root.foreground
                selectionColor: root.alpha(root.accent, 0.35)
                selectedTextColor: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                clip: true
                onTextChanged: {
                  root.query = text
                  root.selectedIndex = 0
                }
              }
            }

            Text {
              textFormat: Text.PlainText
              text: (daemon ? daemon.activeGroupName : "Default") + " · " +
                (strings
                  ? strings.t("main.itemsCount", "%1 items").arg(root.allItems.length)
                  : (root.allItems.length + " items"))
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Math.max(10, Style.font.caption - 1)
            }
          }

          HotkeyBadge {
            label: "/"
            shown: root.showHints
            mode: "row"
            accent: root.accent
            fontFamily: root.fontFamily
            anchors.topMargin: Style.space(3)
            anchors.rightMargin: Style.space(6)
          }

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: root.alpha(root.foreground, 0.12)
          }
        }

        // ---------- Filter chips + Clear group ----------
        Rectangle {
          width: parent.width
          height: Style.space(34)
          color: "transparent"

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(14)
            anchors.rightMargin: Style.space(14)
            spacing: Style.space(6)

            Item {
              implicitWidth: chipsRow.implicitWidth
              implicitHeight: chipsRow.implicitHeight

              Row {
                id: chipsRow
                spacing: Style.space(6)

                Repeater {
                  model: [
                    { key: "all", label: root.t("overlay.filterAll") + " (" + root.allItems.length + ")" },
                    { key: "received", label: root.t("overlay.filterReceived") + " (" + root.receivedCount + ")" },
                    { key: "sent", label: root.t("overlay.filterSent") + " (" + root.sentCount + ")" }
                  ]

                  Rectangle {
                    required property var modelData
                    readonly property bool isOn: root.filterMode === modelData.key
                    implicitWidth: chipTxt.implicitWidth + Style.space(16)
                    implicitHeight: chipTxt.implicitHeight + Style.space(6)
                    radius: Math.min(2, Style.cornerRadius)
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
                      font.pixelSize: Style.font.caption
                      font.bold: parent.isOn
                    }

                    MouseArea {
                      id: chipMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: {
                        root.filterMode = modelData.key
                        root.selectedIndex = 0
                        overlayFocus.forceActiveFocus()
                      }
                    }
                  }
                }
              }

              HotkeyBadge {
                label: "Tab"
                shown: root.showHints
                mode: "corner"
                accent: root.accent
                fontFamily: root.fontFamily
              }
            }

            Item { Layout.fillWidth: true }

            Item {
              visible: root.allItems.length > 0 && !root.confirmingClear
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
                  text: root.t("overlay.clearGroup")
                  color: root.urgent
                  font.family: root.fontFamily
                  font.pixelSize: Math.max(10, Style.font.caption - 1)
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
                onClicked: root.confirmingClear = true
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

        // ---------- Inline Clear Group Confirmation ----------
        Rectangle {
          visible: root.confirmingClear
          width: parent.width
          height: Style.space(36)
          color: root.alpha(root.urgent, 0.12)

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(14)
            anchors.rightMargin: Style.space(14)
            spacing: Style.space(8)

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.t("main.clearConfirmBody")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Math.max(10, Style.font.caption - 1)
              elide: Text.ElideRight
            }

            Button {
              text: root.t("action.cancel")
              bordered: true
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Math.max(10, Style.font.caption - 1)
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(3)
              onClicked: root.confirmingClear = false
            }

            Button {
              text: root.t("action.clearAll")
              bordered: true
              selected: true
              foreground: root.urgent
              accent: root.urgent
              fontFamily: root.fontFamily
              fontSize: Math.max(10, Style.font.caption - 1)
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(3)
              onClicked: {
                root.confirmingClear = false
                if (daemon) daemon.clearHistory()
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

        // ---------- Split Pane: Left 44% List | Right 56% Full Preview ----------
        Row {
          width: parent.width
          height: Style.space(300)

          // Left pane: Scrollable list (see HistoryListPane.qml)
          HistoryListPane {
            id: listPane
            width: Math.round(parent.width * 0.44)
            height: parent.height
            daemon: root.daemon
            strings: root.strings
            items: root.filteredItems
            selectedIndex: root.selectedIndex
            query: root.query
            showHints: root.showHints
            foreground: root.foreground
            accent: root.accent
            dim: root.dim
            fontFamily: root.fontFamily
            onItemSelected: function(idx) {
              root.selectedIndex = idx
              overlayFocus.forceActiveFocus()
            }
            onItemActivated: function(idx) {
              root.selectedIndex = idx
              root.copySelectedAndClose()
            }
          }

          // Right pane: Full-text preview + actions (see HistoryPreviewPane.qml)
          HistoryPreviewPane {
            width: parent.width - Math.round(parent.width * 0.44)
            height: parent.height
            daemon: root.daemon
            strings: root.strings
            currentItem: root.currentItem
            showHints: root.showHints
            rebroadcastSent: root.rebroadcastSent
            foreground: root.foreground
            surface: root.surface
            accent: root.accent
            urgent: root.urgent
            dim: root.dim
            fontFamily: root.fontFamily
            onCopyRequested: root.copySelectedAndClose()
            onRebroadcastRequested: root.rebroadcastSelected()
            onDeleteRequested: root.deleteSelected()
            onToggleHints: root.showHints = !root.showHints
          }
        }

        // ---------- Bottom navigation-only tip bar (? ON) ----------
        HotkeyTipBar {
          width: parent.width
          shown: root.showHints
          foreground: root.foreground
          accent: root.accent
          dim: root.dim
          fontFamily: root.fontFamily
          hideLabel: root.t("hint.hide")
          leftItems: [
            { key: "↑↓/jk", text: root.t("hint.move") },
            { key: "Esc", text: root.t("hint.close") }
          ]
        }
      }
    }
  }
}
