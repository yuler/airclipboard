import QtQuick
import qs.Commons
import "QRCode.js" as QR

// Crisp, zero-dependency QR code renderer with a clean white quiet zone so
// phone cameras scan reliably regardless of the active Omarchy dark/light theme.
Rectangle {
  id: root

  property string value: ""
  property real qrSize: Style.space(180)
  readonly property var qrData: QR.encode(value)

  implicitWidth: qrSize
  implicitHeight: qrSize
  width: qrSize
  height: qrSize
  radius: Math.min(Style.space(6), Style.cornerRadius)
  color: "#ffffff"
  visible: qrData !== null

  onValueChanged: canvas.requestPaint()
  onQrSizeChanged: canvas.requestPaint()
  onQrDataChanged: canvas.requestPaint()
  onVisibleChanged: if (visible) canvas.requestPaint()

  Canvas {
    id: canvas
    anchors.fill: parent
    antialiasing: false
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      ctx.fillStyle = "#ffffff"
      ctx.fillRect(0, 0, width, height)

      var data = root.qrData
      if (!data || !data.size) return

      var quiet = 3
      var total = data.size + quiet * 2
      var cell = Math.floor(Math.min(width, height) / total)
      if (cell < 1) cell = 1

      var drawSize = cell * total
      var ox = Math.floor((width - drawSize) / 2)
      var oy = Math.floor((height - drawSize) / 2)

      ctx.fillStyle = "#111111"
      var mods = data.modules
      var n = data.size
      for (var r = 0; r < n; r++) {
        for (var c = 0; c < n; c++) {
          if (mods[r * n + c] === 1) {
            ctx.fillRect(ox + (c + quiet) * cell, oy + (r + quiet) * cell, cell, cell)
          }
        }
      }
    }
  }
}
