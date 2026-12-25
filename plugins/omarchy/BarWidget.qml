import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Helpers.js" as Helpers

BarWidget {
  id: root
  moduleName: "airclipboard"

  readonly property string pluginDir: {
    var here = Qt.resolvedUrl(".").toString()
    return here.replace(/^file:\/\//, "").replace(/\/$/, "")
  }

  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  function open() {
    Quickshell.execDetached(["omarchy-shell", "-q", "airclipboard.overlay", "close"])
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function togglePanel() {
    Quickshell.execDetached(["omarchy-shell", "-q", "airclipboard.overlay", "close"])
    if (panelLoader.item) panelLoader.item.toggle()
  }

  function openOverlay() {
    if (panelLoader.item) panelLoader.item.close()
    Quickshell.execDetached(["omarchy-shell", "-q", "airclipboard.overlay", "openUnified"])
  }

  function closeOverlay() {
    Quickshell.execDetached(["omarchy-shell", "-q", "airclipboard.overlay", "close"])
  }

  function toggleOverlay() {
    if (panelLoader.item) panelLoader.item.close()
    Quickshell.execDetached(["omarchy-shell", "-q", "airclipboard.overlay", "toggle"])
  }

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
    if ("daemon" in target) target.daemon = daemonClient
    if ("strings" in target) target.strings = strings
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  DaemonClient {
    id: daemonClient
    pluginDir: root.pluginDir
    settings: root.settings
    strings: strings
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  Connections {
    target: panelLoader.item
    ignoreUnknownSignals: true
    function onOpenOverlayRequested() {
      root.openOverlay()
    }
  }

  IpcHandler {
    target: "airclipboard"

    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.togglePanel() }
    function overlay() { root.toggleOverlay() }
    function openOverlay() { root.openOverlay() }
    function closeOverlay() { root.closeOverlay() }
    function push() { daemonClient.pushClipboard() }
    function pull() { daemonClient.pullClipboard() }
    function togglePause() { daemonClient.togglePause() }
  }

  readonly property color iconTint: {
    if (!daemonClient.daemonConnected) return button.foreground
    if (daemonClient.hasDirectError) return Commons.Color.urgent
    if (daemonClient.guestActive) return Commons.Color.accent
    return button.foreground
  }

  readonly property bool isDevBuild: {
    var info = daemonClient.devInfo
    if (info && info.plugin_dev === true) return true
    var ver = (daemonClient.status && daemonClient.status.daemon_version)
      ? String(daemonClient.status.daemon_version)
      : ""
    return ver === "dev" || ver.indexOf("dev+") === 0 || ver.indexOf("dev-") === 0
  }

  readonly property real iconAlpha: {
    if (!daemonClient.daemonConnected || !daemonClient.paired || daemonClient.paused) return 0.45
    var st = daemonClient.status
    if (!st) return 0.45
    if (Helpers.isDirectReady(st) || st.connected === true) return 1.0
    return 0.55
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    active: false

    iconComponent: Component {
      AirClipboardIcon {
        iconSize: Style.bar.iconCanvas
        color: root.iconTint
        opacity: root.iconAlpha
        active: daemonClient.daemonConnected && daemonClient.paired
        paused: daemonClient.paused
        guestActive: daemonClient.guestActive
        hasError: daemonClient.hasDirectError
      }
    }

    tooltipText: {
      var title = root.isDevBuild ? "AirClipboard [DEV]" : "AirClipboard"
      if (!daemonClient.daemonConnected) {
        return title + "\n" + Helpers.neutralizeMarkup(strings.t("tooltip.daemonStopped"))
      }
      if (!daemonClient.paired) {
        return title + "\n" + Helpers.neutralizeMarkup(strings.t("tooltip.unpaired"))
      }
      var badge = Helpers.statusBadgeInfo(daemonClient.status, strings)
      var lines = [title + " · " + Helpers.neutralizeMarkup(badge.label)]
      if (daemonClient.guestActive) {
        lines.push(Helpers.neutralizeMarkup(strings.t("tooltip.guestActive")))
      }
      lines.push(Helpers.neutralizeMarkup(strings.t("tooltip.middleClickHint")))
      return lines.join("\n")
    }

    onPressed: function(b) {
      if (b === Qt.MiddleButton) {
        daemonClient.togglePause()
      } else {
        root.togglePanel()
      }
    }
  }
}
