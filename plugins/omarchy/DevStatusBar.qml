import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Compact DEV status strip shown only when running from a local plugin symlink or dev daemon build.
Rectangle {
  id: root

  property var daemon: null
  property var strings: null
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property color dim: Qt.darker(foreground, 1.45)
  property string fontFamily: Style.font.family

  readonly property var info: daemon ? daemon.devInfo : null
  readonly property bool pluginIsDev: info !== null && info !== undefined && info.plugin_dev === true
  readonly property string daemonVersion: (daemon && daemon.status && daemon.status.daemon_version)
    ? String(daemon.status.daemon_version)
    : ""
  readonly property bool daemonIsDev: daemonVersion === "dev" || daemonVersion.indexOf("dev+") === 0 || daemonVersion.indexOf("dev-") === 0
  readonly property bool active: pluginIsDev || daemonIsDev

  readonly property string pluginLabel: {
    if (!pluginIsDev) return root.t("dev.pluginProd")
    var branch = info && info.branch ? String(info.branch) : ""
    var commit = info && info.commit ? String(info.commit) : ""
    return branch && commit ? (branch + "@" + commit) : (commit || branch || "local")
  }

  readonly property string daemonLabel: {
    if (!daemon || !daemon.daemonConnected) return root.t("dev.daemonOffline")
    if (!daemonVersion) return "daemon: ?"
    if (daemonIsDev) return "daemon: " + daemonVersion
    return "daemon: " + daemonVersion + " (" + root.t("dev.daemonProd") + ")"
  }

  function t(key) {
    return strings ? strings.t(key) : key
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, a)
  }

  visible: active
  implicitHeight: active ? (row.implicitHeight + Style.space(12)) : 0
  radius: Math.min(2, Style.cornerRadius)
  color: alpha(accent, 0.09)
  border.width: 1
  border.color: alpha(accent, 0.28)

  RowLayout {
    id: row
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    anchors.leftMargin: Style.space(8)
    anchors.rightMargin: Style.space(8)
    spacing: Style.space(8)

    // DEV tag
    Rectangle {
      implicitWidth: devTagText.implicitWidth + Style.space(8)
      implicitHeight: Style.space(18)
      radius: Math.min(2, Style.cornerRadius)
      color: root.alpha(root.accent, 0.22)
      Layout.alignment: Qt.AlignVCenter

      Text {
        id: devTagText
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.t("dev.badge")
        color: root.accent
        font.family: root.fontFamily
        font.pixelSize: Math.max(9, Style.font.caption - 2)
        font.bold: true
      }
    }

    // Branch@commit + inline dirty pill & daemon version
    Column {
      Layout.fillWidth: true
      Layout.alignment: Qt.AlignVCenter
      spacing: Style.space(2)

      RowLayout {
        width: parent.width
        spacing: Style.space(5)

        Text {
          textFormat: Text.PlainText
          text: root.pluginLabel
          color: (root.info && root.info.dirty === true) ? root.urgent : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Math.max(10, Style.font.caption - 1)
          font.bold: true
          elide: Text.ElideRight
          Layout.alignment: Qt.AlignVCenter
          Layout.maximumWidth: Math.max(0, parent.width - (dirtyPill.visible ? dirtyPill.implicitWidth + Style.space(5) : 0))
        }

        Rectangle {
          id: dirtyPill
          visible: root.pluginIsDev && root.info && root.info.dirty === true
          implicitWidth: dirtyTxt.implicitWidth + Style.space(6)
          implicitHeight: Style.space(14)
          radius: Math.min(2, Style.cornerRadius)
          color: root.alpha(root.urgent, 0.16)
          Layout.alignment: Qt.AlignVCenter

          Text {
            id: dirtyTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.t("dev.dirty")
            color: root.urgent
            font.family: root.fontFamily
            font.pixelSize: Math.max(9, Style.font.caption - 2)
            font.bold: true
          }
        }

        Item { Layout.fillWidth: true }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.daemonLabel
        color: (!daemon || !daemon.daemonConnected || (root.pluginIsDev && !root.daemonIsDev))
          ? root.urgent
          : root.dim
        font.family: root.fontFamily
        font.pixelSize: Math.max(9, Style.font.caption - 2)
        elide: Text.ElideRight
      }
    }

    // Quick Reload button
    Item {
      id: reloadBtn
      implicitWidth: reloadRow.implicitWidth + Style.space(12)
      implicitHeight: Style.space(24)
      Layout.alignment: Qt.AlignVCenter

      Rectangle {
        anchors.fill: parent
        radius: Math.min(2, Style.cornerRadius)
        color: reloadMouse.containsMouse
          ? root.alpha(root.accent, 0.24)
          : root.alpha(root.foreground, 0.08)
        border.width: 1
        border.color: reloadMouse.containsMouse
          ? root.alpha(root.accent, 0.55)
          : root.alpha(root.foreground, 0.14)
      }

      RowLayout {
        id: reloadRow
        anchors.centerIn: parent
        spacing: Style.space(4)

        SvgIcon {
          name: "refresh"
          size: Style.space(10)
          color: (daemon && daemon.pluginReloading) ? root.dim : root.accent
        }

        Text {
          textFormat: Text.PlainText
          text: (daemon && daemon.pluginReloading) ? root.t("dev.reloading") : root.t("dev.reload")
          color: (daemon && daemon.pluginReloading) ? root.dim : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Math.max(10, Style.font.caption - 1)
          font.bold: true
        }
      }

      MouseArea {
        id: reloadMouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: daemon !== null && !daemon.pluginReloading
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (daemon) daemon.reloadPlugin()
      }
    }
  }
}
