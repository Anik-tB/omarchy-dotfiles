import QtQuick
import qs.Commons as Commons

// Crisp circular progress ring with smooth easing.
// Skips Canvas repaints completely when hidden to avoid background CPU/GPU work.
Item {
  id: root

  property real value: 0        // 0..1
  property real strokeWidth: 4
  property color arcColor: "#9ea49b"
  property color trackColor: "#1d201d"
  property string label: ""
  property string valueText: ""
  property color textColor: "#dee1c8"
  property color labelColor: "#89974a"
  property string fontFamily: "CaskaydiaMono Nerd Font"
  property real size: 70

  property real shown: Math.max(0, Math.min(1, value))
  Behavior on shown {
    NumberAnimation { duration: Commons.Style.duration(260); easing.type: Easing.OutCubic }
  }

  function paintSoon() {
    if (visible && width > 2 && height > 2) canvas.requestPaint()
  }

  onVisibleChanged: paintSoon()
  onShownChanged: paintSoon()
  onArcColorChanged: paintSoon()
  onTrackColorChanged: paintSoon()
  onWidthChanged: paintSoon()
  onHeightChanged: paintSoon()

  implicitWidth: size
  implicitHeight: size

  Canvas {
    id: canvas
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Cooperative

    onPaint: {
      var ctx = getContext("2d")
      var w = width
      var h = height
      ctx.reset()
      var cx = w / 2
      var cy = h / 2
      var r = Math.min(cx, cy) - root.strokeWidth / 2 - 1
      if (r <= 1) return

      ctx.lineWidth = root.strokeWidth
      ctx.lineCap = "round"

      // Track
      ctx.beginPath()
      ctx.strokeStyle = root.trackColor
      ctx.arc(cx, cy, r, 0, Math.PI * 2, false)
      ctx.stroke()

      // Active arc starting from 12 o'clock
      if (root.shown > 0.004) {
        var start = -Math.PI / 2
        var end = start + Math.PI * 2 * root.shown
        ctx.beginPath()
        ctx.strokeStyle = root.arcColor
        ctx.arc(cx, cy, r, start, end, false)
        ctx.stroke()
      }
    }
  }

  Column {
    anchors.centerIn: parent
    spacing: 1

    PlainText {
      anchors.horizontalCenter: parent.horizontalCenter
      visible: root.valueText !== ""
      text: root.valueText
      color: root.textColor
      font.family: root.fontFamily
      font.pixelSize: Math.max(10, Math.round(root.size * 0.21))
      font.bold: true
    }

    PlainText {
      anchors.horizontalCenter: parent.horizontalCenter
      visible: root.label !== ""
      text: root.label
      color: root.labelColor
      font.family: root.fontFamily
      font.pixelSize: Math.max(8, Math.round(root.size * 0.135))
    }
  }
}
