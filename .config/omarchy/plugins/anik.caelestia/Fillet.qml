import QtQuick
import QtQuick.Shapes

// GPU curve-rendered concave corner fillet (classic Caelestia / Astraeus shoulder).
// orientation:
//   0 = top-left inside corner (filled top + left corner)
//   1 = top-right inside corner
//   2 = bottom-right inside corner
//   3 = bottom-left inside corner
Shape {
  id: root

  property real radius: 18
  property color fillColor: "#040704"
  property int corner: 0

  implicitWidth: radius
  implicitHeight: radius
  width: radius
  height: radius
  preferredRendererType: Shape.CurveRenderer
  rotation: corner * 90

  ShapePath {
    strokeWidth: 0
    strokeColor: "transparent"
    fillColor: root.fillColor

    startX: 0
    startY: 0
    PathLine { x: root.radius; y: 0 }
    PathArc {
      x: 0
      y: root.radius
      radiusX: root.radius
      radiusY: root.radius
      direction: PathArc.Counterclockwise
    }
    PathLine { x: 0; y: 0 }
  }
}
