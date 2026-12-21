import QtQuick

// Curved 1px optical glass Fresnel rim (bright overhead catchlight fading down the sides).
Canvas {
  id: rim
  property real cornerRadius: 18
  property color topColor: Qt.rgba(1, 1, 1, 0.26)
  property color midColor: Qt.rgba(1, 1, 1, 0.08)
  property color bottomColor: Qt.rgba(1, 1, 1, 0.03)
  property real midStop: 0.42

  function rgbaStr(c) {
    if (!c || typeof c.r !== "number") return "rgba(255,255,255,0)"
    return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + Math.max(0, Math.min(1, c.a)).toFixed(3) + ")"
  }

  function repaint() {
    if (visible && width > 4 && height > 4) requestPaint()
  }

  anchors.fill: parent
  antialiasing: true
  onVisibleChanged: repaint()
  onWidthChanged: repaint()
  onHeightChanged: repaint()
  onCornerRadiusChanged: repaint()
  onTopColorChanged: repaint()
  onMidColorChanged: repaint()
  onBottomColorChanged: repaint()

  onPaint: {
    var ctx = getContext("2d")
    var w = width
    var h = height
    ctx.reset()
    if (w <= 4 || h <= 4) return

    var inset = 0.5
    var x = inset
    var y = inset
    var rw = w - 1
    var rh = h - 1
    var r = Math.max(0, Math.min(rim.cornerRadius - inset, Math.min(rw, rh) / 2))

    ctx.beginPath()
    ctx.moveTo(x + r, y)
    ctx.lineTo(x + rw - r, y)
    ctx.arcTo(x + rw, y, x + rw, y + r, r)
    ctx.lineTo(x + rw, y + rh - r)
    ctx.arcTo(x + rw, y + rh, x + rw - r, y + rh, r)
    ctx.lineTo(x + r, y + rh)
    ctx.arcTo(x, y + rh, x, y + rh - r, r)
    ctx.lineTo(x, y + r)
    ctx.arcTo(x, y, x + r, y, r)
    ctx.closePath()

    var g = ctx.createLinearGradient(0, 0, 0, h)
    g.addColorStop(0.0, rim.rgbaStr(rim.topColor))
    g.addColorStop(Math.max(0.05, Math.min(0.95, rim.midStop)), rim.rgbaStr(rim.midColor))
    g.addColorStop(1.0, rim.rgbaStr(rim.bottomColor))
    ctx.lineWidth = 1
    ctx.strokeStyle = g
    ctx.stroke()
  }
}
