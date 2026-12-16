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

  readonly property var barIdentity: hostWidget || root
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.45)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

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
      daemon.refreshSystemdStatus()
      daemon.refresh()
    }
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

  readonly property color badgeColor: {
    if (badgeInfo.tone === "urgent") return root.urgent
    if (badgeInfo.tone === "accent") return root.accent
    return root.dim
  }

  readonly property bool isOnlineDot: {
    if (!daemon || !daemon.daemonConnected || !daemon.paired || daemon.paused) return false
    var st = daemon.status
    return st !== null && (Helpers.isDirectReady(st) || st.connected === true)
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

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: {
        if (root.groupMenuOpen) {
          root.groupMenuOpen = false
        } else if (root.screen !== "main") {
          root.screen = "main"
        } else {
          root.close()
        }
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }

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
          spacing: Style.space(10)

          // ---------- Compact single-row header (macOS-aligned) ----------
          RowLayout {
            width: parent.width
            spacing: Style.space(6)

            // Icon + Group switcher (or app title when unpaired/offline)
            BorderSurface {
              id: groupBtn
              Layout.maximumWidth: Style.space(180)
              implicitWidth: groupBtnRow.implicitWidth + Style.space(10)
              implicitHeight: Style.space(28)
              color: (daemon && daemon.daemonConnected && daemon.paired && (groupMouse.containsMouse || root.groupMenuOpen))
                ? Style.hoverFillFor(root.foreground, root.accent)
                : "transparent"
              borderSpec: root.groupMenuOpen
                ? Border.controlSpec("focus", root.foreground, root.accent)
                : Border.controlSpec("none", root.foreground, root.accent)
              radius: Style.cornerRadius

              RowLayout {
                id: groupBtnRow
                anchors.centerIn: parent
                spacing: Style.space(6)

                AirClipboardIcon {
                  iconSize: Style.space(17)
                  color: (daemon && daemon.hasDirectError) ? root.urgent : ((daemon && daemon.guestActive) ? root.accent : root.foreground)
                  active: daemon ? (daemon.daemonConnected && daemon.paired) : false
                  paused: daemon ? daemon.paused : false
                  guestActive: daemon ? daemon.guestActive : false
                  hasError: daemon ? daemon.hasDirectError : false
                }

                Rectangle {
                  visible: daemon !== null && daemon.daemonConnected && daemon.paired
                  width: Style.space(6)
                  height: Style.space(6)
                  radius: width / 2
                  color: root.isOnlineDot ? root.accent : root.dim
                }

                Text {
                  textFormat: Text.PlainText
                  text: (daemon && daemon.daemonConnected && daemon.paired)
                    ? daemon.activeGroupName
                    : "AirClipboard"
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                  elide: Text.ElideRight
                  Layout.maximumWidth: Style.space(110)
                }

                Text {
                  visible: daemon !== null && daemon.daemonConnected && daemon.paired
                  textFormat: Text.PlainText
                  text: root.groupMenuOpen ? "▴" : "▾"
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              MouseArea {
                id: groupMouse
                anchors.fill: parent
                enabled: daemon !== null && daemon.daemonConnected && daemon.paired
                hoverEnabled: true
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                  root.groupMenuOpen = !root.groupMenuOpen
                }
              }
            }

            // Status pill badge
            Rectangle {
              implicitWidth: badgeText.implicitWidth + Style.space(12)
              implicitHeight: Style.space(20)
              radius: Style.cornerRadius > 0 ? implicitHeight / 2 : 0
              color: root.alpha(root.badgeColor, 0.16)
              border.width: 1
              border.color: root.alpha(root.badgeColor, 0.32)

              Text {
                id: badgeText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.badgeInfo.label
                color: root.badgeColor
                font.family: root.fontFamily
                font.pixelSize: Math.max(10, Style.font.caption - 1)
                font.bold: true
              }
            }

            Item { Layout.fillWidth: true }

            // Pause / Resume compact button
            Button {
              visible: daemon !== null && daemon.daemonConnected && daemon.paired
              text: (daemon && daemon.paused) ? "▶" : "⏸"
              bordered: true
              active: daemon !== null && daemon.paused
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(7)
              verticalPadding: Style.space(4)
              onClicked: if (daemon) daemon.togglePause()
            }

            // Settings button (gear)
            Button {
              text: "⚙"
              bordered: true
              active: root.screen === "settings"
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(7)
              verticalPadding: Style.space(4)
              onClicked: {
                if (root.screen === "settings") {
                  root.screen = "main"
                } else {
                  root.openSettings("general")
                }
              }
            }
          }

          // ---------- Inline collapsible Group Switcher drawer (see GroupSwitcher.qml) ----------
          GroupSwitcher {
            visible: root.groupMenuOpen && daemon !== null && daemon.daemonConnected && daemon.paired
            width: parent.width
            daemon: root.daemon
            strings: root.strings
            foreground: root.foreground
            accent: root.accent
            dim: root.dim
            fontFamily: root.fontFamily
            onClosed: root.groupMenuOpen = false
            onOpenPairRequested: {
              root.screen = "pair"
              if (daemon) daemon.loadPairingURI()
            }
          }

          PanelSeparator {
            width: parent.width
            foreground: root.foreground
          }

          // ---------- Body router ----------
          // 0. Settings sub-screen (accessible in any state)
          SettingsView {
            visible: root.screen === "settings"
            width: parent.width
            daemon: root.daemon
            strings: root.strings
            activeTab: root.settingsTab
            foreground: root.foreground
            accent: root.accent
            urgent: root.urgent
            dim: root.dim
            fontFamily: root.fontFamily
            onTabSelected: function(tab) { root.settingsTab = tab }
            onBackRequested: root.screen = "main"
          }

          // 1. Daemon not running
          Column {
            visible: root.screen !== "settings" && (!daemon || !daemon.daemonConnected)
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

          // 2. Daemon connected, but device not paired yet
          UnpairedView {
            visible: root.screen !== "settings" && daemon !== null && daemon.daemonConnected && !daemon.paired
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
            visible: daemon !== null && daemon.daemonConnected && daemon.paired && root.screen === "main"
            width: parent.width
            daemon: root.daemon
            strings: root.strings
            foreground: root.foreground
            accent: root.accent
            urgent: root.urgent
            dim: root.dim
            fontFamily: root.fontFamily
            onOpenPair: {
              root.groupMenuOpen = false
              root.screen = "pair"
              if (daemon) daemon.loadPairingURI()
            }
            onOpenGuest: {
              root.groupMenuOpen = false
              root.screen = "guest"
              if (daemon) daemon.refreshGuests()
            }
            onOpenSettings: function(tab) {
              root.openSettings(tab)
            }
          }

          // 4. Paired: Pair QR view
          PairView {
            visible: daemon !== null && daemon.daemonConnected && daemon.paired && root.screen === "pair"
            width: parent.width
            daemon: root.daemon
            strings: root.strings
            foreground: root.foreground
            accent: root.accent
            urgent: root.urgent
            dim: root.dim
            fontFamily: root.fontFamily
            onBackRequested: root.screen = "main"
          }

          // 5. Paired: Guest Share view
          GuestView {
            visible: daemon !== null && daemon.daemonConnected && daemon.paired && root.screen === "guest"
            width: parent.width
            daemon: root.daemon
            strings: root.strings
            foreground: root.foreground
            accent: root.accent
            urgent: root.urgent
            dim: root.dim
            fontFamily: root.fontFamily
            onBackRequested: root.screen = "main"
          }
        }
      }
    }
  }
}
