import QtQuick
import qs.Commons

// AirClipboard icon matching the macOS menu bar & iOS app icon language:
// rounded clipboard with punched top clip, text bar, and two flowing air waves,
// plus a bottom-right pause badge when paused. Drawn on Canvas so it stays
// razor-sharp at any scale and follows the active Omarchy theme color.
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

    function roundedRectPath(ctx, x, y, w, h, r) {
      var rr = Math.min(r, w / 2, h / 2)
      ctx.beginPath()
      ctx.moveTo(x + rr, y)
      ctx.lineTo(x + w - rr, y)
      ctx.quadraticCurveTo(x + w, y, x + w, y + rr)
      ctx.lineTo(x + w, y + h - rr)
      ctx.quadraticCurveTo(x + w, y + h, x + w - rr, y + h)
      ctx.lineTo(x + rr, y + h)
      ctx.quadraticCurveTo(x, y + h, x, y + h - rr)
      ctx.lineTo(x, y + rr)
      ctx.quadraticCurveTo(x, y, x + rr, y)
      ctx.closePath()
    }

    function strokeAirWaves(ctx, ox, oy, s) {
      // Upper flowing air wave
      ctx.beginPath()
      ctx.moveTo(ox + s * 0.10, oy + s * 0.63)
      ctx.bezierCurveTo(
        ox + s * 0.28, oy + s * 0.67,
        ox + s * 0.54, oy + s * 0.44,
        ox + s * 0.89, oy + s * 0.53
      )
      ctx.stroke()

      // Lower flowing air wave
      ctx.beginPath()
      ctx.moveTo(ox + s * 0.26, oy + s * 0.76)
      ctx.bezierCurveTo(
        ox + s * 0.42, oy + s * 0.78,
        ox + s * 0.62, oy + s * 0.60,
        ox + s * 0.91, oy + s * 0.67
      )
      ctx.stroke()
    }

    onPaint: {
      var ctx = getContext("2d")
      var w = width
      var h = height
      ctx.reset()
      ctx.clearRect(0, 0, w, h)

      var s = Math.min(w, h)
      var ox = (w - s) / 2
      var oy = (h - s) / 2
      var lw = Math.max(1.3, s * 0.083)

      ctx.strokeStyle = root.color
      ctx.fillStyle = root.color
      ctx.lineCap = "round"
      ctx.lineJoin = "round"

      // 1. Clipboard body (rounded rectangle outline)
      var bx = ox + s * 0.222
      var by = oy + s * 0.213
      var bw = s * 0.500
      var bh = s * 0.639
      var br = s * 0.102

      ctx.lineWidth = lw
      roundedRectPath(ctx, bx, by, bw, bh, br)
      ctx.stroke()

      // 2. Top clip tab with knockout gap and center hole
      var clipW = s * 0.260
      var clipH = s * 0.130
      var clipX = ox + s * 0.472 - clipW / 2
      var clipY = oy + s * 0.102
      var clipR = s * 0.045

      ctx.save()
      ctx.globalCompositeOperation = "destination-out"
      ctx.lineWidth = Math.max(1.6, s * 0.065)
      roundedRectPath(ctx, clipX, clipY, clipW, clipH, clipR)
      ctx.fill()
      ctx.stroke()
      ctx.restore()

      roundedRectPath(ctx, clipX, clipY, clipW, clipH, clipR)
      ctx.fill()

      ctx.save()
      ctx.globalCompositeOperation = "destination-out"
      ctx.beginPath()
      ctx.arc(ox + s * 0.472, clipY + clipH * 0.48, Math.max(0.9, s * 0.036), 0, Math.PI * 2)
      ctx.fill()
      ctx.restore()

      // 3. Upper horizontal text line inside clipboard
      ctx.lineWidth = Math.max(1.2, s * 0.076)
      ctx.beginPath()
      ctx.moveTo(ox + s * 0.315, oy + s * 0.370)
      ctx.lineTo(ox + s * 0.630, oy + s * 0.370)
      ctx.stroke()

      // 4. Two flowing air waves with clean knockout through clipboard frame
      ctx.save()
      ctx.globalCompositeOperation = "destination-out"
      ctx.lineWidth = Math.max(2.6, s * 0.165)
      strokeAirWaves(ctx, ox, oy, s)
      ctx.restore()

      ctx.lineWidth = Math.max(1.4, s * 0.085)
      strokeAirWaves(ctx, ox, oy, s)

      // 5. Bottom-right pause badge (matching macOS MenuBarIconPaused)
      if (root.paused) {
        var px = ox + s * 0.775
        var py = oy + s * 0.770
        var pr = s * 0.155

        ctx.save()
        ctx.globalCompositeOperation = "destination-out"
        ctx.beginPath()
        ctx.arc(px, py, pr + Math.max(1.2, s * 0.042), 0, Math.PI * 2)
        ctx.fill()
        ctx.restore()

        ctx.beginPath()
        ctx.arc(px, py, pr, 0, Math.PI * 2)
        ctx.fill()

        ctx.save()
        ctx.globalCompositeOperation = "destination-out"
        ctx.lineWidth = Math.max(1.1, s * 0.044)
        var barHalf = s * 0.056
        var barOff = s * 0.040
        ctx.beginPath()
        ctx.moveTo(px - barOff, py - barHalf)
        ctx.lineTo(px - barOff, py + barHalf)
        ctx.moveTo(px + barOff, py - barHalf)
        ctx.lineTo(px + barOff, py + barHalf)
        ctx.stroke()
        ctx.restore()
      }
    }
  }
}
