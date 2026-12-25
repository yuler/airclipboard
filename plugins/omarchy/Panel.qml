import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers

Panel {
  id: root
  moduleName: "airclipboard"
  ipcTarget: "airclipboard"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  property var daemon: null
  property var strings: null

  // Active sub-screen: "main" | "pair" | "guest" | "settings"
  property string screen: "main"
  property string settingsTab: "general"
  property bool groupMenuOpen: false
  property bool showHints: false

  signal openOverlayRequested()

  readonly property var barIdentity: hostWidget || root
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.45)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property bool isPairedReady: daemon !== null && daemon.daemonConnected && daemon.paired
  readonly property bool anyInputFocused: {
    if (groupSwitcher.inputFocused) return true
    if (settingsView.visible && settingsView.inputFocused) return true
    if (unpairedView.visible && unpairedView.inputFocused) return true
    return false
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function open() {
    root.controller.show()
  }

  function close() {
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function openSettings(tab) {
    root.groupMenuOpen = false
    root.settingsTab = tab || "general"
    root.screen = "settings"
    if (daemon) {
      daemon.configError = ""
      daemon.configSavedNotice = ""
      daemon.relayTestMessage = ""
      daemon.refreshSystemdStatus()
      daemon.refresh()
    }
  }

  function openPair() {
    root.groupMenuOpen = false
    root.screen = "pair"
    if (daemon) daemon.loadPairingURI()
  }

  function openGuest() {
    root.groupMenuOpen = false
    root.screen = "guest"
    if (daemon) daemon.refreshGuests()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  onOpenedChanged: {
    if (root.opened) {
      if (daemon) {
        daemon.refresh()
        daemon.refreshDevInfo()
        if (root.screen === "pair" && daemon.paired) daemon.loadPairingURI()
        if (root.screen === "guest" && daemon.paired) daemon.refreshGuests()
        if (root.screen === "settings") daemon.refreshSystemdStatus()
      }
    } else {
      root.screen = "main"
      root.groupMenuOpen = false
    }
  }

  Connections {
    target: root.daemon
    function onChannelCreated() {
      root.groupMenuOpen = false
      root.screen = "pair"
    }
  }

  readonly property var badgeInfo: {
    if (!daemon || !daemon.daemonConnected) {
      return { label: root.t("status.offline"), tone: "muted" }
    }
    if (!daemon.paired) {
      return { label: root.t("status.unpaired"), tone: "muted" }
    }
    return Helpers.statusBadgeInfo(daemon.status, strings || { t: function(k) { return k } })
  }

  readonly property bool isOnlineDot: {
    if (!isPairedReady || daemon.paused) return false
    var st = daemon.status
    return st !== null && (Helpers.isDirectReady(st) || st.connected === true)
  }

  function _handleKey(event) {
    // Allow text inputs to consume typing normally; Escape still unfocuses them.
    if (root.anyInputFocused) {
      if (event.key === Qt.Key_Escape) {
        keyCatcher.forceActiveFocus()
        if (root.groupMenuOpen && groupSwitcher.hasInlineForm) {
          groupSwitcher.cancelInlineForm()
        }
        event.accepted = true
      }
      return
    }

    var text = String(event.text || "")
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0

    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
      root.switchPanel(shift || event.key === Qt.Key_Backtab ? -1 : 1)
      event.accepted = true
      return
    }

    if (text === "?") {
      root.showHints = !root.showHints
      event.accepted = true
      return
    }

    if (event.key === Qt.Key_Escape) {
      if (root.groupMenuOpen) {
        if (groupSwitcher.hasInlineForm) groupSwitcher.cancelInlineForm()
        else root.groupMenuOpen = false
      } else if (root.screen === "settings") {
        if (!settingsView.handleEscape()) root.screen = "main"
      } else if (root.screen === "pair") {
        if (!pairView.handleEscape()) root.screen = "main"
      } else if (root.screen !== "main") {
        root.screen = "main"
      } else {
        root.close()
      }
      event.accepted = true
      return
    }

    // Sub-screen key dispatch
    if (root.screen === "settings") {
      if (settingsView.handleKey(event)) event.accepted = true
      return
    }
    if (root.screen === "pair") {
      if (pairView.handleKey(event)) event.accepted = true
      return
    }
    if (root.screen === "guest") {
      if (guestView.handleKey(event)) event.accepted = true
      return
    }

    // Main screen shortcuts
    if (text === "s") {
      root.openSettings("general")
      event.accepted = true
      return
    }

    if (!root.isPairedReady) return

    if (root.groupMenuOpen) {
      if (text === "g") {
        root.groupMenuOpen = false
        event.accepted = true
        return
      }
      if (groupSwitcher.handleKey(event)) {
        event.accepted = true
      }
      return
    }

    if (text === "g") {
      root.groupMenuOpen = true
      event.accepted = true
      return
    }
    if (event.key === Qt.Key_Space) {
      daemon.togglePause()
      event.accepted = true
      return
    }
    if (text === "b") {
      if (!daemon.busy) daemon.broadcast()
      event.accepted = true
      return
    }
    if (text === "h") {
      root.openOverlayRequested()
      event.accepted = true
      return
    }
    if (text === "q") {
      root.openPair()
      event.accepted = true
      return
    }
    if (text === "x") {
      root.openGuest()
      event.accepted = true
      return
    }
    if (text >= "1" && text <= "3") {
      var idx = parseInt(text, 10) - 1
      var items = Array.isArray(daemon.recent) ? daemon.recent : []
      if (idx >= 0 && idx < items.length && items[idx] && items[idx].id) {
        daemon.writeRecent(items[idx].id)
        mainView.flashCopied(items[idx].id)
      }
      event.accepted = true
      return
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(368))
    contentHeight: panel.fittedContentHeight(contentCol.implicitHeight, Style.space(620))

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      Keys.priority: Keys.BeforeItem
      Keys.onPressed: function(event) { root._handleKey(event) }

      Flickable {
        id: flickable
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: contentCol
          width: flickable.width
          spacing: Style.space(8)

          // ---------- Flat Main Header (hidden on sub-views which render their own ← header) ----------
          RowLayout {
            visible: root.screen === "main"
            width: parent.width
            spacing: Style.space(6)

            // Group switcher trigger (flat, borderless)
            Item {
              id: groupTrigger
              implicitWidth: groupTriggerRow.implicitWidth + Style.space(6)
              implicitHeight: Style.space(24)
              Layout.maximumWidth: Style.space(180)

              Rectangle {
                anchors.fill: parent
                radius: Math.min(2, Style.cornerRadius)
                color: (root.isPairedReady && (groupMouse.containsMouse || root.groupMenuOpen))
                  ? root.alpha(root.foreground, 0.08)
                  : "transparent"
              }

              RowLayout {
                id: groupTriggerRow
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: Style.space(2)
                spacing: Style.space(6)

                Rectangle {
                  width: Style.space(6)
                  height: Style.space(6)
                  radius: width / 2
                  color: (daemon && daemon.hasDirectError)
                    ? root.urgent
                    : (root.isOnlineDot ? root.accent : root.dim)
                }

                Text {
                  textFormat: Text.PlainText
                  text: root.isPairedReady ? daemon.activeGroupName : "AirClipboard"
                  color: root.groupMenuOpen ? root.accent : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                  elide: Text.ElideRight
                  Layout.maximumWidth: Style.space(126)
                }

                SvgIcon {
                  visible: root.isPairedReady
                  name: root.groupMenuOpen ? "chevron-up" : "chevron-down"
                  size: Style.space(11)
                  color: root.groupMenuOpen ? root.accent : root.dim
                }
              }

              HotkeyBadge {
                label: "g"
                shown: root.showHints && root.isPairedReady
                mode: "corner"
                accent: root.accent
                fontFamily: root.fontFamily
              }

              MouseArea {
                id: groupMouse
                anchors.fill: parent
                enabled: root.isPairedReady
                hoverEnabled: true
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.groupMenuOpen = !root.groupMenuOpen
              }
            }

            // Inline status label (flat, no pill box)
            Text {
              textFormat: Text.PlainText
              text: root.groupMenuOpen
                ? ("· " + root.t("group.switchHeader"))
                : ("· " + root.badgeInfo.label)
              color: (daemon && daemon.hasDirectError) ? root.urgent : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
              Layout.fillWidth: true
            }

            // Pause / Resume flat icon button
            Item {
              visible: root.isPairedReady
              implicitWidth: Style.space(24)
              implicitHeight: Style.space(24)

              Rectangle {
                anchors.fill: parent
                radius: Math.min(2, Style.cornerRadius)
                color: (daemon && daemon.paused)
                  ? root.alpha(root.accent, 0.18)
                  : (pauseMouse.containsMouse ? root.alpha(root.foreground, 0.08) : "transparent")
              }

              SvgIcon {
                anchors.centerIn: parent
                name: (daemon && daemon.paused) ? "play" : "pause"
                size: Style.space(12)
                color: (daemon && daemon.paused) ? root.accent : (pauseMouse.containsMouse ? root.foreground : root.dim)
              }

              HotkeyBadge {
                label: "␣"
                shown: root.showHints
                mode: "corner"
                accent: root.accent
                fontFamily: root.fontFamily
              }

              MouseArea {
                id: pauseMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (daemon) daemon.togglePause()
              }
            }

            // Settings flat icon button
            Item {
              implicitWidth: Style.space(24)
              implicitHeight: Style.space(24)

              Rectangle {
                anchors.fill: parent
                radius: Math.min(2, Style.cornerRadius)
                color: settingsMouse.containsMouse ? root.alpha(root.foreground, 0.08) : "transparent"
              }

              SvgIcon {
                anchors.centerIn: parent
                name: "settings"
                size: Style.space(12)
                color: settingsMouse.containsMouse ? root.foreground : root.dim
              }

              HotkeyBadge {
                label: "s"
                shown: root.showHints
                mode: "corner"
                accent: root.accent
                fontFamily: root.fontFamily
              }

              MouseArea {
                id: settingsMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openSettings("general")
              }
            }
          }

          PanelSeparator {
            visible: root.screen === "main"
            width: parent.width
            foreground: root.foreground
          }

          // ---------- Local Dev Status Strip moved to bottom-right BuildVersionBadge ----------

          // ---------- Inline flat Group Switcher ----------
          GroupSwitcher {
            id: groupSwitcher
            visible: root.screen === "main" && root.groupMenuOpen && root.isPairedReady
            width: parent.width
            daemon: root.daemon
            strings: root.strings
            showHints: root.showHints
            foreground: root.foreground
            accent: root.accent
            dim: root.dim
            fontFamily: root.fontFamily
            onClosed: root.groupMenuOpen = false
          }

          // ---------- Body router ----------
          // 0. Settings sub-screen
          SettingsView {
            id: settingsView
            visible: root.screen === "settings"
            width: parent.width
            daemon: root.daemon
            strings: root.strings
            activeTab: root.settingsTab
            showHints: root.showHints
            foreground: root.foreground
            accent: root.accent
            urgent: root.urgent
            dim: root.dim
            fontFamily: root.fontFamily
            onTabSelected: function(tab) { root.settingsTab = tab }
            onBackRequested: root.screen = "main"
            onToggleHints: root.showHints = !root.showHints
          }

          // 1. Daemon not running (flat)
          Column {
            visible: root.screen === "main" && (!daemon || !daemon.daemonConnected)
            width: parent.width
            spacing: Style.space(10)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.t("disconnected.body")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.WordWrap
            }

            Button {
              width: parent.width
              text: root.t("action.startDaemon")
              bordered: true
              selected: true
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              onClicked: if (daemon) daemon.startDaemon()
            }
          }

          // 2. Daemon connected, unpaired (flat)
          UnpairedView {
            id: unpairedView
            visible: root.screen === "main" && daemon !== null && daemon.daemonConnected && !daemon.paired
            width: parent.width
            daemon: root.daemon
            strings: root.strings
            foreground: root.foreground
            accent: root.accent
            urgent: root.urgent
            dim: root.dim
            fontFamily: root.fontFamily
          }

          // 3. Paired: Main view
          MainView {
            id: mainView
            visible: root.isPairedReady && root.screen === "main"
            width: parent.width
            daemon: root.daemon
            strings: root.strings
            showHints: root.showHints
            dimmed: root.groupMenuOpen
            foreground: root.foreground
            accent: root.accent
            urgent: root.urgent
            dim: root.dim
            fontFamily: root.fontFamily
            onOpenPair: root.openPair()
            onOpenGuest: root.openGuest()
            onOpenSettings: function(tab) { root.openSettings(tab) }
            onOpenOverlay: root.openOverlayRequested()
            onToggleHints: root.showHints = !root.showHints
          }

          // 4. Paired: Pair QR view
          PairView {
            id: pairView
            visible: root.isPairedReady && root.screen === "pair"
            width: parent.width
            daemon: root.daemon
            strings: root.strings
            showHints: root.showHints
            foreground: root.foreground
            accent: root.accent
            urgent: root.urgent
            dim: root.dim
            fontFamily: root.fontFamily
            onBackRequested: root.screen = "main"
            onToggleHints: root.showHints = !root.showHints
          }

          // 5. Paired: Guest Share view
          GuestView {
            id: guestView
            visible: root.isPairedReady && root.screen === "guest"
            width: parent.width
            daemon: root.daemon
            strings: root.strings
            showHints: root.showHints
            foreground: root.foreground
            accent: root.accent
            urgent: root.urgent
            dim: root.dim
            fontFamily: root.fontFamily
            onBackRequested: root.screen = "main"
            onToggleHints: root.showHints = !root.showHints
          }

          // Bottom-right unified DEV / Version badge
          Item {
            visible: panelVersionBadge.visible
            width: parent.width
            height: visible ? (panelVersionBadge.implicitHeight + Style.space(4)) : 0

            BuildVersionBadge {
              id: panelVersionBadge
              anchors.right: parent.right
              anchors.bottom: parent.bottom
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
      }
    }
  }
}
