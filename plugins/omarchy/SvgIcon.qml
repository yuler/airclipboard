import QtQuick
import qs.Commons
import qs.Commons as Commons

// Crisp vector SVG icon tinted dynamically to the active Omarchy theme color.
Item {
  id: root

  property string name: ""
  property real size: Style.font.body
  property color color: Commons.Color.foreground
  property real strokeWidth: 2.0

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
      case "pause":
        return '<rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/>'
      case "play":
        return '<polygon points="6 4 20 12 6 20 6 4"/>'
      case "settings":
        return '<circle cx="12" cy="12" r="3"/>' +
          '<path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33h.08a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82v.08a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/>'
      case "chevron-down":
        return '<polyline points="6 9 12 15 18 9"/>'
      case "chevron-up":
        return '<polyline points="18 15 12 9 6 15"/>'
      case "check":
        return '<polyline points="20 6 9 17 4 12"/>'
      case "plus":
        return '<line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/>'
      case "x":
        return '<line x1="18" y1="6" x2="6" y2="18"/><line x1="6" y1="6" x2="18" y2="18"/>'
      case "arrow-left":
        return '<line x1="19" y1="12" x2="5" y2="12"/><polyline points="12 19 5 12 12 5"/>'
      case "arrow-up-right":
        return '<line x1="7" y1="17" x2="17" y2="7"/><polyline points="7 7 17 7 17 17"/>'
      case "qrcode":
        return '<rect x="3" y="3" width="7" height="7" rx="1"/>' +
          '<rect x="14" y="3" width="7" height="7" rx="1"/>' +
          '<rect x="3" y="14" width="7" height="7" rx="1"/>' +
          '<path d="M14 14h3v3h-3z"/><path d="M19 14h2v2"/><path d="M14 19h2v2"/><path d="M19 19h2v2"/>'
      case "link":
        return '<path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/>' +
          '<path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/>'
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
