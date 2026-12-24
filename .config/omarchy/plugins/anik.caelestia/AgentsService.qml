import QtQuick
import Quickshell
import Quickshell.Io

// Real-time, zero-Python AI Agents usage service.
// Watches ~/.local/state/omarchy/agents/usage/*.json via native FileViews
// with parsedText dedup and atomic-rename recovery. Automatically runs
// `omarchy-agent-usage-update --limits-only` only for active, signed-in
// providers when stale, past reset, or on a safe interval (never hammers APIs).
Item {
  id: root
  visible: false

  property bool drawerOpen: false
  property var providers: []
  property bool refreshing: false
  property string statusNote: ""
  property double lastRefreshAtMs: 0
  property double newestFetchedAtMs: 0
  property var _records: ({})       // id -> raw parsed object
  property var _parsedTexts: ({})   // id -> last JSON text
  property var _resetAttempted: ({}) // "id|resetsAt" -> true (prevents reset loops)
  property bool _rebuildQueued: false
  property string _pendingKind: ""
  property var _pendingIds: []

  property var agentIds: []

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string usageDir: (Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")) + "/omarchy/agents/usage"

  // Wraps omarchy-agent-usage-update so Antigravity's sign-in is found.
  readonly property string updater: Qt.resolvedUrl("scripts/usage-update").toString().replace(/^file:\/\//, "")

  function _hasData(r) {
    if (!r || typeof r !== "object") return false
    var limits = Array.isArray(r.limits) ? r.limits : []
    var totalP = Number(r.totalPrompts || 0)
    var todayT = Number(r.todayTotalTokens || 0)
    return !!(r.ready || r.hasLocalStats || limits.length > 0 || totalP > 0 || todayT > 0)
  }

  function _scheduleRebuild() {
    if (_rebuildQueued) return
    _rebuildQueued = true
    Qt.callLater(function() {
      root._rebuildQueued = false
      root._rebuildProviders()
    })
  }

  function _rebuildProviders() {
    var out = []
    var newest = 0
    for (var id in _records) {
      var r = _records[id]
      if (!_hasData(r)) continue
      var fetched = Number(r.limitsFetchedAt || 0)
      if (isFinite(fetched) && fetched > newest) newest = fetched

      var recent = Array.isArray(r.recentDays) ? r.recentDays : []
      var bars = []
      var startIdx = Math.max(0, recent.length - 7)
      for (var i = startIdx; i < recent.length; i++) {
        if (recent[i] && typeof recent[i] === "object") {
          bars.push(Math.max(0, Number(recent[i].messageCount || 0)))
        }
      }

      var mu = (r.modelUsage && typeof r.modelUsage === "object") ? r.modelUsage : ({})
      var topModel = ""
      var topTok = -1
      for (var mk in mu) {
        var mv = mu[mk]
        if (!mv || typeof mv !== "object") continue
        var tok = Number(mv.inputTokens || 0) + Number(mv.outputTokens || 0) + Number(mv.cacheReadInputTokens || 0)
        if (tok > topTok) { topTok = tok; topModel = String(mk).slice(0, 28) }
      }

      var rawLimits = Array.isArray(r.limits) ? r.limits : []
      var limits = []
      for (var li = 0; li < rawLimits.length && li < 4; li++) {
        var lm = rawLimits[li]
        if (!lm || typeof lm !== "object") continue
        limits.push({
          label: String(lm.title || lm.label || "Limit").slice(0, 20),
          pct: Number(lm.percent || 0),
          resetsAt: String(lm.resetsAt || "")
        })
      }

      out.push({
        id: String(r.id || id),
        name: String(r.name || r.id || id).slice(0, 24),
        tier: String(r.tierLabel || "").slice(0, 16),
        account: String(r.accountName || "").slice(0, 36),
        status: String(r.usageStatusText || "").slice(0, 32),
        stale: r.limitsStale === true,
        fetchedAt: fetched,
        limits: limits,
        todayPrompts: Math.max(0, Math.round(Number(r.todayPrompts || 0))),
        todayTokens: Math.max(0, Math.round(Number(r.todayTotalTokens || 0))),
        totalPrompts: Math.max(0, Math.round(Number(r.totalPrompts || 0))),
        activeDays: Math.max(0, Math.round(Number(r.activeDays || 0))),
        bars: bars,
        topModel: topModel
      })
    }

    out.sort(function(a, b) {
      var aToday = (a.todayTokens > 0 || a.todayPrompts > 0) ? 0 : 1
      var bToday = (b.todayTokens > 0 || b.todayPrompts > 0) ? 0 : 1
      if (aToday !== bToday) return aToday - bToday
      var aLim = a.limits.length > 0 ? 0 : 1
      var bLim = b.limits.length > 0 ? 0 : 1
      if (aLim !== bLim) return aLim - bLim
      return b.totalPrompts - a.totalPrompts
    })

    root.newestFetchedAtMs = newest
    root.providers = out
  }

  function _ingest(agentId, rawText) {
    var txt = String(rawText || "")
    if (_records[agentId] && _parsedTexts[agentId] === txt) return
    if (!txt.trim()) {
      delete _records[agentId]
      delete _parsedTexts[agentId]
      _scheduleRebuild()
      return
    }
    try {
      var obj = JSON.parse(txt)
      if (obj && typeof obj === "object") {
        _records[agentId] = obj
        _parsedTexts[agentId] = txt
        _scheduleRebuild()
      }
    } catch (e) {}
  }

  function _autoRefreshIds() {
    var ids = []
    for (var i = 0; i < providers.length; i++) {
      var p = providers[i]
      if (!p || !p.id) continue
      // Skip providers whose saved auth already expired during background auto-ticks.
      if (String(p.status || "").toLowerCase().indexOf("expired") >= 0) continue
      ids.push(String(p.id))
    }
    // An empty record hides Antigravity, so keep checking it while it is hidden.
    if (!providers.some(p => p && p.id === "agy")) ids.push("agy")
    return ids
  }

  function refresh(force, autoOnly) {
    // A manual refresh names no agent, which checks every one, hidden ones too.
    var ids = autoOnly ? _autoRefreshIds() : []
    if (ids.length === 0 && autoOnly) return
    if (refreshProc.running) {
      if (force || _pendingKind === "") {
        _pendingKind = force ? "force" : "limits"
        _pendingIds = ids
      }
      return
    }
    var cmd = [root.updater]
    if (force) cmd.push("--force")
    else cmd.push("--limits-only")
    for (var i = 0; i < ids.length; i++) cmd.push(ids[i])
    root.refreshing = true
    root.lastRefreshAtMs = Date.now()
    if (!autoOnly || root.drawerOpen) root.statusNote = force ? "Full sync…" : "Refreshing…"
    refreshProc.command = cmd
    refreshProc.running = true
  }

  function maybeAutoRefresh(nowMs, isOpenTrigger) {
    if (refreshProc.running) return
    var ids = _autoRefreshIds()
    if (ids.length === 0) return

    // Check if any limit just crossed its resetsAt (with 15s grace & one-shot key)
    var pastReset = false
    for (var i = 0; i < providers.length; i++) {
      var p = providers[i]
      if (!p || ids.indexOf(p.id) < 0) continue
      var lims = p.limits || []
      for (var j = 0; j < lims.length; j++) {
        var rIso = String(lims[j].resetsAt || "")
        if (!rIso) continue
        var rMs = Date.parse(rIso)
        var rKey = p.id + "|" + rIso
        if (isFinite(rMs) && nowMs >= rMs + 15000 && !_resetAttempted[rKey]) {
          _resetAttempted[rKey] = true
          pastReset = true
        }
      }
    }

    if (pastReset && (nowMs - root.lastRefreshAtMs) >= 60000) {
      refresh(false, true)
      return
    }

    if (isOpenTrigger) {
      var staleAge = root.newestFetchedAtMs > 0 ? (nowMs - root.newestFetchedAtMs) : Infinity
      var sinceLastTry = nowMs - root.lastRefreshAtMs
      if (staleAge > 120000 && sinceLastTry > 60000) {
        refresh(false, true)
      }
    }
  }

  function reloadRecords() {
    for (var i = 0; i < fileInst.count; i++) {
      var item = fileInst.objectAt(i)
      if (item && item.reload) item.reload()
    }
  }

  function rescanDir() {
    if (!listProc.running) listProc.running = true
  }

  // Directory watch catches new agent JSON files AND atomic mktemp+mv renames!
  FileView {
    id: dirWatcher
    path: root.usageDir
    watchChanges: true
    printErrors: false
    onFileChanged: dirDebounce.restart()
  }

  Timer {
    id: dirDebounce
    interval: 250
    onTriggered: {
      root.rescanDir()
      root.reloadRecords()
    }
  }

  Process {
    id: listProc
    command: ["find", root.usageDir, "-maxdepth", "1", "-name", "*.json", "-printf", "%f\n"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var ids = []
        var lines = String(text || "").split("\n")
        for (var i = 0; i < lines.length; i++) {
          var name = lines[i].trim()
          if (name.slice(-5) === ".json") ids.push(name.slice(0, -5))
        }
        ids.sort()
        if (JSON.stringify(ids) !== JSON.stringify(root.agentIds)) {
          root.agentIds = ids
        }
      }
    }
  }

  // Native per-file watchers (zero Python, instant updates on change)
  Instantiator {
    id: fileInst
    model: root.agentIds
    delegate: QtObject {
      required property string modelData
      property FileView fv: FileView {
        path: root.usageDir + "/" + modelData + ".json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root._ingest(modelData, text())
        onLoadFailed: root._ingest(modelData, "")
      }
      function reload() { fv.reload() }
    }
  }

  Process {
    id: refreshProc
    onExited: code => {
      root.refreshing = false
      root.statusNote = code === 0 ? "Updated" : "Partial error"
      root.rescanDir()
      root.reloadRecords()
      noteClear.restart()
      if (root._pendingKind !== "") {
        var nextForce = root._pendingKind === "force"
        root._pendingKind = ""
        root._pendingIds = []
        root.refresh(nextForce, !nextForce)
      }
    }
  }

  Timer {
    id: noteClear
    interval: 2400
    onTriggered: root.statusNote = ""
  }

  // Safe periodic refresh: 3 min while drawer is open (respects Anthropic rate
  // limits), 10 min in background so data stays warm without wasting CPU/net.
  Timer {
    id: autoTimer
    interval: root.drawerOpen ? 180000 : 600000
    repeat: true
    running: true
    triggeredOnStart: false
    onTriggered: root.refresh(false, true)
  }

  // While drawer is open, check reset deadlines every 30s (no subprocess unless
  // a limit actually crossed resetsAt).
  Timer {
    interval: 30000
    repeat: true
    running: root.drawerOpen
    onTriggered: root.maybeAutoRefresh(Date.now(), false)
  }

  onDrawerOpenChanged: {
    if (drawerOpen) {
      reloadRecords()
      maybeAutoRefresh(Date.now(), true)
    }
  }

  Component.onCompleted: rescanDir()
}
