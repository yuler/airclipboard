import QtQuick
import Quickshell
import Quickshell.Io
import "UnifiedHistory.js" as UnifiedHistory

// Manages Omarchy's local clipboard-history.json, wl-paste capture watcher,
// AirClipboard local pins, takeover toggle state, and native paste/open actions.
Item {
  id: root

  readonly property string homeDir: Quickshell.env("HOME")
  readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  readonly property string historyPath: homeDir + "/.local/state/omarchy/clipboard-history.json"
  readonly property string stateDir: homeDir + "/.local/state/airclipboard"
  readonly property string pinsPath: stateDir + "/pinned-history.json"
  readonly property string takeoverPath: stateDir + "/omarchy-takeover.json"
  readonly property string captureScript: omarchyPath + "/shell/plugins/clipboard/capture.sh"

  property bool activeWatcher: false
  property bool takeoverEnabled: true
  property int historyLimit: 500
  property var localHistory: []
  property var pinnedList: []

  function reloadAll() {
    historyFile.reload()
    pinsFile.reload()
    takeoverFile.reload()
  }

  function _saveLocalHistory() {
    historyFile.setText(JSON.stringify(root.localHistory.slice(0, root.historyLimit), null, 2) + "\n")
  }

  function _savePins() {
    Quickshell.execDetached(["mkdir", "-p", root.stateDir])
    pinsFile.setText(JSON.stringify(root.pinnedList, null, 2) + "\n")
  }

  function setTakeoverEnabled(enabled) {
    var next = !!enabled
    root.takeoverEnabled = next
    Quickshell.execDetached(["mkdir", "-p", root.stateDir])
    takeoverFile.setText(JSON.stringify({ enabled: next }, null, 2) + "\n")
    // Do not re-enable omarchy.clipboard here. Omarchy treats enabling the
    // cloned source as "restore the original", which replaces this plugin's
    // bar entry with omarchy.clipboard and unloads AirClipboard. Native mode
    // is served by the embedded Clipboard.qml inside ClipboardOverlay, and
    // uninstall restores omarchy.clipboard.
  }

  function addCapturedJson(line) {
    var raw = String(line || "").trim()
    if (!raw) return
    try {
      var parsed = JSON.parse(raw)
      var normalized = UnifiedHistory.normalizeLocalEntry(parsed)
      if (!normalized) return
      root.localHistory = UnifiedHistory.addLocalEntry(root.localHistory, normalized, root.historyLimit)
      root._saveLocalHistory()
    } catch (e) {}
  }

  function removeLocalIndex(index) {
    if (index < 0 || index >= root.localHistory.length) return
    root.localHistory = UnifiedHistory.removeLocalIndex(root.localHistory, index)
    root._saveLocalHistory()
  }

  function removePinByKey(key) {
    var k = String(key || "")
    if (!k) return
    var next = []
    var changed = false
    for (var i = 0; i < root.pinnedList.length; i++) {
      if (String(root.pinnedList[i].key) === k) {
        changed = true
        continue
      }
      next.push(root.pinnedList[i])
    }
    if (changed) {
      root.pinnedList = next
      root._savePins()
    }
  }

  function clearLocalHistory() {
    root.localHistory = []
    root._saveLocalHistory()
    if (root.pinnedList.length > 0) {
      root.pinnedList = []
      root._savePins()
    }
  }

  function togglePin(item) {
    if (!item) return false
    var key = UnifiedHistory.entryKeyFromItem(item)
    if (!key) return false
    var next = []
    var removed = false
    for (var i = 0; i < root.pinnedList.length; i++) {
      if (String(root.pinnedList[i].key) === key) {
        removed = true
        continue
      }
      next.push(root.pinnedList[i])
    }
    if (!removed) {
      next.unshift({
        key: key,
        pinnedAt: Math.floor(Date.now() / 1000),
        snapshot: {
          kind: item.kind || "text",
          text: item.text || "",
          mime: item.mime || "",
          local_path: item.local_path || item.saved_path || "",
          saved_path: item.saved_path || item.local_path || "",
          filename: item.filename || "",
          source: item.source || "local",
          direction: item.direction || "local",
          sender: item.sender || "",
          route: item.route || "",
          ts: item.ts || 0
        }
      })
    }
    root.pinnedList = next
    root._savePins()
    return !removed
  }

  // Paste (Enter) or Copy-only (Ctrl+C) using Omarchy's native paste helpers
  // so Enter injects Shift+Insert into the previously focused window.
  function pasteItem(item, copyOnly, daemon) {
    if (!item) return
    var kind = String(item.kind || "text")
    var localIdx = (item.localIndex !== undefined && item.localIndex !== null) ? Number(item.localIndex) : -1

    if (kind === "image") {
      var imgPath = String(item.local_path || item.saved_path || "")
      var mime = String(item.mime || "image/png")
      if (imgPath) {
        var imgArgs = [root.omarchyPath + "/bin/omarchy-clipboard-paste-file"]
        if (copyOnly) imgArgs.push("--copy-only")
        imgArgs.push(mime, imgPath)
        Quickshell.execDetached(imgArgs)
        return
      }
    }

    if (kind === "file" || (item.batch_id && Array.isArray(item._items))) {
      if (daemon) {
        if (item.batch_id && Array.isArray(item._items)) {
          daemon.writeBatchToClipboard(item.batch_id)
        } else if (item.id) {
          daemon.writeRecent(item.id)
        }
      }
      if (!copyOnly) {
        Quickshell.execDetached(["sh", "-c", "sleep 0.15 && wtype -M shift -k Insert -m shift 2>/dev/null || true"])
      }
      return
    }

    if (localIdx >= 0) {
      var idxArgs = [root.omarchyPath + "/bin/omarchy-clipboard-paste-text"]
      if (copyOnly) idxArgs.push("--copy-only")
      else idxArgs.push("--shift-insert")
      idxArgs.push("--history-index", String(localIdx))
      Quickshell.execDetached(idxArgs)
      return
    }

    var text = String(item.text || "")
    if (text.length > 0) {
      var txtArgs = [root.omarchyPath + "/bin/omarchy-clipboard-paste-text"]
      if (copyOnly) txtArgs.push("--copy-only")
      else txtArgs.push("--shift-insert")
      txtArgs.push(text)
      Quickshell.execDetached(txtArgs)
    } else if (daemon && item.id) {
      daemon.writeRecent(item.id)
    }
  }

  function openItem(item) {
    if (!item) return
    var kind = String(item.kind || "text")
    // Handle images directly via xdg-open (avoids omarchy-clipboard-open passing
    // unsupported --notify flag to newer omasnap builds).
    if (kind === "image") {
      var imgPath = String(item.saved_path || item.local_path || "")
      if (imgPath) Quickshell.execDetached(["xdg-open", imgPath])
      return
    }
    if (kind === "file") {
      var filePath = String(item.saved_path || item.local_path || "")
      if (filePath) Quickshell.execDetached(["xdg-open", filePath])
      return
    }
    var localIdx = (item.localIndex !== undefined && item.localIndex !== null) ? Number(item.localIndex) : -1
    if (localIdx >= 0) {
      Quickshell.execDetached([root.omarchyPath + "/bin/omarchy-clipboard-open", "--history-index", String(localIdx)])
      return
    }
    var text = String(item.text || "")
    var fileUri = UnifiedHistory.decodeFileUri(text)
    if (fileUri) {
      Quickshell.execDetached(["xdg-open", fileUri])
      return
    }
    var url = UnifiedHistory.extractUrl(text)
    if (url) {
      Quickshell.execDetached(["omarchy-launch-browser", url])
      return
    }
    if (text) {
      Quickshell.execDetached([
        "sh", "-c",
        "dir=\"${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/clipboard-open\"; mkdir -p \"$dir\"; " +
        "f=$(mktemp --tmpdir=\"$dir\" clipboard.XXXXXX.txt); printf '%s' \"$1\" > \"$f\"; exec omarchy-launch-editor \"$f\"",
        "--", text
      ])
    }
  }

  FileView {
    id: historyFile
    path: root.historyPath
    watchChanges: true
    onLoaded: root.localHistory = UnifiedHistory.parseLocalHistory(text())
    onFileChanged: reload()
    onLoadFailed: root.localHistory = []
  }

  FileView {
    id: pinsFile
    path: root.pinsPath
    watchChanges: true
    onLoaded: root.pinnedList = UnifiedHistory.parsePinnedList(text())
    onFileChanged: reload()
    onLoadFailed: root.pinnedList = []
  }

  FileView {
    id: takeoverFile
    path: root.takeoverPath
    watchChanges: true
    onLoaded: {
      try {
        var parsed = JSON.parse(String(text() || "{}"))
        if (parsed && typeof parsed.enabled === "boolean") {
          root.takeoverEnabled = parsed.enabled
        }
      } catch (e) {}
    }
    onFileChanged: reload()
    onLoadFailed: root.takeoverEnabled = true
  }

  // Only run wl-paste capture when this instance is the active overlay host
  // and takeover is enabled (when takeover is off, native omarchy.clipboard owns capture).
  Process {
    id: clipboardWatcher
    running: root.activeWatcher && root.takeoverEnabled
    command: ["wl-paste", "--no-newline", "--watch", root.captureScript]
    stdout: SplitParser {
      onRead: function(line) { root.addCapturedJson(line) }
    }
    onExited: {
      if (root.activeWatcher && root.takeoverEnabled) watcherRestart.restart()
    }
  }

  Timer {
    id: watcherRestart
    interval: 1500
    repeat: false
    onTriggered: {
      if (root.activeWatcher && root.takeoverEnabled && !clipboardWatcher.running) {
        clipboardWatcher.running = true
      }
    }
  }
}
