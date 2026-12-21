import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Active window inspector popout anchored below the left bar window peek.
// Uses explicit geometry so the info card and action buttons never fight.
// Floating a tiled window sizes & centers it inside the usable monitor area
// so it never stretches to 1920x1080 underneath the top bar.
Item {
  id: root

  required property CaelestiaPalette pal
  required property bool drawerOpen
  property string winAddress: ""
  property string winTitle: ""
  property string winClass: ""
  property int winWorkspace: 1
  property bool winFloating: false
  property bool winPinned: false
  property bool winMaximized: false
  property string winSize: ""
  property int floatW: 1280
  property int floatH: 740

  signal requestClose()

  implicitWidth: 320
  implicitHeight: 170

  function refresh() {
    if (!winProc.running) winProc.running = true
  }

  function safeAddr() {
    return /^0x[0-9a-fA-F]+$/.test(root.winAddress) ? root.winAddress : ""
  }

  function runBatch(cmds) {
    if (!cmds || cmds.length === 0) return
    var joined = cmds.map(function(c) { return "dispatch " + c }).join(" ; ")
    Quickshell.execDetached(["hyprctl", "--batch", joined])
  }

  function toggleFloat() {
    var addr = safeAddr()
    if (!addr) {
      Hyprland.dispatch('hl.dsp.window.float({ action = "toggle" })')
      recheckTimer.restart()
      return
    }
    var w = 'window = "address:' + addr + '"'
    if (root.winFloating) {
      var cmds = []
      if (root.winPinned) { cmds.push('hl.dsp.window.pin({ ' + w + ' })'); root.winPinned = false }
      cmds.push('hl.dsp.window.float({ ' + w + ', action = "toggle" })')
      root.winFloating = false
      runBatch(cmds)
    } else {
      root.winFloating = true
      runBatch([
        'hl.dsp.window.float({ ' + w + ', action = "toggle" })',
        'hl.dsp.window.resize({ ' + w + ', x = ' + root.floatW + ', y = ' + root.floatH + ' })',
        'hl.dsp.window.center({ ' + w + ' })',
        'hl.dsp.window.alter_zorder({ ' + w + ', mode = "top" })'
      ])
    }
    recheckTimer.restart()
  }

  function toggleMax() {
    var addr = safeAddr()
    if (!addr) Hyprland.dispatch('hl.dsp.window.fullscreen({ mode = "maximized" })')
    else Hyprland.dispatch('hl.dsp.window.fullscreen({ window = "address:' + addr + '", mode = "maximized" })')
    root.requestClose()
  }

  function togglePin() {
    var addr = safeAddr()
    if (!addr) {
      Hyprland.dispatch('hl.dsp.window.pin()')
      recheckTimer.restart()
      return
    }
    var w = 'window = "address:' + addr + '"'
    if (root.winPinned) {
      runBatch(['hl.dsp.window.pin({ ' + w + ' })'])
    } else if (!root.winFloating) {
      // Hyprland only pins floating windows — float, size & center first.
      runBatch([
        'hl.dsp.window.float({ ' + w + ', action = "toggle" })',
        'hl.dsp.window.resize({ ' + w + ', x = ' + root.floatW + ', y = ' + root.floatH + ' })',
        'hl.dsp.window.center({ ' + w + ' })',
        'hl.dsp.window.pin({ ' + w + ' })',
        'hl.dsp.window.alter_zorder({ ' + w + ', mode = "top" })'
      ])
    } else {
      runBatch([
        'hl.dsp.window.pin({ ' + w + ' })',
        'hl.dsp.window.alter_zorder({ ' + w + ', mode = "top" })'
      ])
    }
    recheckTimer.restart()
  }

  function closeWin() {
    var addr = safeAddr()
    if (!addr) Hyprland.dispatch('hl.dsp.window.close()')
    else Hyprland.dispatch('hl.dsp.window.close({ window = "address:' + addr + '" })')
    root.requestClose()
  }

  onDrawerOpenChanged: if (drawerOpen) refresh()

  readonly property string _infoSh: "aw=$(hyprctl activewindow -j 2>/dev/null || echo '{}'); mons=$(hyprctl monitors -j 2>/dev/null || echo '[]'); jq -nc --argjson aw \"$aw\" --argjson mons \"$mons\" '($aw.monitor // 0) as $mid | (($mons[] | select(.id == $mid)) // $mons[0] // {}) as $m | (($m.scale // 1) | if . > 0 then . else 1 end) as $s | ($m.reserved // [0,40,0,0]) as $r | ((($m.width // 1920)/$s) - ($r[0] // 0) - ($r[2] // 0)) as $uw | ((($m.height // 1080)/$s) - ($r[1] // 0) - ($r[3] // 0)) as $uh | $aw + {floatW: (([640, ([$uw*0.68, 1440] | min)] | max) | round), floatH: (([420, ([$uh*0.72, 880] | min)] | max) | round)}'"

  Process {
    id: winProc
    command: ["sh", "-c", root._infoSh]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          root.winAddress = String(d.address || "")
          root.winTitle = String(d.title || "Desktop")
          root.winClass = String(d.class || "none")
          root.winWorkspace = d.workspace ? Number(d.workspace.id || 1) : 1
          root.winFloating = !!d.floating
          root.winPinned = !!d.pinned
          root.winMaximized = Number(d.fullscreen || 0) === 1
          root.winSize = Array.isArray(d.size) ? (d.size[0] + "×" + d.size[1]) : ""
          if (Number(d.floatW) > 0) root.floatW = Number(d.floatW)
          if (Number(d.floatH) > 0) root.floatH = Number(d.floatH)
        } catch (e) {}
      }
    }
  }

  Timer {
    id: recheckTimer
    interval: 90
    onTriggered: root.refresh()
  }

  // Info Card (explicit top box)
  Rectangle {
    x: 14
    y: 14
    width: parent.width - 28
    height: 86
    radius: 16
    color: root.pal.surfaceCard
    GlassRim { cornerRadius: 16; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }

    Column {
      anchors.fill: parent
      anchors.margins: 12
      spacing: 4

      PlainText {
        width: parent.width
        text: root.winTitle || "No active window"
        color: root.pal.textBright
        font.family: root.pal.fontFamily
        font.pixelSize: 13
        font.weight: Font.DemiBold
        elide: Text.ElideRight
      }
      PlainText {
        width: parent.width
        text: root.winClass + "  ·  WS " + root.winWorkspace + (root.winSize ? "  ·  " + root.winSize : "")
        color: root.pal.accentHi
        font.family: root.pal.monoFont
        font.pixelSize: 10
        elide: Text.ElideRight
      }
      Row {
        spacing: 6
        topPadding: 2
        visible: root.winFloating || root.winPinned || root.winMaximized
        Rectangle {
          visible: root.winFloating
          radius: 6; color: root.pal.accentSoft
          implicitWidth: flTxt.implicitWidth + 12; implicitHeight: 18
          PlainText { id: flTxt; anchors.centerIn: parent; text: "Floating"; color: root.pal.accentHi; font.family: root.pal.fontFamily; font.pixelSize: 9 }
        }
        Rectangle {
          visible: root.winPinned
          radius: 6; color: root.pal.alpha(root.pal.ok, 0.22)
          implicitWidth: pnTxt.implicitWidth + 12; implicitHeight: 18
          PlainText { id: pnTxt; anchors.centerIn: parent; text: "Pinned"; color: root.pal.ok; font.family: root.pal.fontFamily; font.pixelSize: 9 }
        }
        Rectangle {
          visible: root.winMaximized
          radius: 6; color: root.pal.accentSoft
          implicitWidth: mxTxt.implicitWidth + 12; implicitHeight: 18
          PlainText { id: mxTxt; anchors.centerIn: parent; text: "Maximized"; color: root.pal.accent2; font.family: root.pal.fontFamily; font.pixelSize: 9 }
        }
      }
    }
  }

  // Action Buttons Row (explicit bottom box)
  Row {
    x: 14
    y: 110
    width: parent.width - 28
    height: 46
    spacing: 6

    readonly property real btnW: (width - 18) / 4

    Repeater {
      model: [
        { id: "float", icon: "󰹑", label: root.winFloating ? "Tile" : "Float", active: root.winFloating, danger: false },
        { id: "max", icon: "󰊓", label: "Max", active: root.winMaximized, danger: false },
        { id: "pin", icon: "󰐃", label: root.winPinned ? "Unpin" : "Pin", active: root.winPinned, danger: false },
        { id: "close", icon: "󰅖", label: "Close", active: false, danger: true }
      ]
      delegate: Rectangle {
        required property var modelData
        width: parent.btnW
        height: 46
        radius: 13
        color: modelData.danger
          ? (wbMa.containsMouse ? root.pal.alpha(root.pal.urgent, 0.30) : root.pal.surfaceCard)
          : (modelData.active ? root.pal.activeTile : (wbMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceCard))

        Column {
          anchors.centerIn: parent
          spacing: 2
          PlainText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: modelData.icon
            color: modelData.danger ? root.pal.urgent : (modelData.active ? root.pal.accentHi : root.pal.textBright)
            font.family: root.pal.iconFont
            font.pixelSize: 15
          }
          PlainText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: modelData.label
            color: modelData.danger ? root.pal.urgent : root.pal.textDim
            font.family: root.pal.fontFamily
            font.pixelSize: 9
          }
        }

        MouseArea {
          id: wbMa
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            if (modelData.id === "float") root.toggleFloat()
            else if (modelData.id === "max") root.toggleMax()
            else if (modelData.id === "pin") root.togglePin()
            else if (modelData.id === "close") root.closeWin()
          }
        }
      }
    }
  }
}
