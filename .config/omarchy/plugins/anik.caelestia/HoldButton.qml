import QtQuick

// Astraeus-inspired press-and-hold radial confirmation button for destructive actions.
Rectangle {
  id: root

  property string iconText: ""
  property string labelText: ""
  property color baseColor: "#1e1a2c"
  property color hoverColor: "#2a2440"
  property color dangerColor: "#e2687f"
  property color textColor: "#e6e2f7"
  property color subColor: "#9a94b8"
  property string fontFamily: "CaskaydiaMono Nerd Font"
  property string iconFont: "CaskaydiaMono Nerd Font"
  property color borderColor: Qt.rgba(textColor.r, textColor.g, textColor.b, 0.16)
  property bool requireHold: false
  property int holdMs: 650

  signal triggered()

  property real holdProgress: 0
  property bool pressing: false
  property bool fired: false

  radius: 16
  color: pressing
    ? Qt.rgba(dangerColor.r, dangerColor.g, dangerColor.b, 0.28)
    : (hover.containsMouse ? hoverColor : baseColor)
  border.width: (pressing || (requireHold && hover.containsMouse)) ? 1 : 0
  border.color: Qt.rgba(dangerColor.r, dangerColor.g, dangerColor.b, 0.72)
  scale: pressing ? 0.97 : 1.0

  GlassRim {
    cornerRadius: 16
    topColor: Qt.rgba(1, 1, 1, hover.containsMouse ? 0.30 : 0.22)
    midColor: Qt.rgba(1, 1, 1, 0.07)
    bottomColor: Qt.rgba(1, 1, 1, 0.03)
  }

  Behavior on color { ColorAnimation { duration: 140 } }
  Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

  // Progress fill bar along bottom for clear tactile feedback
  Rectangle {
    anchors.left: parent.left
    anchors.leftMargin: 1
    anchors.bottom: parent.bottom
    anchors.bottomMargin: 1
    anchors.top: parent.top
    anchors.topMargin: 1
    radius: Math.max(0, root.radius - 1)
    width: Math.max(0, (parent.width - 2) * root.holdProgress)
    color: Qt.rgba(root.dangerColor.r, root.dangerColor.g, root.dangerColor.b, 0.34)
    visible: root.requireHold && root.holdProgress > 0.001
  }

  Row {
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.leftMargin: 22
    spacing: 14

    PlainText {
      width: 20
      horizontalAlignment: Text.AlignHCenter
      anchors.verticalCenter: parent.verticalCenter
      text: root.iconText
      color: root.requireHold ? root.dangerColor : root.textColor
      font.family: root.iconFont
      font.pixelSize: 16
    }

    Column {
      anchors.verticalCenter: parent.verticalCenter
      spacing: 1

      PlainText {
        text: root.labelText
        color: root.textColor
        font.family: root.fontFamily
        font.pixelSize: 13
        font.weight: Font.Medium
      }

      PlainText {
        visible: root.requireHold
        text: root.pressing ? "Keep holding…" : "Hold to confirm"
        color: root.pressing ? root.dangerColor : root.subColor
        font.family: root.fontFamily
        font.pixelSize: 10
      }
    }
  }

  NumberAnimation {
    id: fillAnim
    target: root
    property: "holdProgress"
    from: 0
    to: 1
    duration: root.holdMs
    easing.type: Easing.Linear
    onFinished: {
      if (root.pressing && !root.fired) {
        root.fired = true
        root.pressing = false
        root.holdProgress = 0
        root.triggered()
      }
    }
  }

  MouseArea {
    id: hover
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onPressed: {
      root.fired = false
      root.pressing = true
      if (root.requireHold) {
        fillAnim.restart()
      }
    }
    onReleased: {
      if (root.requireHold) {
        fillAnim.stop()
        root.holdProgress = 0
        root.pressing = false
      } else {
        root.pressing = false
        if (containsMouse && !root.fired) {
          root.fired = true
          root.triggered()
        }
      }
    }
    onCanceled: {
      fillAnim.stop()
      root.holdProgress = 0
      root.pressing = false
    }
  }
}
