import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers
import "UnifiedHistory.js" as UnifiedHistory

// Global centered split-pane Unified Clipboard Overlay (takeover of omarchy.clipboard).
OverlayWindow {
  id: root

  property var bar: null
  property var daemon: null
  property var localStore: null
  property var strings: null

  property string filterMode: "all" // "all" | "local" | "received" | "sent"
  property string query: ""
  property int selectedIndex: 0
  property string focusPane: "list" // "list" | "actions"
  property int focusedActionIndex: 0
  property bool showHints: false
  property bool confirmingClear: false
  property bool pushSent: false
  property bool guestLoading: false
  property var guestSession: null
  property string guestError: ""
  property bool guestUrlCopied: false
  property bool fileDownloading: false
  property string fileDownloadError: ""
  property string fileSavedNotice: ""

  readonly property color foreground: Commons.Color.menu.text
  readonly property color surface: Commons.Color.menu.background
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property color warningColor: "#e0af68"
  readonly property color dim: Qt.darker(foreground, 1.45)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property bool syncReady: daemon !== null && daemon.daemonConnected === true && daemon.paired === true

  function t(key, fallback) {
    if (!strings) return fallback || key
    var val = strings.t(key)
    return (val && val !== key) ? val : (fallback || key)
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  function resetGuestSheet() {
    root.guestLoading = false
    root.guestSession = null
    root.guestError = ""
    root.guestUrlCopied = false
    root.fileDownloadError = ""
    root.fileSavedNotice = ""
  }

  function open() {
    root.query = ""
    root.filterMode = "all"
    root.selectedIndex = 0
    root.focusPane = "list"
    root.focusedActionIndex = 0
    root.confirmingClear = false
    root.pushSent = false
    root.resetGuestSheet()
    if (localStore) localStore.reloadAll()
    if (daemon && daemon.daemonConnected) daemon.refresh()
    root.shown = true
    Qt.callLater(function() {
      searchInput.text = ""
      overlayFocus.forceActiveFocus()
    })
  }

  function close() {
    root.confirmingClear = false
    root.resetGuestSheet()
    root.shown = false
  }

  readonly property var syncedGrouped: (daemon && daemon.daemonConnected && Array.isArray(daemon.recent))
    ? Helpers.groupRecentWithBatches(daemon.recent)
    : []

  readonly property var allItems: UnifiedHistory.mergeUnified(
    localStore ? localStore.localHistory : [],
    syncedGrouped,
    localStore ? localStore.pinnedList : []
  )

  readonly property int localCount: {
    var n = 0
    for (var i = 0; i < allItems.length; i++) {
      if (String(allItems[i].direction || "local") === "local") n++
    }
    return n
  }
  readonly property int receivedCount: {
    var n = 0
    for (var i = 0; i < allItems.length; i++) {
      if (String(allItems[i].direction || "") === "received") n++
    }
    return n
  }
  readonly property int sentCount: {
    var n = 0
    for (var i = 0; i < allItems.length; i++) {
      if (String(allItems[i].direction || "") === "sent") n++
    }
    return n
  }

  readonly property var filteredItems: {
    var q = root.query.trim().toLowerCase()
    var out = []
    for (var i = 0; i < allItems.length; i++) {
      var item = allItems[i]
      if (!item) continue
      var dir = String(item.direction || "local")
      if (root.filterMode === "local" && dir !== "local") continue
      if (root.filterMode === "received" && dir !== "received") continue
      if (root.filterMode === "sent" && dir !== "sent") continue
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
    return out
  }

  readonly property var currentItem: (selectedIndex >= 0 && selectedIndex < filteredItems.length)
    ? filteredItems[selectedIndex]
    : null

  onSelectedIndexChanged: root.resetGuestSheet()

  onFilteredItemsChanged: {
    if (filteredItems.length === 0) selectedIndex = 0
    else if (selectedIndex >= filteredItems.length) selectedIndex = filteredItems.length - 1
  }

  Timer {
    id: pushSentTimer
    interval: 1500
    repeat: false
    onTriggered: root.pushSent = false
  }

  Timer {
    id: guestCopiedTimer
    interval: 1500
    repeat: false
    onTriggered: root.guestUrlCopied = false
  }

  Timer {
    id: fileSavedTimer
    interval: 1800
    repeat: false
    onTriggered: root.fileSavedNotice = ""
  }

  function cycleFilter() {
    if (filterMode === "all") filterMode = "local"
    else if (filterMode === "local") filterMode = "received"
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

  function pasteSelectedAndClose() {
    if (!currentItem) return
    var item = currentItem
    root.close()
    if (localStore) {
      localStore.pasteItem(item, false, daemon)
    } else if (daemon && item.text) {
      daemon.copyText(item.text)
    }
  }

  function copySelectedAndClose() {
    if (!currentItem) return
    var item = currentItem
    root.close()
    if (localStore) {
      localStore.pasteItem(item, true, daemon)
    } else if (daemon && item.text) {
      daemon.copyText(item.text)
    }
  }

  function pushSelected() {
    if (!currentItem || !syncReady || !daemon || daemon.busy) return
    var onDone = function(ok) {
      if (ok) {
        root.pushSent = true
        pushSentTimer.restart()
      }
    }
    // Synced item with daemon ID -> rebroadcast directly
    if (currentItem.id) {
      if (Helpers.needsLANDownload(currentItem)) return
      daemon.rebroadcastRecent(currentItem.id, onDone)
      return
    }
    // Local file / video -> silent file push with metadata
    if (Helpers.isFileItem(currentItem)) {
      if (Helpers.isOversizedForBroadcast(currentItem)) return
      var fPath = String(currentItem.local_path || currentItem.saved_path || "")
      if (fPath) {
        daemon.broadcastFile(fPath, {
          mime: currentItem.mime || "",
          filename: currentItem.filename || "",
          width: currentItem.width || 0,
          height: currentItem.height || 0,
          duration: currentItem.duration || 0,
          thumbnail: currentItem.thumbnail || ""
        }, onDone)
        return
      }
    }
    // Local image -> silent image push (does not touch clipboard)
    if (Helpers.isImageItem(currentItem)) {
      var imgPath = String(currentItem.local_path || currentItem.saved_path || "")
      if (imgPath) {
        daemon.broadcastImage(imgPath, currentItem.mime || "image/png", onDone)
        return
      }
    }
    // Local file:// URI -> silent file push
    var fileUri = UnifiedHistory.decodeFileUri(currentItem.text || "")
    if (fileUri) {
      daemon.broadcastFile(fileUri, onDone)
      return
    }
    // Local text -> silent text push
    daemon.broadcastText(currentItem.text || "", onDone)
  }

  function openSelected() {
    if (!currentItem || !localStore) return
    if (Helpers.needsLANDownload(currentItem)) {
      downloadSelected()
      return
    }
    var item = currentItem
    root.close()
    localStore.openItem(item)
  }

  function downloadSelected() {
    if (!currentItem || !currentItem.id || !daemon || root.fileDownloading) return
    root.fileDownloading = true
    root.fileDownloadError = ""
    daemon.downloadRecent(currentItem.id, function(ok, savedPath, err) {
      root.fileDownloading = false
      if (!ok) {
        root.fileDownloadError = err || "Download failed"
      }
    })
  }

  function saveSelectedToDownloads() {
    if (!currentItem || !localStore) return
    var srcPath = String(currentItem.saved_path || currentItem.local_path || "")
    if (!srcPath) return
    localStore.saveFileToDownloads(srcPath, currentItem.filename || "", function(ok, destPath, err) {
      if (ok) {
        root.fileSavedNotice = destPath || "Saved"
        fileSavedTimer.restart()
      } else {
        root.fileDownloadError = err || "Save failed"
      }
    })
  }

  function guestShareSelected() {
    if (!currentItem || !syncReady || !daemon) return
    if (Helpers.isImageItem(currentItem) || Helpers.isFileItem(currentItem) || Helpers.isBatchEntry(currentItem)) return
    var text = String(currentItem.text || "")
    if (!text) return
    root.guestLoading = true
    root.guestSession = null
    root.guestError = ""
    root.guestUrlCopied = false
    daemon.createGuestForText(text, function(ok, session, err) {
      root.guestLoading = false
      if (ok && session) {
        root.guestSession = session
      } else {
        root.guestError = err || "Failed to create guest share"
      }
    })
  }

  function copyGuestUrl() {
    if (!root.guestSession || !root.guestSession.guest_url) return
    var url = String(root.guestSession.guest_url)
    if (daemon) daemon.copyText(url)
    else if (localStore) localStore.pasteItem({ kind: "text", text: url, localIndex: -1 }, true, null)
    root.guestUrlCopied = true
    guestCopiedTimer.restart()
  }

  function togglePinSelected() {
    if (!currentItem || !localStore) return
    localStore.togglePin(currentItem)
  }

  function deleteSelected() {
    if (!currentItem) return
    var item = currentItem
    // Dual-source delete: remove from both local history/pins and daemon synced history
    if (localStore) {
      if (item.localIndex !== undefined && Number(item.localIndex) >= 0) {
        localStore.removeLocalIndex(Number(item.localIndex))
      }
      if (item._entryKey) {
        localStore.removePinByKey(item._entryKey)
      }
    }
    if (daemon && daemon.daemonConnected && item.id) {
      daemon.deleteRecent(item.id)
    }
  }

  function clearAllBoth() {
    if (localStore) localStore.clearLocalHistory()
    if (daemon && daemon.daemonConnected) daemon.clearHistory()
  }

  function triggerFocusedAction() {
    if (!currentItem) return
    if (root.focusedActionIndex === 0) pasteSelectedAndClose()
    else if (root.focusedActionIndex === 1) copySelectedAndClose()
    else if (root.focusedActionIndex === 2) pushSelected()
    else if (root.focusedActionIndex === 3) openSelected()
    else if (root.focusedActionIndex === 4) guestShareSelected()
    else if (root.focusedActionIndex === 5) togglePinSelected()
    else if (root.focusedActionIndex === 6) deleteSelected()
  }

  function _handleKey(event) {
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var text = String(event.text || "")
    var lower = text.toLowerCase()

    // Inline Guest QR sheet active
    if (root.guestLoading || root.guestSession !== null || root.guestError !== "") {
      if (event.key === Qt.Key_Escape) {
        root.resetGuestSheet()
        event.accepted = true
        return
      }
      if ((ctrl && event.key === Qt.Key_C) || lower === "c") {
        root.copyGuestUrl()
        event.accepted = true
        return
      }
    }

    // Inline clear confirmation mode
    if (root.confirmingClear) {
      if (event.key === Qt.Key_Escape) {
        root.confirmingClear = false
        event.accepted = true
        return
      }
      if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        root.confirmingClear = false
        root.clearAllBoth()
        event.accepted = true
        return
      }
    }

    // Ctrl+C always copies selected item (when search has no selection)
    if (ctrl && event.key === Qt.Key_C && (!searchInput.activeFocus || searchInput.selectedText.length === 0)) {
      copySelectedAndClose()
      event.accepted = true
      return
    }

    // Keys that always work regardless of search focus
    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      cycleFilter(); event.accepted = true; return
    }
    if (shift && event.key === Qt.Key_Delete) {
      if (allItems.length > 0) root.confirmingClear = true
      event.accepted = true; return
    }

    // Search input mode
    if (searchInput.activeFocus) {
      if (event.key === Qt.Key_Down) {
        root.focusPane = "list"
        overlayFocus.forceActiveFocus()
        event.accepted = true; return
      }
      if (event.key === Qt.Key_Up) {
        moveSelection(-1); event.accepted = true; return
      }
      if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        pasteSelectedAndClose(); event.accepted = true; return
      }
      if (event.key === Qt.Key_Escape) {
        if (root.query.length > 0) {
          searchInput.text = ""
          root.query = ""
        }
        root.focusPane = "list"
        overlayFocus.forceActiveFocus()
        event.accepted = true; return
      }
      if (text === "?" && root.query === "") {
        root.showHints = !root.showHints
        event.accepted = true; return
      }
      return
    }

    // Navigation & action mode (default)
    if (event.key === Qt.Key_Escape) {
      root.close(); event.accepted = true; return
    }
    if (event.key === Qt.Key_Down || text === "j") {
      moveSelection(1); event.accepted = true; return
    }
    if (event.key === Qt.Key_Up || text === "k") {
      moveSelection(-1); event.accepted = true; return
    }
    if (event.key === Qt.Key_Right || text === "l") {
      if (root.focusPane === "list") {
        if (currentItem) {
          root.focusPane = "actions"
          root.focusedActionIndex = 0
        }
      } else if (root.focusedActionIndex < 6) {
        root.focusedActionIndex++
      }
      event.accepted = true; return
    }
    if (event.key === Qt.Key_Left || text === "h") {
      if (root.focusPane === "actions") {
        if (root.focusedActionIndex > 0) root.focusedActionIndex--
        else root.focusPane = "list"
      }
      event.accepted = true; return
    }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || (root.focusPane === "actions" && event.key === Qt.Key_Space)) {
      if (root.focusPane === "actions") triggerFocusedAction()
      else pasteSelectedAndClose()
      event.accepted = true; return
    }
    if (text === "?") {
      root.showHints = !root.showHints
      event.accepted = true; return
    }
    if (text === "/") {
      root.focusPane = "list"
      searchInput.forceActiveFocus()
      event.accepted = true; return
    }
    if (lower === "c") {
      copySelectedAndClose(); event.accepted = true; return
    }
    if (lower === "b" || lower === "r") {
      pushSelected(); event.accepted = true; return
    }
    if (lower === "o") {
      openSelected(); event.accepted = true; return
    }
    if (lower === "g") {
      guestShareSelected(); event.accepted = true; return
    }
    if (lower === "p") {
      togglePinSelected(); event.accepted = true; return
    }
    if (lower === "d" || event.key === Qt.Key_Delete) {
      deleteSelected(); event.accepted = true; return
    }
    if (text === "1") {
      root.filterMode = "all"; root.selectedIndex = 0; event.accepted = true; return
    }
    if (text === "2") {
      root.filterMode = "local"; root.selectedIndex = 0; event.accepted = true; return
    }
    if (text === "3") {
      root.filterMode = "received"; root.selectedIndex = 0; event.accepted = true; return
    }
    if (text === "4") {
      root.filterMode = "sent"; root.selectedIndex = 0; event.accepted = true; return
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

    // Centered modal container (Omarchy native clipboard proportions: ~920×580)
    Rectangle {
      id: modal
      readonly property int borderPx: 2
      anchors.centerIn: parent
      width: Math.min(Style.space(920), Math.max(Style.space(640), parent.width - Style.space(48)))
      height: Math.min(modalCol.implicitHeight + borderPx * 2, parent.height - Style.space(48))
      color: root.surface
      radius: Math.min(2, Style.cornerRadius)
      clip: true

      // Eat clicks inside the modal so scrim doesn't close it
      MouseArea {
        anchors.fill: parent
        onClicked: overlayFocus.forceActiveFocus()
      }

      Column {
        id: modalCol
        x: modal.borderPx
        y: modal.borderPx
        width: parent.width - modal.borderPx * 2
        spacing: 0

        // ---------- Search header ----------
        Rectangle {
          width: parent.width
          height: Style.space(48)
          color: Qt.darker(root.surface, 1.15)

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(16)
            anchors.rightMargin: Style.space(16)
            spacing: Style.space(10)

            SvgIcon {
              name: "search"
              size: Style.space(15)
              color: root.accent
            }

            Item {
              Layout.fillWidth: true
              Layout.fillHeight: true

              Text {
                visible: searchInput.text.length === 0
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.t("overlay.unifiedSearchPlaceholder", "Filter clipboard history…")
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
              }

              TextInput {
                id: searchInput
                anchors.fill: parent
                verticalAlignment: TextInput.AlignVCenter
                color: root.foreground
                selectionColor: root.alpha(root.accent, 0.35)
                selectedTextColor: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                clip: true
                onTextChanged: {
                  root.query = text
                  root.selectedIndex = 0
                }
              }
            }

            // Graceful offline/unpaired badge
            Rectangle {
              visible: !root.syncReady
              implicitWidth: offlineTxt.implicitWidth + Style.space(10)
              implicitHeight: offlineTxt.implicitHeight + Style.space(4)
              radius: Math.min(2, Style.cornerRadius)
              color: root.alpha(root.warningColor, 0.14)

              Text {
                id: offlineTxt
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: (daemon && daemon.daemonConnected)
                  ? root.t("overlay.unpairedLocalOnly", "Unpaired · Local only")
                  : root.t("overlay.offlineLocalOnly", "Offline · Local only")
                color: root.warningColor
                font.family: root.fontFamily
                font.pixelSize: Math.max(9, Style.font.caption - 2)
              }
            }

            Text {
              textFormat: Text.PlainText
              text: (root.syncReady && daemon ? (daemon.activeGroupName + " · ") : "") +
                (strings
                  ? strings.t("main.itemsCount", "%1 items").arg(root.allItems.length)
                  : (root.allItems.length + " items"))
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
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

        // ---------- Filter chips + Clear all + Inline confirmation ----------
        HistoryFilterBar {
          width: parent.width
          strings: root.strings
          filterMode: root.filterMode
          allCount: root.allItems.length
          localCount: root.localCount
          receivedCount: root.receivedCount
          sentCount: root.sentCount
          syncReady: root.syncReady
          showHints: root.showHints
          confirmingClear: root.confirmingClear
          foreground: root.foreground
          accent: root.accent
          urgent: root.urgent
          dim: root.dim
          fontFamily: root.fontFamily
          onFilterSelected: function(mode) {
            root.filterMode = mode
            root.selectedIndex = 0
            root.focusPane = "list"
            overlayFocus.forceActiveFocus()
          }
          onClearRequested: root.confirmingClear = true
          onClearCancelled: root.confirmingClear = false
          onClearConfirmed: {
            root.confirmingClear = false
            root.clearAllBoth()
          }
        }

        // ---------- Split Pane: Left 44% List | Right 56% Preview + Actions ----------
        Row {
          width: parent.width
          height: Style.space(456)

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
            warningColor: root.warningColor
            dim: root.dim
            fontFamily: root.fontFamily
            onItemSelected: function(idx) {
              root.selectedIndex = idx
              root.focusPane = "list"
              overlayFocus.forceActiveFocus()
            }
            onItemActivated: function(idx) {
              root.selectedIndex = idx
              root.pasteSelectedAndClose()
            }
          }

          HistoryPreviewPane {
            width: parent.width - Math.round(parent.width * 0.44)
            height: parent.height
            daemon: root.daemon
            strings: root.strings
            currentItem: root.currentItem
            syncReady: root.syncReady
            showHints: root.showHints
            pushSent: root.pushSent
            guestLoading: root.guestLoading
            guestSession: root.guestSession
            guestError: root.guestError
            guestUrlCopied: root.guestUrlCopied
            fileDownloading: root.fileDownloading
            fileDownloadError: root.fileDownloadError
            fileSavedNotice: root.fileSavedNotice
            focusPane: root.focusPane
            focusedActionIndex: root.focusedActionIndex
            searchFocused: searchInput.activeFocus
            foreground: root.foreground
            surface: root.surface
            accent: root.accent
            urgent: root.urgent
            warningColor: root.warningColor
            dim: root.dim
            fontFamily: root.fontFamily
            onPasteRequested: root.pasteSelectedAndClose()
            onCopyRequested: root.copySelectedAndClose()
            onPushRequested: root.pushSelected()
            onOpenRequested: root.openSelected()
            onDownloadRequested: root.downloadSelected()
            onSaveRequested: root.saveSelectedToDownloads()
            onGuestRequested: root.guestShareSelected()
            onGuestCopyRequested: root.copyGuestUrl()
            onGuestCloseRequested: root.resetGuestSheet()
            onPinRequested: root.togglePinSelected()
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
          hideLabel: root.t("hint.hide", "Hide")
          leftItems: [
            { key: "↑↓←→/hjkl", text: root.t("hint.move", "Move") },
            { key: "↵", text: root.t("action.paste", "Paste") },
            { key: "Esc", text: root.t("hint.close", "Close") }
          ]
        }

        // ---------- Compact bottom footer with unified DEV / Version badge ----------
        Rectangle {
          visible: overlayVersionBadge.visible
          width: parent.width
          height: visible ? Style.space(28) : 0
          color: Qt.darker(root.surface, 1.12)

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 1
            color: root.alpha(root.foreground, 0.10)
          }

          BuildVersionBadge {
            id: overlayVersionBadge
            anchors.right: parent.right
            anchors.rightMargin: Style.space(14)
            anchors.verticalCenter: parent.verticalCenter
            daemon: root.daemon
            strings: root.strings
            foreground: root.foreground
            accent: root.accent
            urgent: root.urgent
            dim: root.dim
            fontFamily: root.fontFamily
          }
        }
      }

      // Topmost crisp border overlay — guarantees uniform 2px frame around header + body
      Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: modal.borderPx
        border.color: root.accent
        radius: modal.radius
        z: 20
      }
    }
  }
}
