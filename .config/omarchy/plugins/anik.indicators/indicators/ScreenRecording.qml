import QtQuick
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Ui
import "../../anik.bar"

// Screen recording indicator with a live timer and pause.
// Left click = stop, right click = pause/resume (anik-screenrecord-pause).
BarIndicator {
  id: root

  AnikPalette { id: themePalette }

  property bool recording: false
  property bool paused: false
  property int elapsed: 0          // seconds actually recorded (pauses excluded)

  readonly property bool listening: recording && !paused && belongsInBlock

  readonly property var captureStreams: {
    if (!listening || !Pipewire.nodes) return []
    var nodes = Pipewire.nodes.values
    var streams = []
    for (var i = 0; i < nodes.length; i++) {
      if (nodes[i] && nodes[i].isStream && !nodes[i].isSink) streams.push(nodes[i])
    }
    return streams
  }

  readonly property var recordedMicrophone: {
    if (!listening || !Pipewire.linkGroups) return null
    var groups = Pipewire.linkGroups.values
    for (var i = 0; i < groups.length; i++) {
      var source = groups[i].source
      var stream = groups[i].target
      if (!source || !stream || !isRecorder(stream)) continue
      if (source.isSink || source.isStream || !source.audio) continue
      return source
    }
    return null
  }

  property real microphoneLevel: 0

  function isRecorder(node) {
    var binary = node.properties ? node.properties["application.process.binary"] : ""
    return binary === "gpu-screen-recorder" || binary === "wf-recorder"
  }

  function followPeak(peak) {
    var level = peak > 0 ? Math.max(0, Math.min(1, (60 * Math.log(peak) / Math.LN10 + 45) / 30)) : 0
    microphoneLevel = level > microphoneLevel ? level : microphoneLevel + (level - microphoneLevel) * 0.15
  }

  onRecordedMicrophoneChanged: if (!recordedMicrophone) microphoneLevel = 0

  readonly property string timeText: {
    const h = Math.floor(elapsed / 3600)
    const m = Math.floor((elapsed % 3600) / 60)
    const s = elapsed % 60
    const pad = n => (n < 10 ? "0" : "") + n
    return (h > 0 ? h + ":" : "") + pad(m) + ":" + pad(s)
  }

  active: recording
  activeText: paused ? "󰏤" : "󰻂"
  inactiveText: "󰻂"
  labelText: recording && !vertical ? timeText : ""
  activeTooltipText: paused ? "Paused · left click stop · right click resume"
                            : "Recording · left click stop · right click pause"
  inactiveTooltipText: "Screen Recording"

  // Red while live, normal text colour while paused.
  useActiveColor: recording && !paused
  activeColor: themePalette.barRose
  fontSize: recording && !vertical ? Style.font.body : Style.bar.iconFont
  fixedWidth: vertical ? -1
    : (recording ? Math.ceil(canvasSize + timeMetrics.advanceWidth + Style.space(4) + Style.spaceReal(horizontalMargin) * 2)
                 : Style.bar.statusSlot)

  TextMetrics {
    id: timeMetrics
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
    text: root.elapsed >= 3600 ? "0:00:00" : "00:00"
  }

  function refresh() {
    if (!root.bar || statusProc.running) return
    statusProc.running = true
  }

  onBarChanged: refresh()
  Component.onCompleted: refresh()

  Connections {
    target: root.indicatorHost
    ignoreUnknownSignals: true
    function onRefreshRequested() { root.refresh() }
  }

  Process {
    id: statusProc
    command: ["anik-screenrecord-pause", "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        const parts = text.trim().split(/\s+/)
        if (parts.length >= 2 && parts[0] !== "") {
          root.elapsed = parseInt(parts[0]) || 0
          root.paused = parts[1] === "1"
        }
      }
    }
    onExited: function(exitCode) {
      root.recording = exitCode === 0
      if (!root.recording) {
        root.paused = false
        root.elapsed = 0
      }
    }
  }

  // Tick locally every second; re-sync with the recorder every 5s.
  Timer {
    interval: 1000
    repeat: true
    running: root.recording
    property int ticks: 0
    onTriggered: {
      if (!root.paused) root.elapsed += 1
      if (++ticks % 5 === 0) root.refresh()
    }
  }

  PwObjectTracker { objects: root.captureStreams }

  PwNodePeakMonitor {
    node: root.recordedMicrophone
    enabled: !!root.recordedMicrophone
    onPeakChanged: root.followPeak(peak)
  }

  Rectangle {
    readonly property real size: root.glyphPaintedWidth * (1 + 0.4 * root.microphoneLevel)

    z: -1
    visible: root.listening && root.microphoneLevel > 0.02
    width: size
    height: size
    radius: size / 2
    x: (root.width - width) / 2 + root.opticalCenterErrorX
    y: (root.height - height) / 2 + root.opticalCenterErrorY
    color: themePalette.barText
    opacity: 0.5 * root.microphoneLevel
  }

  onPressed: function(button) {
    if (!root.bar) return
    if (button === Qt.RightButton && root.recording) {
      root.bar.run("anik-screenrecord-pause toggle")
      root.paused = !root.paused   // optimistic; the refresh confirms
      return
    }
    root.bar.run(root.recording ? "omarchy-capture-screenrecording --stop-recording" : "omarchy-menu toggle trigger.capture.screenrecord")
  }
}
