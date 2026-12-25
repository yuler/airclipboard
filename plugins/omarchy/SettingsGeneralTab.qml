import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Flat General settings tab for SettingsView.qml (behavior toggles, device name, Hyprland Lua snippet, clear history).
Column {
  id: root

  property var daemon: null
  property var strings: null
  property bool showHints: false
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  property bool confirmingClear: false
  property bool shortcutCopied: false
  property int selectedToggle: 0

  readonly property bool inputFocused: deviceNameField.activeFocus
  readonly property string hyprlandSnippet:
    "# SUPER + CTRL + V opens AirClipboard automatically when takeover is ON\n" +
    "o.bind(\"SUPER SHIFT, B\", \"airclipboard push\")"

  LocalClipboardStore {
    id: takeoverStore
    activeWatcher: false
  }

  signal toggleHints()

  spacing: Style.space(6)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  function syncFromStatus() {
    if (!daemon || !daemon.status) return
    deviceNameField.text = String(daemon.status.device_name || "")
  }

  function resetTransient() {
    root.confirmingClear = false
    root.selectedToggle = 0
  }

  function saveDeviceName() {
    var name = deviceNameField.text.trim()
    if (daemon && !daemon.busy && name.length > 0) {
      daemon.updateConfig({ device_name: name })
    }
  }

  function copyBindings() {
    if (!daemon) return
    daemon.copyText(root.hyprlandSnippet)
    root.shortcutCopied = true
    shortcutCopiedTimer.restart()
  }

  function toggleSelectedBehavior() {
    if (selectedToggle === 0) {
      takeoverStore.setTakeoverEnabled(!takeoverStore.takeoverEnabled)
      return
    }
    if (!daemon) return
    if (selectedToggle === 1) {
      daemon.setSystemdEnabled(!daemon.systemdEnabled)
    } else if (selectedToggle === 2 && daemon.daemonConnected && daemon.paired) {
      daemon.updateConfig({ auto_write_clipboard: !daemon.autoWriteClipboard })
    } else if (selectedToggle === 3 && daemon.daemonConnected && daemon.paired) {
      daemon.updateConfig({ auto_broadcast: !daemon.autoBroadcast })
    }
  }

  function handleEscape() {
    if (root.confirmingClear) {
      root.confirmingClear = false
      return true
    }
    return false
  }

  function handleKey(event) {
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var text = String(event.text || "")

    if (root.confirmingClear) {
      if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        root.confirmingClear = false
        if (daemon) daemon.clearHistory()
        return true
      }
      return false
    }

    if (text === "r") {
      if (daemon) {
        if (daemon.daemonConnected) daemon.restartDaemon()
        else daemon.startDaemon()
      }
      return true
    }
    if (text === "c") {
      root.copyBindings()
      return true
    }
    if (shift && event.key === Qt.Key_Delete) {
      if (daemon && daemon.recent.length > 0) root.confirmingClear = true
      return true
    }
    if (event.key === Qt.Key_Down || text === "j") {
      var maxRow = (daemon && daemon.daemonConnected && daemon.paired) ? 3 : 1
      selectedToggle = Math.min(maxRow, selectedToggle + 1)
      return true
    }
    if (event.key === Qt.Key_Up || text === "k") {
      selectedToggle = Math.max(0, selectedToggle - 1)
      return true
    }
    if (event.key === Qt.Key_Space) {
      root.toggleSelectedBehavior()
      return true
    }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      root.saveDeviceName()
      return true
    }
    return false
  }

  Timer {
    id: shortcutCopiedTimer
    interval: 1500
    repeat: false
    onTriggered: root.shortcutCopied = false
  }

  Text {
    width: parent.width
    textFormat: Text.PlainText
    text: root.t("settings.sectionBehavior").toUpperCase()
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Math.max(10, Style.font.caption - 1)
    font.bold: true
    font.letterSpacing: 0.8
  }

  // Row 0: Take over Omarchy system clipboard panel (SUPER + CTRL + V)
  Rectangle {
    width: parent.width
    implicitHeight: rowTakeover.implicitHeight + Style.space(10)
    radius: Math.min(2, Style.cornerRadius)
    color: (root.showHints && root.selectedToggle === 0)
      ? root.alpha(root.accent, 0.16)
      : (mTakeover.containsMouse ? root.alpha(root.foreground, 0.06) : "transparent")

    MouseArea {
      id: mTakeover
      anchors.fill: parent
      hoverEnabled: true
      onEntered: root.selectedToggle = 0
    }

    RowLayout {
      id: rowTakeover
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(6)
      anchors.rightMargin: Style.space(6)
      spacing: Style.space(8)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("settings.takeoverClipboard")
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      ToggleSwitch {
        checked: takeoverStore.takeoverEnabled
        foreground: root.foreground
        accent: root.accent
        onToggled: takeoverStore.setTakeoverEnabled(!takeoverStore.takeoverEnabled)
      }
    }
  }

  // Row 1: Launch at login (systemd)
  Rectangle {
    width: parent.width
    implicitHeight: row0.implicitHeight + Style.space(10)
    radius: Math.min(2, Style.cornerRadius)
    color: (root.showHints && root.selectedToggle === 1)
      ? root.alpha(root.accent, 0.16)
      : (m0.containsMouse ? root.alpha(root.foreground, 0.06) : "transparent")

    MouseArea {
      id: m0
      anchors.fill: parent
      hoverEnabled: true
      onEntered: root.selectedToggle = 1
    }

    RowLayout {
      id: row0
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(6)
      anchors.rightMargin: Style.space(6)
      spacing: Style.space(8)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("settings.launchAtLogin")
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      ToggleSwitch {
        checked: daemon !== null && daemon.systemdEnabled
        busy: daemon !== null && daemon.systemdBusy
        foreground: root.foreground
        accent: root.accent
        onToggled: if (daemon) daemon.setSystemdEnabled(!daemon.systemdEnabled)
      }
    }
  }

  Text {
    visible: daemon !== null && daemon.systemdError !== ""
    width: parent.width
    textFormat: Text.PlainText
    text: daemon ? daemon.systemdError : ""
    color: root.urgent
    font.family: root.fontFamily
    font.pixelSize: Math.max(10, Style.font.caption - 1)
    wrapMode: Text.WordWrap
  }

  // Row 2: Auto-write incoming
  Rectangle {
    visible: daemon !== null && daemon.daemonConnected && daemon.paired
    width: parent.width
    implicitHeight: row1.implicitHeight + Style.space(10)
    radius: Math.min(2, Style.cornerRadius)
    color: (root.showHints && root.selectedToggle === 2)
      ? root.alpha(root.accent, 0.16)
      : (m1.containsMouse ? root.alpha(root.foreground, 0.06) : "transparent")

    MouseArea {
      id: m1
      anchors.fill: parent
      hoverEnabled: true
      onEntered: root.selectedToggle = 2
    }

    RowLayout {
      id: row1
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(6)
      anchors.rightMargin: Style.space(6)
      spacing: Style.space(8)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("settings.autoWriteShort")
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      ToggleSwitch {
        checked: daemon !== null && daemon.autoWriteClipboard
        busy: daemon !== null && daemon.busy
        foreground: root.foreground
        accent: root.accent
        onToggled: if (daemon) daemon.updateConfig({ auto_write_clipboard: !daemon.autoWriteClipboard })
      }
    }
  }

  // Row 3: Auto-broadcast every copy
  Rectangle {
    visible: daemon !== null && daemon.daemonConnected && daemon.paired
    width: parent.width
    implicitHeight: row2.implicitHeight + Style.space(10)
    radius: Math.min(2, Style.cornerRadius)
    color: (root.showHints && root.selectedToggle === 3)
      ? root.alpha(root.accent, 0.16)
      : (m2.containsMouse ? root.alpha(root.foreground, 0.06) : "transparent")

    MouseArea {
      id: m2
      anchors.fill: parent
      hoverEnabled: true
      onEntered: root.selectedToggle = 3
    }

    RowLayout {
      id: row2
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(6)
      anchors.rightMargin: Style.space(6)
      spacing: Style.space(8)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("settings.autoBroadcast")
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      ToggleSwitch {
        checked: daemon !== null && daemon.autoBroadcast
        busy: daemon !== null && daemon.busy
        foreground: root.foreground
        accent: root.accent
        onToggled: if (daemon) daemon.updateConfig({ auto_broadcast: !daemon.autoBroadcast })
      }
    }
  }

  PanelSeparator {
    visible: daemon !== null && daemon.daemonConnected && daemon.paired
    width: parent.width
    foreground: root.foreground
  }

  // Device Name
  Column {
    visible: daemon !== null && daemon.daemonConnected && daemon.paired
    width: parent.width
    spacing: Style.space(5)

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.t("settings.sectionDevice").toUpperCase()
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Style.font.caption - 1)
      font.bold: true
      font.letterSpacing: 0.8
    }

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      TextField {
        id: deviceNameField
        Layout.fillWidth: true
        placeholderText: root.t("settings.deviceNamePlaceholder")
        foreground: root.foreground
        accent: root.accent
        onAccepted: root.saveDeviceName()
      }

      Item {
        implicitWidth: saveDeviceBtn.implicitWidth
        implicitHeight: saveDeviceBtn.implicitHeight

        Button {
          id: saveDeviceBtn
          text: root.t("settings.save")
          bordered: true
          selected: true
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          opacity: (daemon && !daemon.busy && deviceNameField.text.trim().length > 0) ? 1.0 : 0.45
          onClicked: root.saveDeviceName()
        }

        HotkeyBadge {
          label: "↵"
          shown: root.showHints
          mode: "corner"
          accent: root.accent
          fontFamily: root.fontFamily
        }
      }
    }
  }

  // Hyprland Shortcuts (Lua bindings.lua format)
  Column {
    width: parent.width
    spacing: Style.space(5)
    topPadding: Style.space(4)

    RowLayout {
      width: parent.width
      spacing: Style.space(6)

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.t("settings.hyprlandShortcuts").toUpperCase()
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
        font.bold: true
        font.letterSpacing: 0.8
      }

      Item {
        implicitWidth: copyBindRow.implicitWidth + Style.space(8)
        implicitHeight: copyBindRow.implicitHeight + Style.space(4)

        Row {
          id: copyBindRow
          anchors.centerIn: parent
          spacing: Style.space(4)

          SvgIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: "copy"
            size: Style.space(11)
            color: root.accent
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.shortcutCopied ? root.t("action.copied") : root.t("action.copy")
            color: root.accent
            font.family: root.fontFamily
            font.pixelSize: Math.max(10, Style.font.caption - 1)
          }
        }

        HotkeyBadge {
          label: "c"
          shown: root.showHints
          mode: "corner"
          accent: root.accent
          fontFamily: root.fontFamily
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.copyBindings()
        }
      }
    }

    Rectangle {
      width: parent.width
      implicitHeight: codeTxt.implicitHeight + Style.space(12)
      color: Qt.darker(Commons.Color.background, 1.2)
      border.width: 1
      border.color: root.alpha(root.foreground, 0.12)
      radius: Math.min(2, Style.cornerRadius)

      Text {
        id: codeTxt
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Style.space(7)
        textFormat: Text.PlainText
        text: root.hyprlandSnippet
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Math.max(10, Style.font.caption - 1)
        wrapMode: Text.WrapAnywhere
      }
    }
  }

  PanelSeparator {
    width: parent.width
    foreground: root.foreground
  }

  // Inline confirmation bar for Clear All
  RowLayout {
    visible: root.confirmingClear
    width: parent.width
    spacing: Style.space(6)

    Text {
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: root.t("main.clearConfirmAction") + "?"
      color: root.urgent
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
    }

    Button {
      text: root.t("action.cancel")
      bordered: true
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      fontSize: Math.max(10, Style.font.caption - 1)
      horizontalPadding: Style.space(6)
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

  // General footer: Shared history (N), Clear All [Shift+Del], ?
  RowLayout {
    visible: !root.confirmingClear
    width: parent.width
    spacing: Style.space(8)

    Text {
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: strings
        ? strings.t("settings.sharedHistoryCount", "Shared history (%1)").arg(daemon ? daemon.recent.length : 0)
        : ("Shared history (" + (daemon ? daemon.recent.length : 0) + ")")
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }

    Item {
      implicitWidth: clearFootRow.implicitWidth + Style.space(8)
      implicitHeight: clearFootRow.implicitHeight + Style.space(6)
      opacity: (daemon && daemon.recent.length > 0) ? 1.0 : 0.4

      Row {
        id: clearFootRow
        anchors.centerIn: parent
        spacing: Style.space(4)

        SvgIcon {
          anchors.verticalCenter: parent.verticalCenter
          name: "trash"
          size: Style.space(11)
          color: root.urgent
        }

        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.t("action.clearAll")
          color: root.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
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
        anchors.fill: parent
        enabled: daemon !== null && daemon.recent.length > 0
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.confirmingClear = true
      }
    }

    HelpTrigger {
      active: root.showHints
      foreground: root.foreground
      accent: root.accent
      dim: root.dim
      onToggled: root.toggleHints()
    }
  }

  HotkeyTipBar {
    width: parent.width
    shown: root.showHints
    foreground: root.foreground
    accent: root.accent
    dim: root.dim
    fontFamily: root.fontFamily
    hideLabel: root.t("hint.hide")
    leftItems: [
      { key: "↑↓", text: root.t("hint.select") },
      { key: "Space", text: root.t("hint.toggle") }
    ]
  }
}
