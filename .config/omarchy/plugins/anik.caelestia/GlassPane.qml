import QtQuick

// A sheet of liquid glass (shaders/glass.frag). The blur behind it is
// Hyprland's; this adds the tint, the light and the bevel.
// Rebuild the shader after editing it:
//   /usr/lib/qt6/bin/qsb --glsl "100 es,120,150,300 es" --hlsl 50 --msl 12 \
//     -o shaders/glass.frag.qsb shaders/glass.frag
Item {
  id: pane
  property real radius: 18
  property color tint: "transparent"
  property color sheen: "transparent"
  property color rimTop: "transparent"
  property color rimMid: "transparent"
  property color rimBot: "transparent"
  property real midStop: 0.5
  property real glow: 1

  ShaderEffect {
    id: fx
    anchors.fill: parent
    visible: status !== ShaderEffect.Error && width > 0 && height > 0
    readonly property vector2d size: Qt.vector2d(width, height)
    readonly property real radius: pane.radius
    readonly property real midStop: pane.midStop
    readonly property real glow: pane.glow
    readonly property color tint: pane.tint
    readonly property color sheen: pane.sheen
    readonly property color rimTop: pane.rimTop
    readonly property color rimMid: pane.rimMid
    readonly property color rimBot: pane.rimBot
    fragmentShader: Qt.resolvedUrl("shaders/glass.frag.qsb")
  }

  // Should the shader ever fail to load, a plain tinted pane stands in.
  Rectangle {
    anchors.fill: parent
    visible: fx.status === ShaderEffect.Error
    radius: pane.radius
    color: pane.tint
    border.width: 1
    border.color: pane.rimMid
  }
}
