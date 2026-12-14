import QtQuick
import qs.Commons

// Minimalist clipboard + wireless signal icon drawn on Canvas so it stays
// razor-sharp at any bar scale and follows the active Omarchy theme color.
Item {
  id: root

  property real iconSize: Style.bar.iconCanvas
  property color color: Color.foreground
  property bool active: true
  property bool paused: false
  property bool guestActive: false
  property bool hasError: false

  implicitWidth: iconSize
  implicitHeight: iconSize
  width: iconSize
  height: iconSize

  onColorChanged: canvas.requestPaint()
  onActiveChanged: canvas.requestPaint()
  onPausedChanged: canvas.requestPaint()
  onGuestActiveChanged: canvas.requestPaint()
  onHasErrorChanged: canvas.requestPaint()
  onIconSizeChanged: canvas.requestPaint()

  Canvas {
    id: canvas
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Threaded

    onPaint: {
      var ctx = getContext("2d")
      var w = width
      var h = height
      ctx.reset()
      ctx.clearRect(0, 0, w, h)

      var s = Math.min(w, h)
      var ox = (w - s) / 2
      var oy = (h - s) / 2
      var lw = Math.max(1.3, s * 0.1)

      ctx.strokeStyle = root.color
      ctx.fillStyle = root.color
      ctx.lineWidth = lw
      ctx.lineCap = "round"
      ctx.lineJoin = "round"

      // Clipboard body (rounded rectangle)
      var bx = ox + s * 0.19
      var by = oy + s * 0.22
      var bw = s * 0.62
      var bh = s * 0.68
      var br = s * 0.1

      ctx.beginPath()
      ctx.moveTo(bx + br, by)
      ctx.lineTo(bx + bw - br, by)
      ctx.quadraticCurveTo(bx + bw, by, bx + bw, by + br)
      ctx.lineTo(bx + bw, by + bh - br)
      ctx.quadraticCurveTo(bx + bw, by + bh, bx + bw - br, by + bh)
      ctx.lineTo(bx + br, by + bh)
      ctx.quadraticCurveTo(bx, by + bh, bx, by + bh - br)
      ctx.lineTo(bx, by + br)
      ctx.quadraticCurveTo(bx, by, bx + br, by)
      ctx.closePath()
      ctx.stroke()

      // Top clip tab
      var cx = ox + s * 0.36
      var cy = oy + s * 0.12
      var cw = s * 0.28
      var ch = s * 0.15
      ctx.fillRect(cx, cy, cw, ch)

      // Air wave arcs inside clipboard (represents wireless sync)
      var ax = ox + s * 0.50
      var ay = oy + s * 0.72

      if (root.paused) {
        // Two vertical pause bars inside
        var barH = s * 0.26
        var barY = oy + s * 0.44
        ctx.beginPath()
        ctx.moveTo(ox + s * 0.43, barY)
        ctx.lineTo(ox + s * 0.43, barY + barH)
        ctx.moveTo(ox + s * 0.57, barY)
        ctx.lineTo(ox + s * 0.57, barY + barH)
        ctx.stroke()
      } else {
        // Center dot
        ctx.beginPath()
        ctx.arc(ax, ay, Math.max(1.0, s * 0.055), 0, Math.PI * 2)
        ctx.fill()

        // Inner arc
        ctx.beginPath()
        ctx.arc(ax, ay, s * 0.15, -Math.PI * 0.78, -Math.PI * 0.22)
        ctx.stroke()

        // Outer arc
        ctx.beginPath()
        ctx.arc(ax, ay, s * 0.26, -Math.PI * 0.78, -Math.PI * 0.22)
        ctx.stroke()
      }
    }
  }
}
