import QtQuick

// One-pixel optical bevel: bright overhead catchlight fading down the sides.
// Drawn by the GPU, so resizing or animating it costs no repaint.
Item {
  id: rim
  property real cornerRadius: 18
  property color topColor: Qt.rgba(1, 1, 1, 0.26)
  property color midColor: Qt.rgba(1, 1, 1, 0.08)
  property color bottomColor: Qt.rgba(1, 1, 1, 0.03)
  property real midStop: 0.42

  anchors.fill: parent

  GlassPane {
    anchors.fill: parent
    radius: rim.cornerRadius
    rimTop: rim.topColor
    rimMid: rim.midColor
    rimBot: rim.bottomColor
    midStop: rim.midStop
    glow: 0
  }
}
