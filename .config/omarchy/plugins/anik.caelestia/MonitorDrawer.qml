import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

// Dedicated Display & Monitor drawer backed by `hyprctl monitors -j`,
// `brightnessctl`, `omarchy-hyprland-monitor-{scaling,rotate,resolution}`,
// `omarchy-shell nightlight`, and `omarchy-shell idle`.
Item {
  id: root

  required property CaelestiaPalette pal
  required property bool drawerOpen
  required property bool stayAwake
  required property bool nightLight
  required property var nightLightTemp
  required property real brightnessFrac

  signal toggleStayAwake()
  signal toggleNightLight()
  signal setBrightness(real frac)
  signal requestClose()

  property var monitors: []
  property string statusNote: ""

  readonly property real targetWidth: 348
  property real maxHeight: 460
  readonly property real targetHeight: Math.min(maxHeight, Math.max(252, mainCol.implicitHeight + 28))
  implicitWidth: targetWidth
  implicitHeight: targetHeight

  function refresh() {
    if (!monProc.running) monProc.running = true
  }

  function applyScale(name, scale) {
    if (actProc.running) return
    statusNote = "Applying scale " + scale + "×…"
    actProc.command = ["omarchy-hyprland-monitor-scaling", "--monitor", String(name), String(scale)]
    actProc.running = true
  }

  function applyRotation(name, deg) {
    if (actProc.running) return
    statusNote = "Rotating " + deg + "°…"
    actProc.command = ["omarchy-hyprland-monitor-rotate", "--monitor", String(name), String(deg)]
    actProc.running = true
  }

  function applyMode(name, mode) {
    if (actProc.running) return
    var clean = String(mode || "").replace(/Hz$/i, "").trim()
    if (!clean) return
    statusNote = "Switching mode…"
    actProc.command = ["omarchy-hyprland-monitor-resolution", "--monitor", String(name), clean]
    actProc.running = true
  }

  function displayName(m) {
    var n = String(m.name || "")
    if (/^(eDP|LVDS|DSI)-/.test(n)) return "Built-in Display"
    var mdl = String(m.model || "").trim()
    if (mdl && !/^(0x)?[0-9a-f]+$/i.test(mdl)) return mdl
    return String(m.make || "").trim() || n
  }

  function ppiText(m) {
    var w = Number(m.width), h = Number(m.height)
    var pw = Number(m.physicalWidth), ph = Number(m.physicalHeight)
    if (!(w > 0 && h > 0 && pw > 0 && ph > 0)) return ""
    var across = w / (pw / 25.4), down = h / (ph / 25.4)
    if (Math.abs(across - down) / Math.max(across, down) > 0.1) return ""
    var ppi = Math.round((across + down) / 2)
    return (ppi >= 50 && ppi <= 600) ? (" · " + ppi + " ppi") : ""
  }

  onDrawerOpenChanged: if (drawerOpen) refresh()
  Component.onCompleted: if (drawerOpen) refresh()

  Process {
    id: monProc
    command: ["hyprctl", "monitors", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var arr = JSON.parse(text)
          if (Array.isArray(arr)) root.monitors = arr
        } catch (e) {}
      }
    }
  }

  Process {
    id: actProc
    onExited: code => {
      root.statusNote = code === 0 ? "Applied" : "Change failed"
      root.refresh()
      noteClear.restart()
    }
  }

  Timer {
    id: noteClear
    interval: 2200
    onTriggered: root.statusNote = ""
  }

  ColumnLayout {
    id: mainCol
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: 14
    spacing: 10

    // Header
    RowLayout {
      Layout.fillWidth: true
      spacing: 8

      PlainText {
        text: "󰍹"
        color: root.pal.accentHi
        font.family: root.pal.iconFont
        font.pixelSize: 16
      }

      PlainText {
        text: "Displays"
        color: root.pal.textBright
        font.family: root.pal.fontFamily
        font.pixelSize: 14
        font.weight: Font.DemiBold
        Layout.fillWidth: true
      }

      PlainText {
        visible: root.statusNote !== ""
        text: root.statusNote
        color: root.pal.accentHi
        font.family: root.pal.fontFamily
        font.pixelSize: 10
      }

      Rectangle {
        Layout.preferredWidth: 28
        Layout.preferredHeight: 28
        radius: 14
        color: refMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceCard
        GlassRim { cornerRadius: 14; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
        PlainText { anchors.centerIn: parent; text: "󰑐"; color: root.pal.textBright; font.family: root.pal.iconFont; font.pixelSize: 13 }
        MouseArea { id: refMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.refresh() }
      }
    }

    // Brightness slider card
    Rectangle {
      visible: root.brightnessFrac >= 0
      Layout.fillWidth: true
      implicitHeight: 54
      radius: 16
      color: root.pal.surfaceCard
      GlassRim { cornerRadius: 16; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }

      RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 10

        PlainText {
          text: root.brightnessFrac > 0.65 ? "󰃠" : (root.brightnessFrac > 0.3 ? "󰃟" : "󰃞")
          color: root.pal.accentHi
          font.family: root.pal.iconFont
          font.pixelSize: 18
        }

        Item {
          id: brTrack
          Layout.fillWidth: true
          Layout.preferredHeight: 24
          readonly property real frac: Math.max(0, Math.min(1, root.brightnessFrac))

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 6; radius: 3
            color: root.pal.surfaceInset
            Rectangle {
              height: parent.height; width: parent.width * brTrack.frac; radius: 3
              gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: root.pal.accentDeep }
                GradientStop { position: 1.0; color: root.pal.accentHi }
              }
            }
          }
          Rectangle {
            width: 13; height: 13; radius: 6.5
            color: "#ffffff"
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(parent.width - width, parent.width * brTrack.frac - width / 2))
          }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            function apply(mx) {
              var f = Math.max(0.05, Math.min(1, mx / width))
              root.setBrightness(f)
            }
            onPressed: mouse => apply(mouse.x)
            onPositionChanged: mouse => { if (pressed) apply(mouse.x) }
          }
        }

        PlainText {
          Layout.preferredWidth: 38
          horizontalAlignment: Text.AlignRight
          text: Math.round(root.brightnessFrac * 100) + "%"
          color: root.pal.textBright
          font.family: root.pal.fontFamily
          font.pixelSize: 11
          font.weight: Font.DemiBold
        }
      }
    }

    // Per-monitor cards
    Repeater {
      model: root.monitors
      delegate: Rectangle {
        id: monCard
        required property var modelData
        Layout.fillWidth: true
        implicitHeight: monCol.implicitHeight + 22
        radius: 16
        color: root.pal.surfaceCard
        GlassRim { cornerRadius: 16; topColor: modelData.focused ? root.pal.activeRimTop : root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }

        readonly property real curScale: Number(modelData.scale || 1)
        readonly property int curTransform: Number(modelData.transform || 0)
        readonly property var modes: Array.isArray(modelData.availableModes) ? modelData.availableModes : []

        ColumnLayout {
          id: monCol
          anchors.fill: parent
          anchors.margins: 11
          spacing: 8

          RowLayout {
            Layout.fillWidth: true
            Column {
              Layout.fillWidth: true
              spacing: 1
              PlainText {
                text: root.displayName(monCard.modelData)
                color: root.pal.textBright
                font.family: root.pal.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
              }
              PlainText {
                text: monCard.modelData.name + "  ·  " + monCard.modelData.width + "×" + monCard.modelData.height + " · " + Math.round(Number(monCard.modelData.refreshRate || 0)) + " Hz" + root.ppiText(monCard.modelData)
                color: root.pal.textDim
                font.family: root.pal.monoFont
                font.pixelSize: 9
              }
            }
          }

          // Scale pills
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            PlainText {
              text: "Scale"
              color: root.pal.textMuted
              font.family: root.pal.fontFamily
              font.pixelSize: 10
            }
            RowLayout {
              Layout.fillWidth: true
              spacing: 5
              Repeater {
                model: [1, 1.25, 1.6, 2]
                delegate: Rectangle {
                  required property real modelData
                  readonly property bool active: Math.abs(monCard.curScale - modelData) < 0.03
                  Layout.fillWidth: true
                  Layout.preferredHeight: 26
                  radius: 9
                  color: active ? root.pal.activeTile : (scMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceHigh)
                  PlainText {
                    anchors.centerIn: parent
                    text: modelData + "×"
                    color: active ? root.pal.textBright : root.pal.textDim
                    font.family: root.pal.monoFont
                    font.pixelSize: 10
                    font.weight: active ? Font.DemiBold : Font.Normal
                  }
                  MouseArea {
                    id: scMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.applyScale(monCard.modelData.name, modelData)
                  }
                }
              }
            }
          }

          // Rotation pills
          ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            PlainText {
              text: "Rotation"
              color: root.pal.textMuted
              font.family: root.pal.fontFamily
              font.pixelSize: 10
            }
            RowLayout {
              Layout.fillWidth: true
              spacing: 5
              Repeater {
                model: [
                  { deg: 0, t: 0, label: "0°" },
                  { deg: 90, t: 1, label: "90°" },
                  { deg: 180, t: 2, label: "180°" },
                  { deg: 270, t: 3, label: "270°" }
                ]
                delegate: Rectangle {
                  required property var modelData
                  readonly property bool active: (monCard.curTransform % 4) === modelData.t
                  Layout.fillWidth: true
                  Layout.preferredHeight: 26
                  radius: 9
                  color: active ? root.pal.activeTile : (rtMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceHigh)
                  PlainText {
                    anchors.centerIn: parent
                    text: modelData.label
                    color: active ? root.pal.textBright : root.pal.textDim
                    font.family: root.pal.monoFont
                    font.pixelSize: 10
                    font.weight: active ? Font.DemiBold : Font.Normal
                  }
                  MouseArea {
                    id: rtMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.applyRotation(monCard.modelData.name, modelData.deg)
                  }
                }
              }
            }
          }

          // Modes selector (only shown when display offers multiple modes)
          ColumnLayout {
            visible: monCard.modes.length > 1
            Layout.fillWidth: true
            spacing: 4
            PlainText {
              text: "Mode"
              color: root.pal.textMuted
              font.family: root.pal.fontFamily
              font.pixelSize: 10
            }
            Flow {
              Layout.fillWidth: true
              spacing: 5
              Repeater {
                model: monCard.modes.slice(0, 6)
                delegate: Rectangle {
                  required property string modelData
                  readonly property string shortLabel: modelData.replace("Hz", " Hz")
                  implicitWidth: mdTxt.implicitWidth + 14
                  implicitHeight: 24
                  radius: 8
                  color: mdMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceHigh
                  PlainText {
                    id: mdTxt
                    anchors.centerIn: parent
                    text: shortLabel
                    color: root.pal.text
                    font.family: root.pal.monoFont
                    font.pixelSize: 9
                  }
                  MouseArea {
                    id: mdMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.applyMode(monCard.modelData.name, modelData)
                  }
                }
              }
            }
          }
        }
      }
    }

    // Night Light & Stay Awake quick display toggles
    RowLayout {
      Layout.fillWidth: true
      spacing: 8

      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 42
        radius: 14
        color: root.nightLight ? root.pal.alpha(root.pal.mix(root.pal.warn, root.pal.popupBg, 0.42), 0.72) : (nlMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceCard)
        GlassRim { cornerRadius: 14; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
        Row {
          anchors.centerIn: parent
          spacing: 7
          PlainText { text: "󰖔"; color: root.nightLight ? root.pal.textBright : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 14; anchors.verticalCenter: parent.verticalCenter }
          PlainText {
            text: root.nightLight ? ("Night " + (root.nightLightTemp ? root.nightLightTemp + "K" : "On")) : "Night Light"
            color: root.nightLight ? root.pal.textBright : root.pal.text
            font.family: root.pal.fontFamily
            font.pixelSize: 11
            anchors.verticalCenter: parent.verticalCenter
          }
        }
        MouseArea { id: nlMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleNightLight() }
      }

      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 42
        radius: 14
        color: root.stayAwake ? root.pal.activeTile : (awMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceCard)
        GlassRim { cornerRadius: 14; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
        Row {
          anchors.centerIn: parent
          spacing: 7
          PlainText { text: root.stayAwake ? "󰅶" : "󰛊"; color: root.stayAwake ? root.pal.textBright : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 14; anchors.verticalCenter: parent.verticalCenter }
          PlainText {
            text: root.stayAwake ? "Awake: On" : "Stay Awake"
            color: root.stayAwake ? root.pal.textBright : root.pal.text
            font.family: root.pal.fontFamily
            font.pixelSize: 11
            anchors.verticalCenter: parent.verticalCenter
          }
        }
        MouseArea { id: awMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleStayAwake() }
      }
    }
  }
}
