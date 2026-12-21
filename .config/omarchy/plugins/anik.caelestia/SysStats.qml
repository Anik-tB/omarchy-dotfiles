import QtQuick
import Quickshell.Io

// Ultra-light zero-daemon system telemetry.
// - Bar mode (5s): pure bash builtins read /proc/stat, /proc/meminfo, and the
//   cached thermal zone file -> ZERO subshell forks (no awk, cat, df, or ps).
// - Detailed mode (1.5s, only while Dashboard Overview/System is open): adds
//   /proc/net/dev + /proc/uptime.
// - Disk usage (df): fetched only on detailed open and every 30s thereafter.
// - Top processes (ps): fetched ONLY when System tab (topProcsActive) is visible.
Item {
  id: root

  property bool detailed: false
  property bool topProcsActive: false
  property bool barPolling: true

  property real cpuPct: 0          // 0..100
  property real ramPct: 0          // 0..100
  property real ramUsedGb: 0
  property real ramTotalGb: 0
  property int tempC: -1           // -1 if unavailable
  property real diskPct: 0         // 0..100
  property real diskUsedGb: 0
  property real diskTotalGb: 0
  property real downBps: 0
  property real upBps: 0
  property string uptimeText: ""
  property var topProcs: []        // [{name, cpu, memMb}]

  // Rolling 40-sample sparkline histories
  property var cpuHist: []
  property var ramHist: []
  property var downHist: []
  property var upHist: []

  // Internal delta state
  property real _prevIdle: 0
  property real _prevTotal: 0
  property real _prevRx: 0
  property real _prevTx: 0
  property real _prevMs: 0
  property int _maxSamples: 40
  property string _tzPath: ""
  property int _diskTick: 0
  property bool _didFirstDelta: false

  function pushHist(arr, v) {
    var next = arr.slice()
    next.push(v)
    if (next.length > root._maxSamples) next.shift()
    return next
  }

  function formatRate(bps) {
    if (bps < 1024) return Math.round(bps) + " B/s"
    if (bps < 1024 * 1024) return (bps / 1024).toFixed(1) + " KB/s"
    return (bps / (1024 * 1024)).toFixed(1) + " MB/s"
  }

  function pollLight() {
    if (lightProc.running) return
    lightProc.running = true
  }

  function pollDetailed() {
    if (!detailProc.running) detailProc.running = true
    if (root._diskTick === 0 && !diskProc.running) diskProc.running = true
    root._diskTick = (root._diskTick + 1) % 20
    if (root.topProcsActive && !topProc.running) topProc.running = true
  }

  // Pure bash builtins — ZERO child forks per sample!
  readonly property string _lightScript: [
    "read -r _ u n s i io irq sirq st _ < /proc/stat",
    "idle=$((i + io)); total=$((u + n + s + i + io + irq + sirq + st))",
    "mt=0; ma=0",
    "while read -r k v _; do",
    "  case \"$k\" in",
    "    MemTotal:) mt=$v ;;",
    "    MemAvailable:) ma=$v; break ;;",
    "  esac",
    "done < /proc/meminfo",
    "tz=\"$1\"; temp=-1",
    "if [ -n \"$tz\" ] && [ -r \"$tz\" ]; then",
    "  read -r tv < \"$tz\" && temp=$((tv / 1000))",
    "  [ \"$temp\" -le 5 ] || [ \"$temp\" -ge 130 ] && temp=-1",
    "fi",
    "echo \"$idle $total $mt $ma $temp\""
  ].join("\n")

  // Discover best CPU thermal zone path ONCE at startup
  Process {
    id: tzFindProc
    running: true
    command: [
      "bash", "-c",
      "best=''; fallback=''\n" +
      "for z in /sys/class/thermal/thermal_zone*; do\n" +
      "  [ -r \"$z/type\" ] && [ -r \"$z/temp\" ] || continue\n" +
      "  read -r ty < \"$z/type\"; read -r tv < \"$z/temp\" 2>/dev/null || continue\n" +
      "  c=$((tv / 1000)); [ \"$c\" -gt 5 ] && [ \"$c\" -lt 130 ] || continue\n" +
      "  case \"$ty\" in *x86_pkg*|*k10temp*|*tctl*|*cpu*|*core*) best=\"$z/temp\" ;; *) [ -z \"$fallback\" ] && fallback=\"$z/temp\" ;; esac\n" +
      "done\n" +
      "echo \"${best:-$fallback}\""
    ]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var p = text.trim()
        if (p) root._tzPath = p
        root.pollLight()
      }
    }
  }

  // Also read /proc/net/dev and /proc/uptime with pure bash builtins (0 child forks!)
  readonly property string _detailScript: [
    "rx=0; tx=0; n=0",
    "while IFS=: read -r iface rest; do",
    "  n=$((n + 1)); [ \"$n\" -le 2 ] && continue",
    "  iface=${iface##* }",
    "  case \"$iface\" in lo|docker*|br-*|veth*|virbr*) continue ;; esac",
    "  read -r r _ _ _ _ _ _ _ t _ <<< \"$rest\"",
    "  rx=$((rx + r)); tx=$((tx + t))",
    "done < /proc/net/dev",
    "read -r up _ < /proc/uptime",
    "echo \"$rx $tx ${up%%.*}\""
  ].join("\n")

  readonly property string _topScript: "ps -eo comm=,pcpu=,rss= --sort=-pcpu | awk '$1!=\"ps\" && $1!=\"sh\" && $1!=\"bash\" && $1!=\"awk\" && $2+0>0 {printf \"%s\\t%s\\t%.0f\\n\", $1, $2, $3/1024; n++; if(n==5) exit}'"

  Process {
    id: lightProc
    command: ["bash", "-c", root._lightScript, "_", root._tzPath]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var p = text.trim().split(/\s+/)
        if (p.length < 5) return
        var idle = Number(p[0]), total = Number(p[1])
        var mt = Number(p[2]), ma = Number(p[3])
        var temp = Number(p[4])

        if (root._prevTotal > 0 && total > root._prevTotal) {
          root.cpuPct = Math.max(0, Math.min(100, Math.round((1 - (idle - root._prevIdle) / (total - root._prevTotal)) * 100)))
          root._didFirstDelta = true
        } else if (!root._didFirstDelta) {
          firstDeltaTimer.restart()
        }
        root._prevIdle = idle
        root._prevTotal = total

        if (mt > 0) {
          var used = Math.max(0, mt - ma)
          root.ramTotalGb = mt / 1048576.0
          root.ramUsedGb = used / 1048576.0
          root.ramPct = (used * 100.0) / mt
        }
        root.tempC = Math.round(temp)

        root.cpuHist = root.pushHist(root.cpuHist, root.cpuPct / 100.0)
        root.ramHist = root.pushHist(root.ramHist, root.ramPct / 100.0)
      }
    }
  }

  Process {
    id: detailProc
    command: ["bash", "-c", root._detailScript]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var p = text.trim().split(/\s+/)
        if (p.length < 3) return
        var nowMs = Date.now()
        var rx = Number(p[0]), tx = Number(p[1])
        if (root._prevMs > 0 && nowMs > root._prevMs && rx >= root._prevRx && tx >= root._prevTx) {
          var sec = (nowMs - root._prevMs) / 1000.0
          root.downBps = Math.max(0, (rx - root._prevRx) / sec)
          root.upBps = Math.max(0, (tx - root._prevTx) / sec)
          root.downHist = root.pushHist(root.downHist, root.downBps)
          root.upHist = root.pushHist(root.upHist, root.upBps)
        }
        root._prevRx = rx
        root._prevTx = tx
        root._prevMs = nowMs

        var up = Math.max(0, Math.floor(Number(p[2])))
        var d = Math.floor(up / 86400), h = Math.floor((up % 86400) / 3600), m = Math.floor((up % 3600) / 60)
        root.uptimeText = d > 0 ? (d + "d " + h + "h") : (h > 0 ? (h + "h " + m + "m") : (m + "m"))
      }
    }
  }

  Process {
    id: diskProc
    command: ["df", "-Pk", "/"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = text.trim().split("\n")
        if (lines.length < 2) return
        var p = lines[1].trim().split(/\s+/)
        if (p.length < 4) return
        var totalKb = Number(p[1]), usedKb = Number(p[2])
        if (totalKb > 0) {
          root.diskTotalGb = totalKb / 1048576.0
          root.diskUsedGb = usedKb / 1048576.0
          root.diskPct = (usedKb * 100.0) / totalKb
        }
      }
    }
  }

  Process {
    id: topProc
    command: ["sh", "-c", root._topScript]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var out = []
        var lines = text.trim().split("\n")
        for (var i = 0; i < lines.length && out.length < 5; i++) {
          var p = lines[i].split("\t")
          if (p.length >= 3) out.push({ name: String(p[0]).slice(0, 20), cpu: Number(p[1]), memMb: Number(p[2]) })
        }
        root.topProcs = out
      }
    }
  }

  Timer {
    id: firstDeltaTimer
    interval: 500
    repeat: false
    onTriggered: root.pollLight()
  }

  Timer {
    interval: root.detailed ? 1500 : 5000
    running: root.barPolling || root.detailed
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      root.pollLight()
      if (root.detailed) root.pollDetailed()
    }
  }

  onDetailedChanged: {
    if (detailed) {
      _prevMs = 0
      _diskTick = 0
      pollLight()
      pollDetailed()
    } else {
      _prevMs = 0
    }
  }

  onTopProcsActiveChanged: {
    if (topProcsActive && detailed && !topProc.running) topProc.running = true
  }
}
