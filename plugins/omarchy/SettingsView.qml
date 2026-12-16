import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Column {
  id: root

  property var daemon: null
  property var strings: null
  property string activeTab: "general"
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  property bool fieldsLoaded: false
  property bool confirmingClear: false
  property bool shortcutCopied: false

  Timer {
    id: shortcutCopiedTimer
    interval: 1500
    repeat: false
    onTriggered: root.shortcutCopied = false
  }

  signal tabSelected(string tab)
  signal backRequested()

  spacing: Style.space(10)

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  function syncFields(force) {
    if (!daemon || !daemon.status) return
    if (!force && root.fieldsLoaded) return
    deviceNameField.text = String(daemon.status.device_name || "")
    networkTab.syncFromStatus()
    root.fieldsLoaded = true
  }

  onVisibleChanged: {
    if (visible) {
      root.confirmingClear = false
      syncFields(true)
      if (daemon) daemon.refreshSystemdStatus()
    } else {
      root.fieldsLoaded = false
    }
  }

  Connections {
    target: root.daemon
    function onStateUpdated() {
      if (root.visible && !root.fieldsLoaded) {
        root.syncFields(true)
      }
    }
  }

  // ---------- Sub-screen header ----------
  RowLayout {
    width: parent.width
    spacing: Style.space(8)

    IconButton {
      iconName: "arrow-left"
      iconSize: Style.space(12)
      text: root.t("action.back")
      bordered: true
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      fontSize: Style.font.caption
      horizontalPadding: Style.space(8)
      verticalPadding: Style.space(4)
      onClicked: root.backRequested()
    }

    Text {
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: root.t("settings.title")
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      font.bold: true
      horizontalAlignment: Text.AlignRight
    }
  }

  // ---------- Tab bar: General / Network ----------
  RowLayout {
    width: parent.width
    spacing: Style.space(6)

    Button {
      Layout.fillWidth: true
      text: root.t("settings.tabGeneral")
      bordered: true
      selected: root.activeTab === "general"
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      fontSize: Style.font.caption
      onClicked: root.tabSelected("general")
    }

    Button {
      Layout.fillWidth: true
      text: root.t("settings.tabNetwork")
      bordered: true
      selected: root.activeTab === "network"
      foreground: root.foreground
      accent: root.accent
      fontFamily: root.fontFamily
      fontSize: Style.font.caption
      onClicked: root.tabSelected("network")
    }
  }

  // ---------- Shared Daemon Status Bar ----------
  BorderSurface {
    width: parent.width
    implicitHeight: daemonBarRow.implicitHeight + Style.space(14)
    color: root.alpha(root.foreground, 0.04)
    borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
    radius: Style.cornerRadius

    RowLayout {
      id: daemonBarRow
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.margins: Style.space(8)
      spacing: Style.space(8)

      Rectangle {
        width: Style.space(8)
        height: Style.space(8)
        radius: width / 2
        color: (daemon && daemon.daemonConnected) ? root.accent : root.urgent
      }

      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: (daemon && daemon.daemonConnected)
          ? root.t("settings.daemonRunning")
          : root.t("settings.daemonStopped")
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      Button {
        text: (daemon && daemon.daemonConnected)
          ? root.t("settings.restartDaemon")
          : root.t("action.startDaemon")
        bordered: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        onClicked: {
          if (!daemon) return
          if (daemon.daemonConnected) daemon.restartDaemon()
          else daemon.startDaemon()
        }
      }
    }
  }

  // ======================== GENERAL TAB ========================
  Column {
    visible: root.activeTab === "general"
    width: parent.width
    spacing: Style.space(10)

    // Startup (systemd)
    Column {
      width: parent.width
      spacing: Style.space(6)

      PanelSectionHeader {
        width: parent.width
        text: root.t("settings.sectionStartup")
        foreground: root.foreground
        fontFamily: root.fontFamily
      }

      BorderSurface {
        width: parent.width
        implicitHeight: startupCol.implicitHeight + Style.space(14)
        color: root.alpha(root.foreground, 0.04)
        borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
        radius: Style.cornerRadius

        Column {
          id: startupCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.margins: Style.space(8)
          spacing: Style.space(6)

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.t("settings.launchAtLogin")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            ToggleSwitch {
              checked: daemon !== null && daemon.systemdEnabled
              busy: daemon !== null && daemon.systemdBusy
              foreground: root.foreground
              accent: root.accent
              onToggled: if (daemon) daemon.setSystemdEnabled(!daemon.systemdEnabled)
            }
          }

          Text {
            visible: daemon !== null && daemon.systemdError !== ""
            width: parent.width
            textFormat: Text.PlainText
            text: daemon ? daemon.systemdError : ""
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }
        }
      }
    }

    // Sync Behavior
    Column {
      visible: daemon !== null && daemon.daemonConnected && daemon.paired
      width: parent.width
      spacing: Style.space(6)

      PanelSectionHeader {
        width: parent.width
        text: root.t("settings.sectionSync")
        foreground: root.foreground
        fontFamily: root.fontFamily
      }

      BorderSurface {
        width: parent.width
        implicitHeight: syncCol.implicitHeight + Style.space(16)
        color: root.alpha(root.foreground, 0.04)
        borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
        radius: Style.cornerRadius

        Column {
          id: syncCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.margins: Style.space(8)
          spacing: Style.space(8)

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.t("settings.autoWrite")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            ToggleSwitch {
              checked: daemon !== null && daemon.autoWriteClipboard
              busy: daemon !== null && daemon.busy
              foreground: root.foreground
              accent: root.accent
              onToggled: if (daemon) daemon.updateConfig({ auto_write_clipboard: !daemon.autoWriteClipboard })
            }
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.t("settings.autoBroadcast")
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            ToggleSwitch {
              checked: daemon !== null && daemon.autoBroadcast
              busy: daemon !== null && daemon.busy
              foreground: root.foreground
              accent: root.accent
              onToggled: if (daemon) daemon.updateConfig({ auto_broadcast: !daemon.autoBroadcast })
            }
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(6)

            Column {
              Layout.fillWidth: true
              spacing: Style.space(2)

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.t("settings.hyprlandBindHint")
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Math.max(10, Style.font.caption - 1)
                wrapMode: Text.WordWrap
              }

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: "bind = SUPER SHIFT, B, exec, airclipboard push"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Math.max(10, Style.font.caption - 1)
                elide: Text.ElideRight
              }
            }

            Button {
              text: root.shortcutCopied ? root.t("action.copied") : root.t("action.copy")
              bordered: true
              selected: root.shortcutCopied
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(4)
              onClicked: {
                if (daemon) {
                  daemon.copyText("bind = SUPER SHIFT, B, exec, airclipboard push")
                  root.shortcutCopied = true
                  shortcutCopiedTimer.restart()
                }
              }
            }
          }

          PanelSeparator {
            width: parent.width
            foreground: root.foreground
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: strings
                ? strings.t("settings.sharedItemsCount", "Shared group items: %1").arg(daemon ? daemon.recent.length : 0)
                : ("Shared group items: " + (daemon ? daemon.recent.length : 0))
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }

            Button {
              visible: !root.confirmingClear
              text: root.t("settings.clearHistory")
              bordered: true
              foreground: root.urgent
              accent: root.urgent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(4)
              opacity: (daemon && daemon.recent.length > 0) ? 1.0 : 0.4
              onClicked: if (daemon && daemon.recent.length > 0) root.confirmingClear = true
            }

            Button {
              visible: root.confirmingClear
              text: root.t("action.cancel")
              bordered: true
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(6)
              verticalPadding: Style.space(4)
              onClicked: root.confirmingClear = false
            }

            Button {
              visible: root.confirmingClear
              text: root.t("action.clearAll")
              bordered: true
              foreground: root.urgent
              accent: root.urgent
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              horizontalPadding: Style.space(8)
              verticalPadding: Style.space(4)
              onClicked: {
                root.confirmingClear = false
                if (daemon) daemon.clearHistory()
              }
            }
          }
        }
      }
    }

    // Device Name
    Column {
      visible: daemon !== null && daemon.daemonConnected && daemon.paired
      width: parent.width
      spacing: Style.space(6)

      PanelSectionHeader {
        width: parent.width
        text: root.t("settings.sectionDevice")
        foreground: root.foreground
        fontFamily: root.fontFamily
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
          onAccepted: {
            var name = text.trim()
            if (daemon && !daemon.busy && name.length > 0) {
              daemon.updateConfig({ device_name: name })
            }
          }
        }

        Button {
          text: root.t("settings.save")
          bordered: true
          selected: true
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          opacity: (daemon && !daemon.busy && deviceNameField.text.trim().length > 0) ? 1.0 : 0.45
          onClicked: {
            var name = deviceNameField.text.trim()
            if (daemon && !daemon.busy && name.length > 0) {
              daemon.updateConfig({ device_name: name })
            }
          }
        }
      }
    }

    // About
    Column {
      visible: daemon !== null && daemon.daemonConnected && daemon.status !== null
      width: parent.width
      spacing: Style.space(6)

      PanelSectionHeader {
        width: parent.width
        text: root.t("settings.sectionAbout")
        foreground: root.foreground
        fontFamily: root.fontFamily
      }

      BorderSurface {
        width: parent.width
        implicitHeight: aboutCol.implicitHeight + Style.space(14)
        color: root.alpha(root.foreground, 0.04)
        borderSpec: Border.controlSpec("normal", root.foreground, root.accent)
        radius: Style.cornerRadius

        Column {
          id: aboutCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.margins: Style.space(8)
          spacing: Style.space(4)

          RowLayout {
            width: parent.width
            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.t("settings.daemonVersion")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
            Text {
              textFormat: Text.PlainText
              text: (daemon && daemon.status && daemon.status.daemon_version) ? String(daemon.status.daemon_version) : "—"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          RowLayout {
            visible: daemon !== null && daemon.status !== null && Boolean(daemon.status.lan_ip)
            width: parent.width
            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: root.t("settings.lanIp")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
            Text {
              textFormat: Text.PlainText
              text: (daemon && daemon.status && daemon.status.lan_ip) ? String(daemon.status.lan_ip) : ""
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }
      }
    }
  }

  // ======================== NETWORK TAB (see SettingsNetworkTab.qml) ========================
  SettingsNetworkTab {
    id: networkTab
    visible: root.activeTab === "network"
    width: parent.width
    daemon: root.daemon
    strings: root.strings
    foreground: root.foreground
    accent: root.accent
    urgent: root.urgent
    dim: root.dim
    fontFamily: root.fontFamily
  }

  // ---------- Config feedback ----------
  Text {
    visible: daemon !== null && daemon.configError !== ""
    width: parent.width
    textFormat: Text.PlainText
    text: daemon ? daemon.configError : ""
    color: root.urgent
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
  }

  Text {
    visible: daemon !== null && daemon.configSavedNotice !== ""
    width: parent.width
    textFormat: Text.PlainText
    text: daemon ? daemon.configSavedNotice : ""
    color: root.accent
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
  }
}
