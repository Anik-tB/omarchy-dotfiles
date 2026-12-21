import QtQuick

// Smooth gradient area sparkline for CPU, RAM, and network graphs.
// Skips Canvas repaints completely when hidden.
Canvas {
  id: root

  property var samples: []
  property real maxValue: 1.0
  property color strokeColor: "#a08ae6"
  property real lineWidth: 2
  property bool filled: true

  function paintSoon() {
    if (visible && width > 2 && height > 2) requestPaint()
  }

  antialiasing: true
  onVisibleChanged: paintSoon()
  onSamplesChanged: paintSoon()
  onMaxValueChanged: paintSoon()
  onStrokeColorChanged: paintSoon()
  onWidthChanged: paintSoon()
  onHeightChanged: paintSoon()

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    var pts = root.samples
    if (!pts || pts.length < 2) return
    var w = width
    var h = height
    if (w <= 2 || h <= 2) return

    var padY = Math.max(2, root.lineWidth)
    var usableH = h - padY * 2
    var peak = root.maxValue > 0.0001 ? root.maxValue : 1.0
    var step = w / (pts.length - 1)

    function yAt(v) {
      var clamped = Math.max(0, Math.min(1, v / peak))
      return h - padY - clamped * usableH
    }

    if (root.filled) {
      var grad = ctx.createLinearGradient(0, 0, 0, h)
      grad.addColorStop(0, Qt.rgba(root.strokeColor.r, root.strokeColor.g, root.strokeColor.b, 0.30))
      grad.addColorStop(1, Qt.rgba(root.strokeColor.r, root.strokeColor.g, root.strokeColor.b, 0.0))

      ctx.beginPath()
      ctx.moveTo(0, h)
      ctx.lineTo(0, yAt(pts[0]))
      for (var i = 1; i < pts.length; i++) {
        var px = (i - 1) * step
        var cx = i * step
        var mx = (px + cx) / 2
        ctx.bezierCurveTo(mx, yAt(pts[i - 1]), mx, yAt(pts[i]), cx, yAt(pts[i]))
      }
      ctx.lineTo(w, h)
      ctx.closePath()
      ctx.fillStyle = grad
      ctx.fill()
    }

    ctx.beginPath()
    ctx.moveTo(0, yAt(pts[0]))
    for (var j = 1; j < pts.length; j++) {
      var px2 = (j - 1) * step
      var cx2 = j * step
      var mx2 = (px2 + cx2) / 2
      ctx.bezierCurveTo(mx2, yAt(pts[j - 1]), mx2, yAt(pts[j]), cx2, yAt(pts[j]))
    }
    ctx.strokeStyle = root.strokeColor
    ctx.lineWidth = root.lineWidth
    ctx.lineJoin = "round"
    ctx.lineCap = "round"
    ctx.stroke()
  }
}
