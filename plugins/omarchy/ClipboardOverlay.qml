import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// Overlay entry point for Omarchy Shell (clonedFrom: "omarchy.clipboard").
// Loaded with keepLoaded: true so SUPER + CTRL + V routes here directly and
// local clipboard capture stays active when takeover is enabled.
Item {
  id: root

  readonly property string pluginDir: {
    var here = Qt.resolvedUrl(".").toString()
    return here.replace(/^file:\/\//, "").replace(/\/$/, "")
  }

  property bool opened: false

  // Keep the built-in clipboard disabled while this clone is loaded, including
  // after an upgrade that never re-enabled the plugin. Enabling omarchy.clipboard
  // would restore it over AirClipboard's bar entry.
  Component.onCompleted: {
    Quickshell.execDetached(["omarchy-shell", "-q", "shell", "setPluginEnabled", "omarchy.clipboard", "false"])
  }

  function open(payloadJson) {
    if (!localStore.takeoverEnabled) {
      if (nativeLoader.item && typeof nativeLoader.item.open === "function") {
        nativeLoader.item.open(payloadJson || "{}")
      }
      return
    }
    root.opened = true
    unifiedOverlay.open()
  }

  function close() {
    if (nativeLoader.item && typeof nativeLoader.item.close === "function") {
      nativeLoader.item.close()
    }
    root.opened = false
    unifiedOverlay.close()
  }

  function toggle() {
    if (!localStore.takeoverEnabled) {
      if (nativeLoader.item && typeof nativeLoader.item.toggle === "function") {
        nativeLoader.item.toggle()
      }
      return
    }
    if (unifiedOverlay.shown) root.close()
    else root.open("{}")
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  DaemonClient {
    id: daemonClient
    pluginDir: root.pluginDir
    strings: strings
  }

  LocalClipboardStore {
    id: localStore
    activeWatcher: true
  }

  HistoryOverlay {
    id: unifiedOverlay
    daemon: daemonClient
    localStore: localStore
    strings: strings
    onShownChanged: {
      if (!shown) root.opened = false
    }
  }

  // When user disables takeover in Settings, delegate seamlessly to Omarchy's
  // built-in Clipboard.qml without needing a shell restart.
  Loader {
    id: nativeLoader
    active: !localStore.takeoverEnabled
    source: active ? ("file://" + localStore.omarchyPath + "/shell/plugins/clipboard/Clipboard.qml") : ""
  }

  IpcHandler {
    target: "airclipboard.overlay"

    function open() { root.open("{}") }
    function close() { root.close() }
    function toggle() { root.toggle() }
    function openUnified() {
      root.opened = true
      unifiedOverlay.open()
    }
  }
}
