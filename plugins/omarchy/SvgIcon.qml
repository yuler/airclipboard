import QtQuick
import qs.Commons
import qs.Commons as Commons

// Crisp standard Lucide SVG icons tinted dynamically to the active Omarchy theme color.
Item {
  id: root

  property string name: ""
  property real size: Style.font.body
  property color color: Commons.Color.foreground
  property real strokeWidth: 1.85

  implicitWidth: size
  implicitHeight: size
  width: size
  height: size

  function _hexColor(c) {
    function ch(v) {
      var n = Math.max(0, Math.min(255, Math.round(v * 255)))
      var s = n.toString(16)
      return s.length < 2 ? "0" + s : s
    }
    return "#" + ch(c.r) + ch(c.g) + ch(c.b)
  }

  function _paths(iconName) {
    switch (iconName) {
      case "chevron-down":
        return '<path d="m6 9 6 6 6-6"/>'
      case "chevron-up":
        return '<path d="m18 15-6-6-6 6"/>'
      case "arrow-left":
        return '<path d="m12 19-7-7 7-7"/><path d="M19 12H5"/>'
      case "arrow-up-right":
        return '<path d="M7 7h10v10"/><path d="M7 17 17 7"/>'
      case "arrow-down-left":
        return '<path d="M17 7 7 17"/><path d="M17 17H7V7"/>'
      case "arrow-up":
        return '<path d="m5 12 7-7 7 7"/><path d="M12 19V5"/>'
      case "pause":
        return '<rect x="6" y="4" width="4" height="16"/><rect x="14" y="4" width="4" height="16"/>'
      case "play":
        return '<polygon points="6 4 20 12 6 20 6 4"/>'
      case "settings":
        return '<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>'
      case "send":
        return '<path d="m22 2-7 20-4-9-9-4Z"/><path d="M22 2 11 13"/>'
      case "search":
        return '<circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/>'
      case "qrcode":
      case "qr-code":
        return '<rect width="5" height="5" x="3" y="3" rx="1"/><rect width="5" height="5" x="16" y="3" rx="1"/><rect width="5" height="5" x="3" y="16" rx="1"/><path d="M21 16h-3a2 2 0 0 0-2 2v3"/><path d="M21 21v.01"/><path d="M12 7v3a2 2 0 0 1-2 2H7"/><path d="M3 12h.01"/><path d="M12 3h.01"/><path d="M12 16v.01"/><path d="M16 12h1"/><path d="M21 12v.01"/><path d="M12 21v-1"/>'
      case "link":
        return '<path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/>'
      case "copy":
        return '<rect width="14" height="14" x="8" y="8" rx="2" ry="2"/><path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2"/>'
      case "trash":
        return '<path d="M3 6h18"/><path d="M19 6v14c0 1-1 2-2 2H7c-1 0-2-1-2-2V6"/><path d="M8 6V4c0-1 1-2 2-2h4c1 0 2 1 2 2v2"/>'
      case "refresh":
        return '<path d="M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/><path d="M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16"/><path d="M8 16H3v5"/>'
      case "check":
        return '<path d="M20 6 9 17l-5-5"/>'
      case "plus":
        return '<path d="M5 12h14"/><path d="M12 5v14"/>'
      case "help":
        return '<circle cx="12" cy="12" r="10"/><path d="M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3"/><path d="M12 17h.01"/>'
      case "history":
        return '<path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/><path d="M12 7v5l4 2"/>'
      case "smartphone":
        return '<rect width="14" height="20" x="5" y="2" rx="2" ry="2"/><path d="M12 18h.01"/>'
      case "shield":
        return '<path d="M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z"/>'
      case "x":
        return '<path d="M18 6 6 18"/><path d="m6 6 12 12"/>'
      case "image":
        return '<rect width="18" height="18" x="3" y="3" rx="2" ry="2"/><circle cx="9" cy="9" r="2"/><path d="m21 15-3.086-3.086a2 2 0 0 0-2.828 0L6 21"/>'
      case "file":
        return '<path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z"/><path d="M14 2v4a2 2 0 0 0 2 2h4"/>'
      case "film":
        return '<rect width="18" height="18" x="3" y="3" rx="2"/><path d="M7 3v18"/><path d="M3 7.5h4"/><path d="M3 12h18"/><path d="M3 16.5h4"/><path d="M17 3v18"/><path d="M17 7.5h4"/><path d="M17 16.5h4"/>'
      case "download":
        return '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" x2="12" y1="15" y2="3"/>'
      case "wifi":
        return '<path d="M12 20h.01"/><path d="M2 8.82a15 15 0 0 1 20 0"/><path d="M5 12.859a10 10 0 0 1 14 0"/><path d="M8.5 16.429a5 5 0 0 1 7 0"/>'
      case "folder":
        return '<path d="M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"/>'
      case "pin":
        return '<path d="M12 17v5"/><path d="M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1z"/>'
      case "clipboard":
        return '<rect width="8" height="4" x="8" y="2" rx="1" ry="1"/><path d="M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2"/>'
      default:
        return ""
    }
  }

  readonly property string _svgDataUri: {
    var body = _paths(root.name)
    if (!body) return ""
    var hex = _hexColor(root.color)
    var svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="' + hex +
      '" stroke-width="' + root.strokeWidth + '" stroke-linecap="round" stroke-linejoin="round">' + body + '</svg>'
    return "data:image/svg+xml;utf8," + encodeURIComponent(svg)
  }

  Image {
    anchors.fill: parent
    source: root._svgDataUri
    sourceSize: Qt.size(Math.max(16, Math.ceil(root.size * 2)), Math.max(16, Math.ceil(root.size * 2)))
    smooth: true
    mipmap: true
    opacity: root.color.a
    fillMode: Image.PreserveAspectFit
  }
}
