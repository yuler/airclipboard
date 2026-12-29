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
  readonly property string pluginDir: Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property string historyPath: homeDir + "/.local/state/omarchy/clipboard-history.json"
  readonly property string stateDir: homeDir + "/.local/state/airclipboard"
  readonly property string pinsPath: stateDir + "/pinned-history.json"
  readonly property string takeoverPath: stateDir + "/omarchy-takeover.json"
  readonly property string captureScript: omarchyPath + "/shell/plugins/clipboard/capture.sh"
  readonly property string fileCaptureScript: pluginDir + "/file_capture.py"

  property bool activeWatcher: false
  property bool takeoverEnabled: true
  readonly property bool watchersActive: activeWatcher && takeoverEnabled
  property int historyLimit: 500
  property var localHistory: []
  property var pinnedList: []
  property var _recentFilePaths: ({})

  function startWatchers() {
    if (!root.watchersActive) return
    watcherRestart.stop()
    textWatcher.running = false
    imageWatcher.running = false
    fileWatcher.running = false
    currentCaptureProc.running = false
    initWatchersProc.running = false
    initWatchersProc.running = true
  }

  function stopWatchers() {
    watcherRestart.stop()
    initWatchersProc.running = false
    currentCaptureProc.running = false
    textWatcher.running = false
    imageWatcher.running = false
    fileWatcher.running = false
  }

  Component.onCompleted: {
    if (root.watchersActive) root.startWatchers()
  }

  onWatchersActiveChanged: {
    if (root.watchersActive) root.startWatchers()
    else root.stopWatchers()
  }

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

  function _rememberFilePath(path) {
    var now = Date.now()
    var next = {}
    for (var k in root._recentFilePaths) {
      if (now - root._recentFilePaths[k] < 2500) next[k] = root._recentFilePaths[k]
    }
    next[path] = now
    next["file://" + path] = now
    root._recentFilePaths = next
  }

  function _isRecentFilePathToken(token) {
    var trimmed = String(token || "").trim()
    if (!trimmed) return false
    var now = Date.now()
    var ts = root._recentFilePaths[trimmed]
    if (ts && (now - ts) < 2500) return true
    var decoded = UnifiedHistory.decodeFileUri(trimmed)
    if (decoded && root._recentFilePaths[decoded] && (now - root._recentFilePaths[decoded]) < 2500) {
      return true
    }
    return false
  }

  // True when the text is one recently captured file path, or a newline-separated
  // list of them (file managers expose every copied path as plain text).
  function _isRecentFilePathText(text) {
    var trimmed = String(text || "").trim()
    if (!trimmed) return false
    if (root._isRecentFilePathToken(trimmed)) return true
    var lines = trimmed.split(/\r?\n/)
    if (lines.length < 2) return false
    var saw = false
    for (var i = 0; i < lines.length; i++) {
      var line = String(lines[i] || "").trim()
      if (!line) continue
      saw = true
      if (!root._isRecentFilePathToken(line)) return false
    }
    return saw
  }

  function addCapturedJson(line) {
    var raw = String(line || "").trim()
    if (!raw) return
    try {
      var parsed = JSON.parse(raw)
      var normalized = UnifiedHistory.normalizeLocalEntry(parsed)
      if (!normalized) return
      if (normalized.type === "text" && root._isRecentFilePathText(normalized.text)) {
        return
      }
      if (normalized.type === "file") {
        root._rememberFilePath(normalized.path)
        // If textWatcher fired milliseconds before fileWatcher with the raw file path,
        // drop that duplicate text entry from the top of localHistory.
        var pruned = []
        for (var i = 0; i < root.localHistory.length; i++) {
          var e = root.localHistory[i]
          if (i < 3 && e && e.type === "text") {
            var et = String(e.text || "").trim()
            if (root._isRecentFilePathText(et)) {
              continue
            }
          }
          pruned.push(e)
        }
        root.localHistory = UnifiedHistory.addLocalEntry(pruned, normalized, root.historyLimit)
        root._saveLocalHistory()
        return
      }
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
      var injectPaste = function() {
        if (!copyOnly) {
          Quickshell.execDetached(["sh", "-c", "sleep 0.15 && wtype -M shift -k Insert -m shift 2>/dev/null || true"])
        }
      }
      if (daemon && item.batch_id && Array.isArray(item._items)) {
        daemon.writeBatchToClipboard(item.batch_id, function(ok) {
          if (ok) injectPaste()
        })
        return
      }
      if (daemon && item.id) {
        daemon.writeRecent(item.id, function(ok) {
          if (ok) injectPaste()
        })
        return
      }
      var localFilePath = String(item.local_path || item.saved_path || "")
      if (localFilePath) {
        writeLocalFileUris([localFilePath], injectPaste)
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
    atomicWrites: true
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

  function writeLocalFileUris(paths, onDone) {
    if (!Array.isArray(paths) || paths.length === 0) return
    writeFileUriProc._pendingCallback = onDone || null
    writeFileUriProc._pendingPayload = JSON.stringify({ paths: paths })
    writeFileUriProc.running = false
    writeFileUriProc.stdinEnabled = true
    writeFileUriProc.running = true
    writeFileUriProc.write(writeFileUriProc._pendingPayload + "\n")
    writeFileUriProc.stdinEnabled = false
  }

  function saveFileToDownloads(srcPath, filename, onDone) {
    var p = String(srcPath || "").trim()
    if (!p) {
      if (typeof onDone === "function") onDone(false, "", "missing file path")
      return
    }
    saveDownloadsProc._pendingCallback = onDone || null
    saveDownloadsProc.command = ["python3", "-u", root.fileCaptureScript, "save-downloads", p, String(filename || "")]
    saveDownloadsProc.running = false
    saveDownloadsProc.running = true
  }

  Process {
    id: writeFileUriProc
    property var _pendingCallback: null
    property string _pendingPayload: ""
    command: ["python3", "-u", root.fileCaptureScript, "write-uri-list"]
    stdinEnabled: true
    running: false
    onExited: function(exitCode) {
      var cb = _pendingCallback
      _pendingCallback = null
      if (exitCode === 0 && typeof cb === "function") cb()
    }
  }

  Process {
    id: saveDownloadsProc
    property var _pendingCallback: null
    command: ["python3", "-u", root.fileCaptureScript, "save-downloads"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var cb = saveDownloadsProc._pendingCallback
        saveDownloadsProc._pendingCallback = null
        if (typeof cb !== "function") return
        try {
          var parsed = JSON.parse(String(text || "{}"))
          cb(parsed.ok === true, String(parsed.path || ""), String(parsed.error || ""))
        } catch (e) {
          cb(false, "", "save failed")
        }
      }
    }
  }

  // Reap watchers left behind by a previous shell instance, snapshot the
  // current clipboard once, then run separate text, image/png, and text/uri-list
  // watchers so screenshots and file manager copies are captured reliably.
  Process {
    id: initWatchersProc
    command: ["sh", "-c", "pkill -f 'wl-paste .*--watch .*/shell/plugins/clipboard/capture\\.sh' 2>/dev/null || true; pkill -f 'wl-paste .*--watch .*file_capture\\.py' 2>/dev/null || true"]
    onExited: {
      if (!root.watchersActive) return
      currentCaptureProc.running = true
      textWatcher.running = true
      imageWatcher.running = true
      fileWatcher.running = true
    }
  }

  Process {
    id: currentCaptureProc
    command: [root.captureScript]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.addCapturedJson(text)
    }
  }

  Process {
    id: textWatcher
    command: ["setpriv", "--pdeathsig", "TERM", "wl-paste", "--type", "text", "--watch", root.captureScript, "text"]
    stdout: SplitParser {
      onRead: function(line) { root.addCapturedJson(line) }
    }
    onExited: {
      if (root.watchersActive) watcherRestart.restart()
    }
  }

  Process {
    id: imageWatcher
    command: ["setpriv", "--pdeathsig", "TERM", "wl-paste", "--type", "image/png", "--watch", root.captureScript, "image/png"]
    stdout: SplitParser {
      onRead: function(line) { root.addCapturedJson(line) }
    }
    onExited: {
      if (root.watchersActive) watcherRestart.restart()
    }
  }

  Process {
    id: fileWatcher
    command: ["setpriv", "--pdeathsig", "TERM", "wl-paste", "--type", "text/uri-list", "--watch", "python3", "-u", root.fileCaptureScript, "capture-uri-list"]
    stdout: SplitParser {
      onRead: function(line) { root.addCapturedJson(line) }
    }
    onExited: {
      if (root.watchersActive) watcherRestart.restart()
    }
  }

  Timer {
    id: watcherRestart
    interval: 1500
    repeat: false
    onTriggered: {
      if (!root.watchersActive) return
      if (!textWatcher.running) textWatcher.running = true
      if (!imageWatcher.running) imageWatcher.running = true
      if (!fileWatcher.running) fileWatcher.running = true
    }
  }
}
