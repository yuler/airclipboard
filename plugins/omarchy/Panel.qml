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

  // Active sub-screen when paired: "main" | "pair" | "guest"
  property string screen: "main"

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
      }
    } else {
      root.screen = "main"
    }
  }

  Connections {
    target: root.daemon
    function onChannelCreated() {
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

  readonly property string heroMeta: {
    if (!daemon || !daemon.daemonConnected) return root.t("hero.daemonStopped")
    if (!daemon.paired) return root.t("hero.notPaired")
    var name = daemon.status && daemon.status.device_name ? String(daemon.status.device_name) : ""
    return name || root.badgeInfo.label
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(contentCol.implicitHeight, Style.space(620))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: {
        if (root.screen !== "main") {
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
          spacing: Style.space(12)

          // ---------- Hero header ----------
          PanelHero {
            width: parent.width
            title: "AirClipboard"
            meta: root.heroMeta
            detail: root.badgeInfo.label
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconComponent: Component {
              AirClipboardIcon {
                iconSize: Style.font.display
                color: (daemon && daemon.hasDirectError) ? root.urgent : ((daemon && daemon.guestActive) ? root.accent : root.foreground)
                active: daemon ? (daemon.daemonConnected && daemon.paired) : false
                paused: daemon ? daemon.paused : false
                guestActive: daemon ? daemon.guestActive : false
                hasError: daemon ? daemon.hasDirectError : false
              }
            }
            trailingControl: Component {
              Button {
                visible: daemon !== null && daemon.daemonConnected && daemon.paired
                text: (daemon && daemon.paused) ? root.t("action.resume") : root.t("action.pause")
                bordered: true
                active: daemon !== null && daemon.paused
                foreground: root.foreground
                accent: root.accent
                fontFamily: root.fontFamily
                fontSize: Style.font.caption
                horizontalPadding: Style.space(10)
                verticalPadding: Style.space(5)
                onClicked: if (daemon) daemon.togglePause()
              }
            }
          }

          PanelSeparator {
            width: parent.width
            foreground: root.foreground
          }

          // ---------- Body router ----------
          // 1. Daemon not running
          Column {
            visible: !daemon || !daemon.daemonConnected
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
            visible: daemon !== null && daemon.daemonConnected && !daemon.paired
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
              root.screen = "pair"
              if (daemon) daemon.loadPairingURI()
            }
            onOpenGuest: {
              root.screen = "guest"
              if (daemon) daemon.refreshGuests()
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
