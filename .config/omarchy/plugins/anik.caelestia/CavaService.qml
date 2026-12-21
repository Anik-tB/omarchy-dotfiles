import QtQuick
import Quickshell.Io

// Lazy Cava spectrum visualizer.
// Spawns `cava` ONLY when `active` is true (drawer open on Media tab & playing),
// and kills it immediately otherwise -> 0% idle CPU.
Item {
  id: root

  property bool active: false
  property int barCount: 28
  property var values: []

  function _zeros() {
    var arr = new Array(root.barCount)
    for (var i = 0; i < root.barCount; i++) arr[i] = 0
    return arr
  }

  Component.onCompleted: values = _zeros()

  readonly property string _conf: [
    "[general]",
    "bars = " + root.barCount,
    "framerate = 30",
    "autosens = 1",
    "[output]",
    "method = raw",
    "raw_target = /dev/stdout",
    "data_format = ascii",
    "ascii_max_range = 100",
    "bar_delimiter = 59",
    "[smoothing]",
    "integral = 65",
    "gravity = 120"
  ].join("\n")

  Process {
    id: cavaProc
    running: root.active
    command: [
      "sh", "-c",
      "printf '%s\\n' \"$1\" | exec cava -p /dev/stdin",
      "_",
      root._conf
    ]
    stdout: SplitParser {
      onRead: data => {
        if (!data || !root.active) return
        var parts = data.trim().split(";")
        var out = new Array(root.barCount)
        var n = Math.min(root.barCount, parts.length)
        for (var i = 0; i < n; i++) {
          var v = parseInt(parts[i], 10)
          out[i] = isNaN(v) ? 0 : Math.max(0, Math.min(1, v / 100.0))
        }
        for (var j = n; j < root.barCount; j++) out[j] = 0
        root.values = out
      }
    }
  }

  onActiveChanged: {
    if (!active) values = _zeros()
  }
}
