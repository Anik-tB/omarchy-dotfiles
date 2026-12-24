import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.Commons as Commons

// Ultimate Merged Bar (zero-fork real-time architecture):
// - Transparent anik.bar visual identity (Electroharmonix clock dead-center,
//   Omarchy glyph, sliding-underline workspaces, CPU/Temp/RAM trio,
//   stayAwake/nightLight/battery, tray/agents/audio/mic/wifi/bt/monitor/bell/switch/power)
// - Native D-Bus/in-process state: Networking, Bluetooth, Pipewire, UPower,
//   Mpris, SystemTray, Hyprland, firstPartyServiceFor (idle, nightlight, notifications),
//   sysfs FileView backlight, and AgentsService FileView watchers.
// - Lazy-loaded floating rounded drawers (zero idle drawer/Canvas memory overhead).
Item {
  id: root

  // ── Omarchy `shell.bar` host contract ────────────────────────────────────
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var barWidgetRegistry: null
  property var pluginRegistry: null
  property var barConfig: ({})
  property var shell: null
  property var manifest: null

  property bool barHidden: false
  property string position: "top"
  readonly property int barHeight: 40
  readonly property int barSize: barHidden ? 0 : barHeight
  readonly property string fontFamily: Commons.Style.font.family
  property var activePopout: activeDrawer !== "" ? ({ owner: "anik.caelestia" }) : null

  readonly property var screenBarSizes: {
    var map = ({})
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) {
      if (screens[i] && screens[i].name) map[String(screens[i].name)] = root.barSize
    }
    return map
  }

  function drawn() { return true }
  function summonBarWidget(id) { return false }
  function hideBarWidget(id) { return false }
  function isBarWidgetOpen(id) { return false }
  function panelWidgetIdAt(section, index) { return "" }
  function cycleBackground() {}
  function debugBarGeometry() { return [] }
  function widgetSpans() { return "" }

  // ── Shared Shell State ───────────────────────────────────────────────────
  // "", "dashboard", "control", "monitor", "agents", "traymenu", "window", "session", "notif"
  property string activeDrawer: ""
  // The screen the open drawer belongs to. One at a time: two screens showing
  // it would each grab focus and close the other's.
  property string drawerScreen: ""
  property string _nextDrawerScreen: ""
  property int requestedDashTab: 0
  property int dashSyncRev: 0
  property string dashOriginKind: "clock" // "clock" | "stats"
  property string requestedControlPage: ""
  property int ctlSyncRev: 0
  property bool trayExpanded: false
  property var activeTrayItem: null
  property real trayMenuAnchorX: 0
  property date barNow: new Date()
  property var _fsScreens: ({})

  // ── Native In-Process Omarchy First-Party Service Proxies (ZERO forks!) ──
  readonly property var idleSvc: (shell && typeof shell.firstPartyServiceFor === "function")
    ? shell.firstPartyServiceFor("omarchy.idle") : null
  readonly property var nlSvc: (shell && typeof shell.firstPartyServiceFor === "function")
    ? shell.firstPartyServiceFor("omarchy.nightlight") : null
  readonly property var notifSvc: (shell && typeof shell.firstPartyServiceFor === "function")
    ? shell.firstPartyServiceFor("omarchy.notifications") : null
  readonly property var remoteSvc: (shell && typeof shell.firstPartyServiceFor === "function")
    ? shell.firstPartyServiceFor("omarchy.remote-session") : null

  // Real-time synced states (fallback booleans used only if proxy unavailable)
  property bool _fallbackStayAwake: false
  property bool _fallbackNightLight: false
  property var _fallbackNightLightTemp: null
  property bool _fileNotifDnd: false

  readonly property bool stayAwake: idleSvc ? !!idleSvc.stayAwake : _fallbackStayAwake
  readonly property bool nightLight: nlSvc ? !!nlSvc.enabled : _fallbackNightLight
  readonly property var nightLightTemp: nlSvc ? nlSvc.temperature : _fallbackNightLightTemp
  readonly property bool notifDnd: notifSvc ? !!notifSvc.doNotDisturb : _fileNotifDnd
  readonly property bool remoteSessionActive: !!(remoteSvc && remoteSvc.active)
  readonly property var remotePeers: (remoteSvc && Array.isArray(remoteSvc.peers)) ? remoteSvc.peers : []

  // ── Native Real-Time NetworkManager + resilient nmcli fallback ──────────
  readonly property var _netDevices: Networking.devices ? Networking.devices.values : []
  readonly property var wifiDevice: {
    var list = _netDevices
    var fallback = null
    for (var i = 0; i < list.length; i++) {
      var d = list[i]
      if (!d || d.type !== DeviceType.Wifi) continue
      if (d.connected) return d
      if (!fallback) fallback = d
    }
    return fallback
  }
  readonly property bool wifiOn: Networking.wifiEnabled === true
  readonly property bool wifiDevConnected: !!(wifiOn && wifiDevice && wifiDevice.connected)

  // Force QML dependency tracking on each WifiNetwork's reactive properties,
  // because Quickshell's ObjectModel.values does not re-emit on item property changes.
  readonly property string wifiNetStateKey: {
    if (!wifiOn || !wifiDevice || !wifiDevice.networks) return ""
    var nets = wifiDevice.networks.values
    var parts = []
    for (var i = 0; i < nets.length; i++) {
      var n = nets[i]
      if (n) parts.push((n.name || "") + ":" + (n.connected ? "1" : "0") + ":" + Math.round(Number(n.signalStrength || 0) * 100))
    }
    return parts.join("|")
  }
  readonly property var nativeWifiNet: {
    var _track = wifiNetStateKey
    if (!wifiOn || !wifiDevice || !wifiDevice.networks) return null
    var nets = wifiDevice.networks.values
    for (var i = 0; i < nets.length; i++) {
      if (nets[i] && nets[i].connected) return nets[i]
    }
    return null
  }
  readonly property string nativeWifiSsid: nativeWifiNet ? String(nativeWifiNet.name || "").slice(0, 28) : ""
  readonly property int nativeWifiSig: (nativeWifiNet && Number(nativeWifiNet.signalStrength || 0) > 0)
    ? Math.max(0, Math.min(100, Math.round(Number(nativeWifiNet.signalStrength) * 100)))
    : -1

  property string nmWifiSsid: ""
  property int nmWifiSig: -1

  readonly property bool wifiConnected: wifiOn && (wifiDevConnected || nativeWifiSsid !== "" || (!wifiDevice && nmWifiSsid !== ""))
  readonly property string wifiSsid: {
    if (!wifiOn) return ""
    if (nativeWifiSsid !== "") return nativeWifiSsid
    if (!wifiDevice || wifiDevice.connected) return nmWifiSsid
    return ""
  }
  readonly property int wifiSignalPct: nativeWifiSig >= 0 ? nativeWifiSig : (wifiConnected ? nmWifiSig : -1)

  function refreshWifiState() {
    if (!root.wifiOn) {
      root.nmWifiSsid = ""
      root.nmWifiSig = -1
      return
    }
    if (root.wifiDevice && !root.wifiDevice.connected && root.nativeWifiSsid === "") {
      root.nmWifiSsid = ""
      root.nmWifiSig = -1
      return
    }
    if (!wifiStatusProc.running) wifiStatusProc.running = true
  }

  onWifiOnChanged: {
    if (!wifiOn) {
      nmWifiSsid = ""
      nmWifiSig = -1
    } else {
      wifiPollSoon.restart()
    }
  }
  onWifiDevConnectedChanged: {
    if (!wifiDevConnected && nativeWifiSsid === "") {
      nmWifiSsid = ""
      nmWifiSig = -1
    } else {
      wifiPollSoon.restart()
    }
  }
  onWifiDeviceChanged: wifiPollSoon.restart()
  onNativeWifiSsidChanged: {
    if (nativeWifiSsid === "" && wifiOn) wifiPollSoon.restart()
  }

  Timer {
    id: wifiPollSoon
    interval: 120
    onTriggered: root.refreshWifiState()
  }

  Process {
    id: wifiStatusProc
    command: ["sh", "-c", "nmcli -t -f active,signal,ssid dev wifi list --rescan no 2>/dev/null | awk -F: '$1==\"yes\"{sig=$2; sub(/^yes:[^:]*:/, \"\"); print sig \"\\t\" $0; exit}'; echo '---'; nmcli -t -f TYPE,STATE,CONNECTION dev status 2>/dev/null | awk -F: '$1==\"wifi\" && $2==\"connected\"{sub(/^wifi:connected:/, \"\"); print $0; exit}'"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parts = String(text || "").split("---")
        var line1 = (parts[0] || "").trim()
        var line2 = (parts[1] || "").trim()
        var sig = -1
        var ssid = ""
        if (line1 !== "") {
          var tabIdx = line1.indexOf("\t")
          if (tabIdx >= 0) {
            var parsedSig = parseInt(line1.slice(0, tabIdx), 10)
            if (isFinite(parsedSig)) sig = Math.max(0, Math.min(100, parsedSig))
            ssid = line1.slice(tabIdx + 1).trim()
          }
        }
        if (ssid === "" && line2 !== "") ssid = line2
        root.nmWifiSsid = ssid.slice(0, 28)
        root.nmWifiSig = ssid !== "" ? sig : -1
      }
    }
  }

  // ── Native Real-Time BlueZ (ZERO forks, ZERO Python!) ────────────────────
  readonly property var btAdapter: Bluetooth.defaultAdapter
  readonly property bool btOn: !!(btAdapter && btAdapter.enabled)
  readonly property var _btConnectedDev: {
    if (!btOn || !Bluetooth.devices) return null
    var list = Bluetooth.devices.values
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].connected) return list[i]
    }
    return null
  }
  readonly property bool btConnected: _btConnectedDev !== null
  readonly property string btDeviceName: _btConnectedDev
    ? String(_btConnectedDev.name || _btConnectedDev.deviceName || "Connected").slice(0, 24) : ""

  // ── Backlight via sysfs FileView (discovered ONCE, ZERO polling forks!) ──
  property string _blDir: ""
  property real _blMax: 0
  property real brightnessFrac: -1

  function _readBrightnessVal(raw) {
    var v = Number(String(raw || "").trim())
    if (isFinite(v) && root._blMax > 0) {
      root.brightnessFrac = Math.max(0, Math.min(1, v / root._blMax))
    }
  }

  Process {
    id: blDiscoverProc
    running: true
    command: ["sh", "-c", "d=$(ls -1 /sys/class/backlight 2>/dev/null | head -n 1); [ -n \"$d\" ] && [ -r \"/sys/class/backlight/$d/max_brightness\" ] && echo \"$d $(cat /sys/class/backlight/$d/max_brightness)\" || true"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parts = text.trim().split(/\s+/)
        if (parts.length === 2 && Number(parts[1]) > 0) {
          root._blMax = Number(parts[1])
          root._blDir = "/sys/class/backlight/" + parts[0]
          blFile.reload()
        }
      }
    }
  }

  FileView {
    id: blFile
    path: root._blDir !== "" ? (root._blDir + "/brightness") : ""
    watchChanges: true
    printErrors: false
    onLoaded: root._readBrightnessVal(text())
    onFileChanged: reload()
  }

  // ── Audio via PipeWire reactive tracker (wpctl fallback ONLY if untyped) ─
  property real wpOutVol: 0
  property bool wpOutMuted: false
  property real wpInVol: 0
  property bool wpInMuted: false

  PwObjectTracker {
    objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource].filter(function(o) { return o !== null })
  }

  readonly property var audioSink: Pipewire.defaultAudioSink
  readonly property var audioSource: Pipewire.defaultAudioSource
  readonly property bool sinkHasAudio: !!(audioSink && audioSink.audio)
  readonly property bool sourceHasAudio: !!(audioSource && audioSource.audio)
  readonly property real outVol: sinkHasAudio ? Number(audioSink.audio.volume || 0) : wpOutVol
  readonly property bool outMuted: sinkHasAudio ? !!audioSink.audio.muted : wpOutMuted
  readonly property real inVol: sourceHasAudio ? Number(audioSource.audio.volume || 0) : wpInVol
  readonly property bool inMuted: sourceHasAudio ? !!audioSource.audio.muted : wpInMuted

  onSinkHasAudioChanged: if (!sinkHasAudio) audioPollSoon.restart()
  onSourceHasAudioChanged: if (!sourceHasAudio) audioPollSoon.restart()

  Timer {
    id: audioPollSoon
    interval: 80
    onTriggered: {
      if ((!root.sinkHasAudio || !root.sourceHasAudio) && !audioStatusProc.running)
        audioStatusProc.running = true
    }
  }

  Process {
    id: audioStatusProc
    command: ["sh", "-c", "wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null; echo ---; wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parts = text.split("---")
        var s = (parts[0] || "").trim()
        var m = s.match(/Volume:\s*([0-9.]+)/)
        if (m) {
          root.wpOutVol = Math.max(0, Math.min(1.5, Number(m[1])))
          root.wpOutMuted = s.indexOf("MUTED") >= 0
        }
        var src = (parts[1] || "").trim()
        var ms = src.match(/Volume:\s*([0-9.]+)/)
        if (ms) {
          root.wpInVol = Math.max(0, Math.min(1.5, Number(ms[1])))
          root.wpInMuted = src.indexOf("MUTED") >= 0
        }
      }
    }
  }

  function setOutVolume(v) {
    var clamped = Math.max(0, Math.min(1.0, Number(v || 0)))
    wpOutVol = clamped
    if (sinkHasAudio) {
      audioSink.audio.volume = clamped
    } else {
      Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", Math.round(clamped * 100) + "%"])
      audioPollSoon.restart()
    }
  }

  function toggleOutMute() {
    wpOutMuted = !outMuted
    if (sinkHasAudio) {
      audioSink.audio.muted = !audioSink.audio.muted
    } else {
      Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
      audioPollSoon.restart()
    }
  }

  function setInVolume(v) {
    var clamped = Math.max(0, Math.min(1.0, Number(v || 0)))
    wpInVol = clamped
    if (sourceHasAudio) {
      audioSource.audio.volume = clamped
    } else {
      Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SOURCE@", Math.round(clamped * 100) + "%"])
      audioPollSoon.restart()
    }
  }

  function toggleInMute() {
    wpInMuted = !inMuted
    if (sourceHasAudio) {
      audioSource.audio.muted = !audioSource.audio.muted
    } else {
      Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"])
      audioPollSoon.restart()
    }
  }

  // ── SINGLE Shared Notification State Mirror (no duplicate FileViews!) ────
  readonly property string notifDir: Quickshell.env("HOME") + "/.local/state/omarchy/notifications/"
  property var notifEntries: []
  property int notifLiveCount: 0
  property double notifNewestMs: 0
  property double _notifIgnoreDiskUntilMs: 0

  PersistentProperties {
    id: bellSeen
    reloadableId: "anik-caelestia-bell"
    property double at: 0
  }

  readonly property bool notifUnread: !notifDnd && (notifLiveCount > 0 || notifNewestMs > bellSeen.at)

  function _parseNotifList(raw) {
    try {
      var v = JSON.parse(raw || "[]")
      return Array.isArray(v) ? v : []
    } catch (e) {
      return []
    }
  }

  function syncNotifState() {
    var q = false
    try { q = JSON.parse(notifQuietFile.text() || "{}").dnd === true } catch (e) {}
    root._fileNotifDnd = q

    // Guard against stale pre-clear disk reads right after optimistic Clear
    if (Date.now() < root._notifIgnoreDiskUntilMs) return

    var live = _parseNotifList(notifLiveFile.text())
    var hist = _parseNotifList(notifHistFile.text())
    var newest = 0
    var merged = []

    for (var i = 0; i < live.length && merged.length < 30; i++) {
      var lv = live[i]
      if (!lv) continue
      var lTs = Number(lv.ts || lv.closed_ts || 0)
      merged.push({
        key: String(lv.key || ""),
        ts: lTs,
        closedTs: String(lv.closed_ts !== undefined ? lv.closed_ts : lTs),
        app: String(lv.app || lv.appName || "Notification").slice(0, 32),
        appIcon: String(lv.appIcon || ""),
        summary: String(lv.summary || "").slice(0, 120),
        body: String(lv.body || "").slice(0, 220),
        execArgv: String(lv.execArgv || ""),
        isLive: true
      })
    }

    for (var j = 0; j < hist.length; j++) {
      var h = hist[j]
      if (!h) continue
      var hTs = Number(h.closed_ts || h.ts || 0)
      newest = Math.max(newest, hTs * 1000)
      if (merged.length < 30) {
        merged.push({
          key: String(h.key || ""),
          ts: hTs,
          closedTs: String(h.closed_ts !== undefined ? h.closed_ts : hTs),
          app: String(h.app || h.appName || "Notification").slice(0, 32),
          appIcon: String(h.appIcon || ""),
          summary: String(h.summary || "").slice(0, 120),
          body: String(h.body || "").slice(0, 220),
          execArgv: String(h.execArgv || ""),
          isLive: false
        })
      }
    }

    root.notifLiveCount = live.length
    root.notifNewestMs = newest
    root.notifEntries = merged
  }

  function reloadNotifFiles() {
    notifLiveFile.reload()
    notifHistFile.reload()
    notifQuietFile.reload()
  }

  function optimisticClearNotifs() {
    root._notifIgnoreDiskUntilMs = Date.now() + 900
    root.notifEntries = []
    root.notifLiveCount = 0
    root.notifNewestMs = 0
    bellSeen.at = Date.now()
    notifClearGuardEnd.restart()
  }

  function optimisticDismissNotif(key, closedTs) {
    var next = []
    var liveN = 0
    for (var i = 0; i < root.notifEntries.length; i++) {
      var e = root.notifEntries[i]
      if (e.key === key && e.closedTs === closedTs) continue
      next.push(e)
      if (e.isLive) liveN++
    }
    root._notifIgnoreDiskUntilMs = Date.now() + 450
    root.notifEntries = next
    root.notifLiveCount = liveN
    notifClearGuardEnd.restart()
  }

  Timer {
    id: notifClearGuardEnd
    interval: 920
    onTriggered: {
      root._notifIgnoreDiskUntilMs = 0
      root.reloadNotifFiles()
    }
  }

  FileView {
    id: notifLiveFile
    path: root.notifDir + "live.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.syncNotifState()
    onFileChanged: reload()
  }
  FileView {
    id: notifHistFile
    path: root.notifDir + "history.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.syncNotifState()
    onFileChanged: reload()
  }
  FileView {
    id: notifQuietFile
    path: root.notifDir + "quiet.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.syncNotifState()
    onFileChanged: reload()
  }

  // ── Shared Hover Tooltip State ───────────────────────────────────────────
  property string tipText: ""
  property real tipCenterX: 0
  property var tipOwner: null
  property string tipScreen: ""

  Timer {
    id: clearTipGraceTimer
    interval: 45
    onTriggered: {
      root.tipOwner = null
      root.tipText = ""
    }
  }

  function _focusedScreenName() {
    var m = Hyprland.focusedMonitor
    if (m && m.name) return String(m.name)
    return Quickshell.screens.length > 0 ? String(Quickshell.screens[0].name) : ""
  }

  onActiveDrawerChanged: {
    drawerScreen = activeDrawer === "" ? "" : (_nextDrawerScreen || _focusedScreenName())
    _nextDrawerScreen = ""
    clearTipGraceTimer.stop()
    tipOwner = null
    tipText = ""
  }

  function setTip(owner, text, cx) {
    if (activeDrawer !== "") return
    clearTipGraceTimer.stop()
    tipOwner = owner
    tipScreen = _focusedScreenName()
    tipText = String(text || "")
    tipCenterX = Number(cx || 0)
  }
  function clearTip(owner) {
    if (tipOwner === owner) clearTipGraceTimer.restart()
  }

  // Merged live Anik + Morpho palette
  CaelestiaPalette { id: theme }

  // Active MPRIS player selection (prefer playing player)
  readonly property var mprisPlayers: Mpris.players ? Mpris.players.values : []
  readonly property var activePlayer: {
    var list = mprisPlayers
    if (!list || list.length === 0) return null
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].playbackState === MprisPlaybackState.Playing) return list[i]
    }
    return list[0]
  }
  readonly property bool mediaPlaying: !!(activePlayer && activePlayer.playbackState === MprisPlaybackState.Playing)
  property real mediaFrac: 0

  function _syncMediaFrac() {
    var p = root.activePlayer
    if (!p || !(p.length > 0)) {
      root.mediaFrac = 0
      return
    }
    root.mediaFrac = Math.max(0, Math.min(1, Number(p.position || 0) / Number(p.length)))
  }

  onActivePlayerChanged: _syncMediaFrac()
  onMediaPlayingChanged: _syncMediaFrac()

  Timer {
    interval: 1000
    repeat: true
    running: root.mediaPlaying && !root.barHidden && !root.allFullscreen
    triggeredOnStart: true
    onTriggered: root._syncMediaFrac()
  }

  // Battery info via UPower (real-time D-Bus)
  readonly property var batDevice: UPower.displayDevice
  readonly property bool hasBattery: !!(batDevice && batDevice.isPresent)
  readonly property int batPct: hasBattery ? Math.round((batDevice.percentage || 0) * 100) : -1
  readonly property bool batCharging: hasBattery && batDevice.state === UPowerDeviceState.Charging
  readonly property bool batPlugged: hasBattery && !UPower.onBattery && batDevice.state !== UPowerDeviceState.Discharging
  readonly property bool batFull: hasBattery && batPct >= 99 && (batDevice.state === UPowerDeviceState.FullyCharged || !UPower.onBattery)
  readonly property string batIconGlyph: {
    if (!hasBattery) return ""
    // Full solid 100% icon ONLY at >=99%; 90-98% uses step 8 so it never falsely shows full
    var idx = (batPct >= 99 || batFull) ? 9 : Math.max(0, Math.min(8, Math.floor(batPct / 11)))
    if (batCharging) {
      var ch = ["󰢜", "󰂆", "󰂇", "󰂈", "󰢝", "󰂉", "󰢞", "󰂊", "󰂋", "󰂅"]
      return ch[idx]
    }
    var dis = ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
    return dis[idx]
  }

  // Active window info via Wayland ToplevelManager
  readonly property var topLvl: ToplevelManager.activeToplevel
  // Terminal programs animate a spinner at the front of the title, several
  // frames a second. Without it the text holds still and the bar can rest.
  readonly property string activeWinTitle: topLvl
    ? String(topLvl.title || topLvl.appId || "").replace(/^[\u2800-\u28FF\u25D0-\u25D3\u25F4-\u25F7\u2722\u2733\u2736\u273B\u273D\u00B7*\s]+(?=\S)/, "")
    : ""

  // Track if every screen is in true fullscreen (pause bar telemetry polling!)
  readonly property bool allFullscreen: {
    var screens = Quickshell.screens
    if (!screens || screens.length === 0) return false
    for (var i = 0; i < screens.length; i++) {
      var nm = screens[i] ? String(screens[i].name || "") : ""
      if (!root._fsScreens[nm]) return false
    }
    return true
  }

  function _setScreenFs(name, fs) {
    if (!name) return
    if (!!_fsScreens[name] === !!fs) return
    var next = Object.assign({}, _fsScreens)
    next[name] = !!fs
    _fsScreens = next
  }

  // ── Shared Background Services (singleton on root, ZERO idle waste) ──────
  SysStats {
    id: sysStats
    barPolling: !root.barHidden && !root.allFullscreen
    detailed: root.activeDrawer === "dashboard" && (root.requestedDashTab === 0 || root.requestedDashTab === 2)
    topProcsActive: root.activeDrawer === "dashboard" && root.requestedDashTab === 2
  }

  AgentsService {
    id: agentsSvc
    drawerOpen: root.activeDrawer === "agents"
  }

  CavaService {
    id: cavaSvc
    barCount: 28
    active: root.activeDrawer === "dashboard" && root.requestedDashTab === 1 && root.mediaPlaying
  }

  LyricsService {
    id: lyricsSvc
    active: root.activeDrawer === "dashboard" && root.requestedDashTab === 1 && root.activePlayer !== null
    title: root.activePlayer ? String(root.activePlayer.trackTitle || "") : ""
    artist: root.activePlayer ? String(root.activePlayer.trackArtist || "") : ""
    durationSec: root.activePlayer ? Number(root.activePlayer.length || 0) : 0
  }

  WeatherService { id: weatherSvc }

  // ── Minute-Aligned Bar Clock (4× fewer wakeups + exact :00 rollover!) ────
  function _scheduleClockTick() {
    var now = new Date()
    root.barNow = now
    var msToNextMin = (60 - now.getSeconds()) * 1000 - now.getMilliseconds() + 250
    clockTickTimer.interval = Math.max(500, msToNextMin)
    clockTickTimer.restart()
  }

  Timer {
    id: clockTickTimer
    repeat: false
    onTriggered: root._scheduleClockTick()
  }

  // ── Direct / Fallback Toggle Actions ─────────────────────────────────────
  Process {
    id: btUnblockProc
    command: ["rfkill", "unblock", "bluetooth"]
    onExited: if (root.btAdapter) root.btAdapter.enabled = true
  }
  Process {
    id: nlFallbackStatusProc
    command: ["omarchy-shell", "nightlight", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          root._fallbackNightLight = !!d.enabled
          root._fallbackNightLightTemp = d.temperature !== undefined && d.temperature !== null ? Number(d.temperature) : null
        } catch (e) {}
      }
    }
  }
  Process {
    id: nlFallbackToggleProc
    command: ["omarchy-shell", "nightlight", "toggle"]
    onExited: if (!nlFallbackStatusProc.running) nlFallbackStatusProc.running = true
  }
  Process {
    id: idleFallbackStatusProc
    command: ["omarchy-shell", "idle", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { root._fallbackStayAwake = !!JSON.parse(text).stayAwake } catch (e) {}
      }
    }
  }
  Process {
    id: idleFallbackToggleProc
    command: ["omarchy-shell", "idle", "toggle"]
    onExited: if (!idleFallbackStatusProc.running) idleFallbackStatusProc.running = true
  }
  Process {
    id: dndFallbackToggleProc
    command: ["omarchy-shell", "notifications", "toggleDnd"]
    onExited: notifQuietFile.reload()
  }

  function toggleWifiRadio() {
    Networking.wifiEnabled = !root.wifiOn
  }

  function toggleBtRadio() {
    if (!btAdapter) return
    if (root.btOn) {
      btAdapter.enabled = false
    } else {
      btAdapter.enabled = true
      if (!btUnblockProc.running) btUnblockProc.running = true
    }
  }

  function toggleNightLight() {
    if (nlSvc) {
      nlSvc.setNightlight(!root.nightLight)
    } else if (!nlFallbackToggleProc.running) {
      root._fallbackNightLight = !root._fallbackNightLight
      nlFallbackToggleProc.running = true
    }
  }

  function toggleStayAwake() {
    if (idleSvc) {
      // idleEnabled=true means idle allowed (stayAwake=false)
      idleSvc.setIdleEnabled(root.stayAwake)
    } else if (!idleFallbackToggleProc.running) {
      root._fallbackStayAwake = !root._fallbackStayAwake
      idleFallbackToggleProc.running = true
    }
  }

  function toggleDnd() {
    if (notifSvc) {
      notifSvc.setDoNotDisturb(!root.notifDnd)
    } else if (!dndFallbackToggleProc.running) {
      dndFallbackToggleProc.running = true
    }
  }

  function setBrightnessLevel(frac) {
    var pct = Math.max(5, Math.min(100, Math.round(frac * 100)))
    brightnessFrac = pct / 100.0
    Quickshell.execDetached(["brightnessctl", "set", pct + "%"])
  }

  function runDetached(cmd) {
    if (!cmd) return
    Quickshell.execDetached(["sh", "-c", cmd])
  }

  function toggleDrawer(name) {
    clearTip(tipOwner)
    if (activeDrawer === name) {
      activeDrawer = ""
    } else {
      if (name === "dashboard") dashOriginKind = "clock"
      activeDrawer = name
      if ((name === "control" || name === "monitor") && root._blDir !== "") blFile.reload()
      if (name === "monitor" && !nlFallbackStatusProc.running) nlFallbackStatusProc.running = true
    }
  }

  function openDashTab(tab, fromStats) {
    clearTip(tipOwner)
    if (root.activeDrawer === "dashboard" && root.requestedDashTab === tab) {
      root.activeDrawer = ""
      return
    }
    root.dashOriginKind = fromStats ? "stats" : "clock"
    root.requestedDashTab = tab
    root.dashSyncRev++
    root.activeDrawer = "dashboard"
  }

  function toggleControlPage(sub) {
    clearTip(tipOwner)
    if (root.activeDrawer === "control" && root.requestedControlPage === sub) {
      root.activeDrawer = ""
      return
    }
    root.requestedControlPage = sub
    root.ctlSyncRev++
    root.activeDrawer = "control"
    if (root._blDir !== "") blFile.reload()
    if (root.wifiOn && root.nativeWifiSsid === "") wifiPollSoon.restart()
  }

  // ── Event-Driven Screen Recording State (ZERO idle polling!) ─────────────
  property bool recActive: false
  property bool recPaused: false
  property int recElapsed: 0
  property int _recPollLeft: 0
  readonly property string recTimeText: {
    var h = Math.floor(recElapsed / 3600)
    var m = Math.floor((recElapsed % 3600) / 60)
    var s = recElapsed % 60
    var p = function(n) { return (n < 10 ? "0" : "") + n }
    return (h > 0 ? h + ":" : "") + p(m) + ":" + p(s)
  }

  Process {
    id: recStatusProc
    command: ["anik-screenrecord-pause", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parts = text.trim().split(/\s+/)
        if (parts.length >= 2 && parts[0] !== "") {
          root.recElapsed = parseInt(parts[0], 10) || 0
          root.recPaused = parts[1] === "1"
        }
      }
    }
    onExited: code => {
      root.recActive = (code === 0)
      if (!root.recActive) {
        root.recPaused = false
        root.recElapsed = 0
      } else {
        root._recPollLeft = 0
      }
    }
  }

  Timer {
    id: recTickTimer
    interval: 1000
    repeat: true
    running: root.recActive
    property int ticks: 0
    onTriggered: {
      if (!root.recPaused) root.recElapsed += 1
      if (++ticks % 5 === 0 && !recStatusProc.running) recStatusProc.running = true
    }
  }

  Timer {
    id: recAwaitTimer
    interval: 1000
    repeat: true
    running: root._recPollLeft > 0
    onTriggered: {
      root._recPollLeft = Math.max(0, root._recPollLeft - 1)
      if (!recStatusProc.running) recStatusProc.running = true
    }
  }

  function refreshRecordingStatus() {
    if (!recStatusProc.running) recStatusProc.running = true
  }

  function toggleScreenRecordingMenu(directCapture) {
    if (root.recActive) {
      root.runDetached("omarchy-capture-screenrecording --stop-recording")
      root._recPollLeft = 4
    } else {
      root.runDetached(directCapture ? "omarchy-capture-screenrecording" : "omarchy-menu toggle trigger.capture.screenrecord")
      root._recPollLeft = 15
    }
  }

  // ── Reminder, Security Overrides & Dictation Indicator State ─────────────
  property int reminderCount: 0
  property string reminderTooltip: "Set Reminder"
  property bool pwLoginGranted: false
  property bool _pwLoginPending: false
  property bool pwSudoGranted: false
  property bool _pwSudoPending: false
  property string dictationState: "idle"
  readonly property bool dictationActive: dictationState === "recording" || dictationState === "streaming" || dictationState === "transcribing"
  readonly property string _voxtypeStatePath: {
    var xdg = Quickshell.env("XDG_RUNTIME_DIR")
    if (xdg && xdg.length > 0) return xdg + "/voxtype/state"
    var uid = Quickshell.env("UID")
    return "/run/user/" + (uid && uid.length > 0 ? uid : "1000") + "/voxtype/state"
  }

  FileView {
    id: voxtypeStateFile
    path: root._voxtypeStatePath
    watchChanges: true
    printErrors: false
    onLoaded: {
      var next = String(text() || "").trim()
      if (next.length > 0) root.dictationState = next
    }
    onLoadFailed: root.dictationState = "idle"
    onFileChanged: reload()
  }

  Process {
    id: reminderStatusProc
    command: ["omarchy-reminder", "show", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var d = JSON.parse(text || "{}")
          root.reminderCount = Number(d.count || 0)
          root.reminderTooltip = String(d.tooltip || "Set Reminder")
        } catch (e) {}
      }
    }
    onExited: code => {
      if (code !== 0) {
        root.reminderCount = 0
        root.reminderTooltip = "Set Reminder"
      }
    }
  }

  Process {
    id: pwLoginStatusProc
    command: ["omarchy-setup-security-passwordless-login", "--active"]
    onExited: (exitCode, exitStatus) => {
      root.pwLoginGranted = exitCode === 0 && exitStatus === 0
      if (root._pwLoginPending) {
        root._pwLoginPending = false
        Qt.callLater(root.refreshPasswordlessLogin)
      }
    }
  }

  Process {
    id: pwSudoStatusProc
    command: ["omarchy-sudo-passwordless", "--active"]
    onExited: (exitCode, exitStatus) => {
      root.pwSudoGranted = exitCode === 0 && exitStatus === 0
      if (root._pwSudoPending) {
        root._pwSudoPending = false
        Qt.callLater(root.refreshPasswordlessSudo)
      }
    }
  }

  Process {
    id: pwSudoDisableProc
    command: ["omarchy-sudo-passwordless", "--disable"]
    onExited: (exitCode, exitStatus) => {
      if (exitCode !== 0 || exitStatus !== 0) {
        Quickshell.execDetached(["omarchy-notification-send", "Couldn't turn off passwordless sudo", "Check sudo privileges and try again"])
      }
      root.refreshPasswordlessSudo()
    }
  }

  function refreshReminderStatus() {
    if (!reminderStatusProc.running) reminderStatusProc.running = true
  }

  function triggerReminderAction() {
    if (root.reminderCount > 0) Quickshell.execDetached(["omarchy-reminder", "show"])
    else Quickshell.execDetached(["omarchy-reminder", "-i"])
  }

  function refreshPasswordlessLogin() {
    if (pwLoginStatusProc.running) {
      root._pwLoginPending = true
      return
    }
    root._pwLoginPending = false
    pwLoginStatusProc.running = true
  }

  function disablePasswordlessLogin() {
    if (!root.pwLoginGranted) return
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", "omarchy-setup-security-passwordless-login", "--disable"])
  }

  function refreshPasswordlessSudo() {
    if (pwSudoStatusProc.running) {
      root._pwSudoPending = true
      return
    }
    root._pwSudoPending = false
    pwSudoStatusProc.running = true
  }

  function disablePasswordlessSudo() {
    if (!root.pwSudoGranted || pwSudoDisableProc.running) return
    pwSudoDisableProc.running = true
  }

  function refreshAllIndicators() {
    refreshRecordingStatus()
    refreshReminderStatus()
    refreshPasswordlessLogin()
    refreshPasswordlessSudo()
    if (remoteSvc && typeof remoteSvc.refresh === "function") remoteSvc.refresh()
    if (!idleSvc && !idleFallbackStatusProc.running) idleFallbackStatusProc.running = true
    if (!nlSvc && !nlFallbackStatusProc.running) nlFallbackStatusProc.running = true
  }

  Component.onCompleted: {
    if (bellSeen.at === 0) bellSeen.at = Date.now()
    _scheduleClockTick()
    refreshAllIndicators()
    if (!sinkHasAudio || !sourceHasAudio) audioPollSoon.restart()
    wifiPollSoon.restart()
  }

  IpcHandler {
    target: "omarchy.indicators"
    function refresh(): void { root.refreshAllIndicators() }
  }

  IpcHandler {
    target: "anik.caelestia"
    function toggleDashboard(): void { root.toggleDrawer("dashboard") }
    function dashboardTab(tab: int): void { root.openDashTab(tab, false) }
    function toggleControl(): void { root.toggleControlPage("") }
    function controlPage(sub: string): void { root.toggleControlPage(sub) }
    function toggleMonitor(): void { root.toggleDrawer("monitor") }
    function toggleAgents(): void { root.toggleDrawer("agents") }
    function toggleNotifications(): void { root.toggleDrawer("notif") }
    function toggleWindow(): void { root.toggleDrawer("window") }
    function toggleSession(): void { root.toggleDrawer("session") }
    // Opens a drawer on a named screen, e.g. openOn agents eDP-1
    function openOn(drawer: string, screen: string): void {
      root.activeDrawer = ""
      root._nextDrawerScreen = screen
      root.toggleDrawer(drawer)
    }
    function close(): void { root.activeDrawer = "" }
  }

  // Subtle vertical divider matching anik.bar (explicit y, zero Row anchor loops)
  component BarSep: Rectangle {
    width: 1
    height: 15
    y: Math.round((root.barHeight - height) / 2)
    color: theme.barHairline
  }

  // Hoverable icon slot: HoverHandler handles pointer tracking reliably across
  // sibling items without stealing clicks or cursorShape from MouseArea.
  component BarIcon: Item {
    id: bi
    property string glyph: ""
    property color iconColor: theme.barText
    property int px: 16
    property string fontName: theme.iconFont
    property bool showDot: false
    property color dotColor: theme.barActive
    property bool activeGlow: false
    property string tooltip: ""
    signal leftClick()
    signal rightClick()
    signal middleClick()
    signal scrolled(int deltaY)

    width: 28
    height: root.barHeight
    implicitWidth: 28
    implicitHeight: root.barHeight

    HoverHandler {
      id: biHover
      cursorShape: Qt.PointingHandCursor
      onHoveredChanged: {
        if (hovered && root.activeDrawer === "") {
          if (bi.tooltip !== "") {
            var p = bi.mapToItem(null, bi.width / 2, 0)
            root.setTip(bi, bi.tooltip, p.x)
          }
        } else {
          root.clearTip(bi)
        }
      }
    }

    onTooltipChanged: {
      if (biHover.hovered && root.activeDrawer === "" && tooltip !== "") {
        var p = bi.mapToItem(null, bi.width / 2, 0)
        root.setTip(bi, tooltip, p.x)
      }
    }

    property real hoverProg: biHover.hovered ? 1 : 0
    Behavior on hoverProg {
      NumberAnimation {
        duration: Commons.Style.duration(biHover.hovered ? 170 : 130)
        easing.type: Easing.Bezier
        easing.bezierCurve: Commons.Style.easeOut
      }
    }

    property real pressScale: biMa.pressed ? 0.9 : 1.0
    Behavior on pressScale {
      NumberAnimation {
        duration: Commons.Style.duration(140)
        easing.type: Easing.Bezier
        easing.bezierCurve: Commons.Style.easeOut
      }
    }

    Rectangle {
      anchors.centerIn: parent
      width: 28
      height: 28
      radius: width / 2
      color: theme.alpha(theme.barActive, bi.activeGlow ? 0.24 : 0.20)
      opacity: bi.activeGlow ? 1.0 : bi.hoverProg
      scale: bi.activeGlow ? 1.0 : (0.80 + 0.20 * bi.hoverProg)
    }

    PlainText {
      anchors.centerIn: parent
      text: bi.glyph
      color: bi.iconColor
      font.family: bi.fontName
      font.pixelSize: bi.px
      scale: bi.pressScale
    }

    Rectangle {
      visible: bi.showDot
      width: 7; height: 7; radius: 3.5
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: Math.round((root.barHeight - 28) / 2) + 2
      anchors.rightMargin: 2
      color: bi.dotColor
    }

    MouseArea {
      id: biMa
      anchors.fill: parent
      hoverEnabled: false
      acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
      cursorShape: Qt.PointingHandCursor
      onClicked: mouse => {
        if (mouse.button === Qt.RightButton) bi.rightClick()
        else if (mouse.button === Qt.MiddleButton) bi.middleClick()
        else bi.leftClick()
      }
      onWheel: wheel => bi.scrolled(wheel.angleDelta.y)
    }
  }

  // Dynamic Island liquid-morph container: expands cleanly ABOVE barStrip during
  // transition so bar icons never poke through, then settles cleanly at y=46
  // (below the 40px bar). Keeps inner content fixed at final size (120fps smooth).
  component IslandShell: Item {
    id: ish
    property bool shown: false
    property real originCenterX: 0
    property real originW: 30
    property real originH: 28
    property real originR: 14
    property real dstX: 0
    property real dstY: 46
    property real dstW: 360
    property real dstH: 360
    property real dstR: 22
    property bool warm: false
    default property alias content: innerHost.data

    onShownChanged: {
      if (shown) {
        warm = true
        coolTimer.stop()
      } else if (warm) {
        coolTimer.restart()
      }
    }

    Timer {
      id: coolTimer
      interval: 30000
      onTriggered: if (!ish.shown) ish.warm = false
    }

    // Build each drawer once in the background shortly after start, so the
    // first real open finds it compiled instead of stalling for over half a
    // second. It is then dropped like any other closed drawer.
    property int prewarmDelay: 2500
    Timer {
      interval: ish.prewarmDelay
      running: true
      onTriggered: if (!ish.shown && !ish.warm) { ish.warm = true; coolTimer.restart() }
    }

    property real prog: shown ? 1 : 0
    Behavior on prog {
      NumberAnimation {
        duration: Commons.Style.duration(ish.shown ? 220 : 150)
        easing.type: Easing.Bezier
        easing.bezierCurve: Commons.Style.easeOut
      }
    }

    readonly property real hostW: parent ? parent.width : 1920
    readonly property real origX: Math.max(8, Math.min(hostW - originW - 8, originCenterX - originW / 2))
    readonly property real origY: Math.round((root.barHeight - originH) / 2)
    readonly property real curR: originR + (dstR - originR) * prog
    readonly property real contentAlpha: Math.max(0, Math.min(1, (prog - 0.14) / 0.86))
    readonly property real contentScale: 0.95 + 0.05 * prog

    z: 20
    x: Math.round(origX + (dstX - origX) * prog)
    y: Math.round(origY + (dstY - origY) * prog)
    width: Math.round(originW + (dstW - originW) * prog)
    height: Math.round(originH + (dstH - originH) * prog)
    visible: prog > 0.005
    opacity: shown ? Math.min(1, prog * 5.0) : Math.min(1, prog * 2.5)

    GlassPane {
      anchors.fill: parent
      radius: ish.curR
      tint: theme.glassShell
      sheen: theme.glassSheenTop
      rimTop: theme.glassSheen
      rimMid: theme.glassBorder
      rimBot: theme.glassBorderBot
    }

    Item {
      anchors.fill: parent
      clip: true

      Item {
        id: innerHost
        width: ish.dstW
        height: ish.dstH
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        opacity: ish.contentAlpha
        scale: ish.contentScale
        transformOrigin: Item.Top
        z: 2
      }
    }
  }

  // ── Per-Screen Transparent Bar + Lazy-Loaded Floating Rounded Drawers ────
  Variants {
    model: Quickshell.screens

    delegate: Scope {
      id: screenScope
      required property ShellScreen modelData

      readonly property string screenName: modelData ? String(modelData.name || "") : ""
      readonly property var hyprMon: Hyprland.monitorFor(modelData)
      readonly property var activeWs: hyprMon ? hyprMon.activeWorkspace : null

      // Real fullscreen only (mode bit 2), including special workspaces
      readonly property bool hasFullscreen: {
        if (!hyprMon) return false
        var special = hyprMon.lastIpcObject ? hyprMon.lastIpcObject.specialWorkspace : null
        var specialName = special && special.name ? String(special.name) : ""
        if (specialName) {
          var all = Hyprland.toplevels ? Hyprland.toplevels.values : []
          for (var t = 0; t < all.length; t++) {
            var tl = all[t]
            if (!tl || !tl.workspace || tl.workspace.name !== specialName) continue
            if (tl.lastIpcObject && (Number(tl.lastIpcObject.fullscreen) & 2) !== 0) return true
          }
          return false
        }
        if (!activeWs || !activeWs.toplevels) return false
        var list = activeWs.toplevels.values
        for (var i = 0; i < list.length; i++) {
          if (list[i] && list[i].lastIpcObject && (Number(list[i].lastIpcObject.fullscreen) & 2) !== 0) return true
        }
        return false
      }

      onHasFullscreenChanged: root._setScreenFs(screenName, hasFullscreen)
      Component.onCompleted: root._setScreenFs(screenName, hasFullscreen)
      Component.onDestruction: root._setScreenFs(screenName, false)

      property real fsProg: hasFullscreen ? 1 : 0
      Behavior on fsProg { NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.OutCubic } }
      readonly property string drawer: root.drawerScreen === screenName ? root.activeDrawer : ""
      readonly property real effBarH: root.barHidden ? 0 : root.barHeight * (1 - fsProg)

      PanelWindow {
        id: overlayWin
        screen: screenScope.modelData
        // One pixel tall while idle, so the desktop is not composited under a
        // whole transparent screen. Unmapping it instead would rebuild its
        // graphics context, and stall, on every open.
        visible: !root.barHidden
        implicitHeight: busy || lingerTimer.running ? overlayRoot.height : 1
        readonly property bool busy: screenScope.drawer !== "" || tipPill.visible
          || dashShell.visible || ctlShell.visible || monShell.visible || agShell.visible
          || trayMenuShell.visible || notifShell.visible || winShell.visible || sesShell.visible
        onBusyChanged: if (!busy) lingerTimer.restart()
        Timer { id: lingerTimer; interval: 600 }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; left: true; right: true }
        WlrLayershell.namespace: "anik-caelestia-shell"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: screenScope.drawer !== "" ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        HyprlandFocusGrab {
          active: screenScope.drawer !== ""
          windows: [overlayWin, barWin]
          onCleared: root.activeDrawer = ""
        }

        // Track exact visible bar & active drawer items (instant pass-through on dismiss)
        mask: screenScope.hasFullscreen ? emptyMask : activeMask
        Region { id: emptyMask }
        Region {
          id: activeMask
          Region { item: dashShell.shown ? dashShell : null }
          Region { item: ctlShell.shown ? ctlShell : null }
          Region { item: monShell.shown ? monShell : null }
          Region { item: agShell.shown ? agShell : null }
          Region { item: trayMenuShell.shown ? trayMenuShell : null }
          Region { item: notifShell.shown ? notifShell : null }
          Region { item: winShell.shown ? winShell : null }
          Region { item: sesShell.shown ? sesShell : null }
        }

        // Sized from the screen, not the window, which has no size until mapped.
        Item {
          id: overlayRoot
          width: screenScope.modelData ? screenScope.modelData.width : 1920
          height: screenScope.modelData ? screenScope.modelData.height : 1080
          focus: screenScope.drawer !== ""
          Keys.onEscapePressed: root.activeDrawer = ""

          // Crisp floating hover tooltip pill (only while no drawer is open)
          Rectangle {
            id: tipPill
            readonly property bool shown: screenScope.drawer === "" && root.tipText !== "" && root.tipScreen === screenScope.screenName && !screenScope.hasFullscreen
            property string displayTip: ""
            property bool glideActive: false

            onShownChanged: {
              if (shown) Qt.callLater(function() { if (tipPill.shown) tipPill.glideActive = true })
            }
            onOpacityChanged: if (opacity <= 0.01 && !shown) glideActive = false

            Connections {
              target: root
              function onTipTextChanged() {
                if (root.tipText !== "") tipPill.displayTip = root.tipText
              }
            }

            visible: opacity > 0.01 || shown
            opacity: shown ? 1 : 0
            scale: shown ? 1.0 : 0.94
            transformOrigin: Item.Top
            z: 99
            y: Math.round(screenScope.effBarH + (shown ? 5 : 2))
            width: Math.max(40, tipLbl.implicitWidth + 18)
            height: 28
            x: Math.max(8, Math.min(parent.width - width - 8, Math.round(root.tipCenterX - width / 2)))
            radius: 12
            color: "transparent"

            GlassPane {
              anchors.fill: parent
              radius: 12
              tint: theme.glassShell
              sheen: theme.glassSheenTop
              rimTop: theme.glassSheen
              rimMid: theme.glassBorder
              rimBot: theme.glassBorderBot
            }

            Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(130); easing.type: Easing.OutCubic } }
            Behavior on scale {
              NumberAnimation {
                duration: Commons.Style.duration(150)
                easing.type: Easing.Bezier
                easing.bezierCurve: Commons.Style.easeOut
              }
            }
            Behavior on y {
              NumberAnimation {
                duration: Commons.Style.duration(150)
                easing.type: Easing.Bezier
                easing.bezierCurve: Commons.Style.easeOut
              }
            }
            Behavior on x {
              enabled: tipPill.glideActive
              NumberAnimation {
                duration: Commons.Style.duration(140)
                easing.type: Easing.Bezier
                easing.bezierCurve: Commons.Style.easeOut
              }
            }
            Behavior on width {
              enabled: tipPill.glideActive
              NumberAnimation {
                duration: Commons.Style.duration(140)
                easing.type: Easing.Bezier
                easing.bezierCurve: Commons.Style.easeOut
              }
            }

            PlainText {
              id: tipLbl
              anchors.centerIn: parent
              text: tipPill.displayTip
              color: theme.textBright
              font.family: theme.fontFamily
              font.pixelSize: 12
            }
          }

          // ── DYNAMIC ISLAND + ICON-ORIGIN MORPHING DRAWERS ──────────────
          IslandShell {
            id: dashShell
            prewarmDelay: 2500
            shown: screenScope.drawer === "dashboard"
            readonly property bool fromStats: root.dashOriginKind === "stats"
            originCenterX: fromStats
              ? (centerLeftRow.x + resPill.x + resPill.width / 2)
              : (clkPill.x + clkPill.width / 2)
            originW: fromStats ? resPill.width : clkPill.width
            originH: 28
            originR: 14
            dstW: dashLoader.item ? dashLoader.item.targetWidth : 710
            dstH: dashLoader.item ? dashLoader.item.targetHeight : 372
            dstX: Math.round((parent.width - dstW) / 2)
            dstY: Math.round(screenScope.effBarH + 6)
            dstR: 24

            Loader {
              id: dashLoader
              asynchronous: !dashShell.shown
              active: dashShell.shown || dashShell.prog > 0.005 || dashShell.warm
              width: dashShell.dstW
              height: dashShell.dstH
              sourceComponent: DashboardDrawer {
                pal: theme
                stats: sysStats
                weather: weatherSvc
                cava: cavaSvc
                lyrics: lyricsSvc
                activePlayer: root.activePlayer
                drawerOpen: dashShell.shown
                currentTab: root.requestedDashTab
                stayAwake: root.stayAwake
                nightLight: root.nightLight
                onCurrentTabChanged: if (dashShell.shown && root.requestedDashTab !== currentTab) root.requestedDashTab = currentTab
                onToggleStayAwake: root.toggleStayAwake()
                onToggleNightLight: root.toggleNightLight()
                onRunAction: cmd => root.runDetached(cmd)
                onRequestClose: root.activeDrawer = ""
                Connections {
                  target: root
                  function onDashSyncRevChanged() {
                    if (dashLoader.item) dashLoader.item.currentTab = root.requestedDashTab
                  }
                }
              }
            }
          }

          IslandShell {
            id: ctlShell
            prewarmDelay: 2900
            shown: screenScope.drawer === "control"
            originCenterX: {
              if (root.requestedControlPage === "audio") return rightBarRow.x + audioIcon.x + audioIcon.width / 2
              if (root.requestedControlPage === "wifi") return rightBarRow.x + wifiIcon.x + wifiIcon.width / 2
              if (root.requestedControlPage === "bt") return rightBarRow.x + btIcon.x + btIcon.width / 2
              return root.hasBattery
                ? (centerRightRow.x + batPill.x + batPill.width / 2)
                : (rightBarRow.x + audioIcon.x + audioIcon.width / 2)
            }
            originW: (root.requestedControlPage === "" && root.hasBattery) ? batPill.width : 30
            originH: 28
            originR: 14
            dstW: ctlLoader.item ? ctlLoader.item.targetWidth : 388
            dstH: ctlLoader.item ? ctlLoader.item.implicitHeight : 446
            dstX: Math.round(parent.width - dstW - 10)
            dstY: Math.round(screenScope.effBarH + 6)
            dstR: 22

            Loader {
              id: ctlLoader
              asynchronous: !ctlShell.shown
              active: ctlShell.shown || ctlShell.prog > 0.005 || ctlShell.warm
              width: ctlShell.dstW
              height: ctlShell.dstH
              sourceComponent: ControlDrawer {
                pal: theme
                drawerOpen: ctlShell.shown
                subPage: root.requestedControlPage
                stayAwake: root.stayAwake
                nightLight: root.nightLight
                wifiOn: root.wifiOn
                wifiSsid: root.wifiSsid
                wifiDevice: root.wifiDevice
                wifiSignalPct: root.wifiSignalPct
                btOn: root.btOn
                btConnected: root.btConnected
                btDeviceName: root.btDeviceName
                btAdapter: root.btAdapter
                brightnessFrac: root.brightnessFrac
                outVol: root.outVol
                outMuted: root.outMuted
                inVol: root.inVol
                inMuted: root.inMuted
                hasBattery: root.hasBattery
                batPct: root.batPct
                batCharging: root.batCharging
                batPlugged: root.batPlugged
                batFull: root.batFull
                batIconGlyph: root.batIconGlyph
                onSubPageChanged: if (ctlShell.shown && root.requestedControlPage !== subPage) root.requestedControlPage = subPage
                onSetOutVolume: v => root.setOutVolume(v)
                onToggleOutMute: root.toggleOutMute()
                onSetInVolume: v => root.setInVolume(v)
                onToggleInMute: root.toggleInMute()
                onToggleStayAwake: root.toggleStayAwake()
                onToggleNightLight: root.toggleNightLight()
                onToggleWifi: root.toggleWifiRadio()
                onToggleBt: root.toggleBtRadio()
                onSetBrightness: f => root.setBrightnessLevel(f)
                onRunAction: cmd => root.runDetached(cmd)
                onRequestClose: root.activeDrawer = ""
                Connections {
                  target: root
                  function onCtlSyncRevChanged() {
                    if (ctlLoader.item) ctlLoader.item.subPage = root.requestedControlPage
                  }
                }
              }
            }
          }

          IslandShell {
            id: monShell
            prewarmDelay: 4100
            shown: screenScope.drawer === "monitor"
            originCenterX: rightBarRow.x + monIcon.x + monIcon.width / 2
            dstW: monLoader.item ? monLoader.item.targetWidth : 348
            dstH: monLoader.item ? monLoader.item.targetHeight : 280
            dstX: Math.round(parent.width - dstW - 10)
            dstY: Math.round(screenScope.effBarH + 6)
            dstR: 22

            Loader {
              id: monLoader
              asynchronous: !monShell.shown
              active: monShell.shown || monShell.prog > 0.005 || monShell.warm
              width: monShell.dstW
              height: monShell.dstH
              sourceComponent: MonitorDrawer {
                pal: theme
                maxHeight: overlayRoot.height - monShell.dstY - 12
                drawerOpen: monShell.shown
                stayAwake: root.stayAwake
                nightLight: root.nightLight
                nightLightTemp: root.nightLightTemp
                brightnessFrac: root.brightnessFrac
                onToggleStayAwake: root.toggleStayAwake()
                onToggleNightLight: root.toggleNightLight()
                onSetBrightness: f => root.setBrightnessLevel(f)
                onRequestClose: root.activeDrawer = ""
              }
            }
          }

          IslandShell {
            id: agShell
            prewarmDelay: 3300
            shown: screenScope.drawer === "agents"
            originCenterX: rightBarRow.x + agIcon.x + agIcon.width / 2
            dstW: agLoader.item ? agLoader.item.targetWidth : 416
            dstH: agLoader.item ? agLoader.item.targetHeight : 590
            dstX: Math.round(parent.width - dstW - 10)
            dstY: Math.round(screenScope.effBarH + 6)
            dstR: 22

            Loader {
              id: agLoader
              asynchronous: !agShell.shown
              active: agShell.shown || agShell.prog > 0.005 || agShell.warm
              width: agShell.dstW
              height: agShell.dstH
              sourceComponent: AgentsDrawer {
                pal: theme
                agents: agentsSvc
                maxHeight: Math.min(820, overlayRoot.height - agShell.dstY - 12)
                drawerOpen: agShell.shown
                onRequestClose: root.activeDrawer = ""
              }
            }
          }

          IslandShell {
            id: trayMenuShell
            shown: screenScope.drawer === "traymenu"
            originCenterX: root.trayMenuAnchorX > 0 ? root.trayMenuAnchorX : (rightBarRow.x + 20)
            originW: 26
            originH: 26
            originR: 13
            dstW: trayMenuLoader.item ? trayMenuLoader.item.targetWidth : 260
            dstH: trayMenuLoader.item ? trayMenuLoader.item.targetHeight : 140
            dstX: Math.max(10, Math.min(parent.width - dstW - 10, Math.round(originCenterX - dstW / 2)))
            dstY: Math.round(screenScope.effBarH + 6)
            dstR: 18

            Loader {
              id: trayMenuLoader
              active: trayMenuShell.shown || trayMenuShell.prog > 0.005
              width: trayMenuShell.dstW
              height: trayMenuShell.dstH
              sourceComponent: TrayMenuDrawer {
                pal: theme
                drawerOpen: trayMenuShell.shown
                trayItem: root.activeTrayItem
                onRequestClose: root.activeDrawer = ""
              }
            }
          }

          IslandShell {
            id: notifShell
            prewarmDelay: 3700
            shown: screenScope.drawer === "notif"
            originCenterX: rightBarRow.x + bellIcon.x + bellIcon.width / 2
            dstW: notifLoader.item ? notifLoader.item.targetWidth : 356
            dstH: notifLoader.item ? notifLoader.item.targetHeight : 392
            dstX: Math.round(parent.width - dstW - 10)
            dstY: Math.round(screenScope.effBarH + 6)
            dstR: 22

            Loader {
              id: notifLoader
              asynchronous: !notifShell.shown
              active: notifShell.shown || notifShell.prog > 0.005 || notifShell.warm
              width: notifShell.dstW
              height: notifShell.dstH
              sourceComponent: NotificationsDrawer {
                pal: theme
                drawerOpen: notifShell.shown
                dnd: root.notifDnd
                entries: root.notifEntries
                liveCount: root.notifLiveCount
                onRunAction: cmd => root.runDetached(cmd)
                onSeenNow: bellSeen.at = Date.now()
                onRequestReload: root.reloadNotifFiles()
                onRequestClose: root.activeDrawer = ""
                onRequestToggleDnd: root.toggleDnd()
                onOptimisticClear: root.optimisticClearNotifs()
                onOptimisticDismiss: (key, closedTs) => root.optimisticDismissNotif(key, closedTs)
              }
            }
          }

          IslandShell {
            id: winShell
            prewarmDelay: 4500
            shown: screenScope.drawer === "window"
            originCenterX: leftBarRow.x + winPeek.x + Math.max(40, winPeek.width) / 2
            originW: Math.max(48, Math.min(224, winPeek.width))
            originH: 26
            originR: 13
            dstW: winLoader.item ? winLoader.item.implicitWidth : 320
            dstH: winLoader.item ? winLoader.item.implicitHeight : 170
            dstX: Math.round(Math.max(10, Math.min(parent.width - dstW - 10, originCenterX - dstW / 2)))
            dstY: Math.round(screenScope.effBarH + 6)
            dstR: 20

            Loader {
              id: winLoader
              asynchronous: !winShell.shown
              active: winShell.shown || winShell.prog > 0.005 || winShell.warm
              width: winShell.dstW
              height: winShell.dstH
              sourceComponent: WindowPopout {
                pal: theme
                drawerOpen: winShell.shown
                onRequestClose: root.activeDrawer = ""
              }
            }
          }

          IslandShell {
            id: sesShell
            prewarmDelay: 4900
            shown: screenScope.drawer === "session"
            originCenterX: rightBarRow.x + powerIcon.x + powerIcon.width / 2
            dstW: sesLoader.item ? sesLoader.item.implicitWidth : 224
            dstH: sesLoader.item ? sesLoader.item.implicitHeight : 274
            dstX: Math.round(parent.width - dstW - 10)
            dstY: Math.round(screenScope.effBarH + 6)
            dstR: 22

            Loader {
              id: sesLoader
              asynchronous: !sesShell.shown
              active: sesShell.shown || sesShell.prog > 0.005 || sesShell.warm
              width: sesShell.dstW
              height: sesShell.dstH
              sourceComponent: SessionDrawer {
                pal: theme
                onRunAction: cmd => root.runDetached(cmd)
                onRequestClose: root.activeDrawer = ""
              }
            }
          }

        }
      }

      // ── TOP BAR: fully transparent ─────────────────────────────
      PanelWindow {
        id: barWin
        screen: screenScope.modelData
        visible: !root.barHidden
        color: "transparent"
        exclusionMode: ExclusionMode.Auto
        anchors { top: true; left: true; right: true }
        implicitHeight: root.barHeight
        WlrLayershell.namespace: "anik-caelestia-bar"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region { item: screenScope.hasFullscreen ? null : barStrip }

        Item {
          anchors.fill: parent

          Item {
            id: barStrip
            z: 10
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: screenScope.effBarH
            opacity: screenScope.fsProg > 0.85 ? 0 : 1

            HoverHandler {
              id: barStripHover
              onHoveredChanged: if (!hovered) root.clearTip(root.tipOwner)
            }

            // LEFT: Omarchy glyph | Glowing Workspaces | Active Window Link
            Row {
              id: leftBarRow
              anchors.left: parent.left
              anchors.leftMargin: 12
              height: root.barHeight
              anchors.verticalCenter: parent.verticalCenter
              spacing: 10

              BarIcon {
                id: omarchyIcon
                glyph: "\ue900"
                fontName: theme.omarchyFont
                iconColor: theme.barText
                px: 18
                tooltip: "Menu · Right-click terminal"
                onLeftClick: root.runDetached("omarchy-menu toggle root")
                onRightClick: root.runDetached("xdg-terminal-exec")
              }

              BarSep {}

              // Active number + glowing gradient rail, cyan occupied nodes
              Item {
                id: wsStrip
                height: root.barHeight
                readonly property int cellW: 25
                readonly property var wsIds: {
                  var maxId = 5
                  var occupied = ({})
                  var values = Hyprland.workspaces ? Hyprland.workspaces.values : []
                  for (var i = 0; i < values.length; i++) {
                    var w = values[i]
                    if (!w || w.id < 1 || w.id > 10) continue
                    if (w.id > maxId) maxId = w.id
                    if (w.toplevels && w.toplevels.values.length > 0) occupied[w.id] = true
                  }
                  var arr = []
                  for (var k = 1; k <= maxId; k++) arr.push({ id: k, occ: !!occupied[k] })
                  return arr
                }
                readonly property int activeSlot: {
                  if (!screenScope.activeWs) return 0
                  for (var i = 0; i < wsIds.length; i++) {
                    if (wsIds[i].id === screenScope.activeWs.id) return i
                  }
                  return 0
                }
                width: wsIds.length * cellW
                implicitWidth: width

                // Glowing dual-tone gradient underline
                Rectangle {
                  height: 2
                  width: 16
                  radius: 1
                  anchors.bottom: parent.bottom
                  anchors.bottomMargin: Math.round((root.barHeight - 28) / 2) + 2
                  x: wsStrip.activeSlot * wsStrip.cellW + (wsStrip.cellW - width) / 2
                  gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: theme.barActive }
                    GradientStop { position: 1.0; color: theme.barRam }
                  }
                  Behavior on x {
                    NumberAnimation {
                      duration: Commons.Style.duration(220)
                      easing.type: Easing.Bezier
                      easing.bezierCurve: Commons.Style.easeOut
                    }
                  }
                }

                WheelHandler {
                  onWheel: event => {
                    if (event.angleDelta.y > 0) Hyprland.dispatch('hl.dsp.focus({ workspace = "m-1" })')
                    else if (event.angleDelta.y < 0) Hyprland.dispatch('hl.dsp.focus({ workspace = "m+1" })')
                  }
                }

                Row {
                  anchors.fill: parent
                  Repeater {
                    model: wsStrip.wsIds
                    delegate: Item {
                      required property var modelData
                      readonly property bool active: screenScope.activeWs !== null && screenScope.activeWs.id === modelData.id
                      readonly property bool occ: modelData.occ
                      width: wsStrip.cellW
                      height: wsStrip.height

                      PlainText {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -1
                        text: String(modelData.id)
                        color: theme.barActive
                        font.family: theme.monoFont
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        opacity: active ? 1 : 0
                        scale: active ? 1 : 0.65
                        Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(160) } }
                        Behavior on scale { NumberAnimation { duration: Commons.Style.duration(180); easing.type: Easing.OutCubic } }
                      }

                      Rectangle {
                        anchors.centerIn: parent
                        width: occ ? 7 : (wsMa.containsMouse ? 6 : 4)
                        height: width
                        radius: width / 2
                        color: occ ? theme.barRam : theme.barMuted
                        opacity: active ? 0 : (occ ? 0.92 : (wsMa.containsMouse ? 0.86 : 0.62))
                        Behavior on width { NumberAnimation { duration: Commons.Style.duration(140); easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(140) } }
                      }

                      MouseArea {
                        id: wsMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Hyprland.dispatch('hl.dsp.focus({ workspace = "' + modelData.id + '" })')
                      }
                    }
                  }
                }
              }

              // Active window peek (collision-guarded against centerLeftRow)
              Item {
                id: winPeek
                readonly property real _room: Math.max(0, centerLeftRow.x - (12 + omarchyIcon.width + 10 + 1 + 10 + wsStrip.width + 10) - 14)
                readonly property real maxW: Math.min(228, _room)
                visible: root.activeWinTitle !== "" && maxW >= 56
                height: root.barHeight
                width: Math.min(maxW, winTxt.implicitWidth + 26)
                implicitWidth: width

                HoverHandler {
                  id: winPeekHover
                  cursorShape: Qt.PointingHandCursor
                  onHoveredChanged: {
                    if (hovered) {
                      var p = winPeek.mapToItem(null, winPeek.width / 2, 0)
                      root.setTip(winPeek, "Window controls", p.x)
                    } else {
                      root.clearTip(winPeek)
                    }
                  }
                }

                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width
                  height: 26
                  radius: 13
                  color: root.activeDrawer === "window" || winPeekHover.hovered ? theme.alpha(theme.barActive, 0.16) : "transparent"
                  Behavior on color { ColorAnimation { duration: Commons.Style.duration(120) } }
                }

                Row {
                  id: winRow
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  anchors.leftMargin: 7
                  spacing: 6

                  Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 5
                    height: 5
                    radius: 2.5
                    color: theme.barBattery
                  }

                  PlainText {
                    id: winTxt
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, winPeek.width - 25)
                    elide: Text.ElideRight
                    text: root.activeWinTitle
                    color: theme.alpha(theme.textBright, winPeekHover.hovered || root.activeDrawer === "window" ? 0.98 : 0.80)
                    font.family: theme.fontFamily
                    font.pixelSize: 13
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: false
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.toggleDrawer("window")
                }
              }
            }

            // ── TRUE DEAD-CENTER TRANSPARENT CLOCK CORE ────────────────────
            Item {
              id: clkPill
              anchors.horizontalCenter: parent.horizontalCenter
              anchors.verticalCenter: parent.verticalCenter
              height: root.barHeight
              width: clkLine.implicitWidth + 22
              implicitWidth: width
              Behavior on width {
                NumberAnimation {
                  duration: Commons.Style.duration(200)
                  easing.type: Easing.Bezier
                  easing.bezierCurve: Commons.Style.easeOut
                }
              }

              HoverHandler {
                id: clkHover
                cursorShape: Qt.PointingHandCursor
                onHoveredChanged: {
                  if (hovered) {
                    var p = clkPill.mapToItem(null, clkPill.width / 2, 0)
                    root.setTip(clkPill, "Dashboard · Right-click Media", p.x)
                  } else {
                    root.clearTip(clkPill)
                  }
                }
              }

              readonly property bool islandActive: root.activeDrawer === "dashboard" && root.requestedDashTab !== 2

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 28
                radius: 14
                color: clkPill.islandActive
                  ? theme.alpha(theme.barActive, 0.22)
                  : (clkHover.hovered ? theme.alpha(theme.barActive, 0.16) : "transparent")
                Behavior on color { ColorAnimation { duration: Commons.Style.duration(140) } }
              }

              Row {
                id: clkLine
                anchors.centerIn: parent
                spacing: 8

                // Left node: reactive 3-bar equalizer while playing, rotated cyan node when idle
                Rectangle {
                  visible: !root.mediaPlaying
                  anchors.verticalCenter: parent.verticalCenter
                  width: 5
                  height: 5
                  radius: 1
                  rotation: 45
                  color: theme.barRam
                  opacity: 0.85
                }

                Row {
                  visible: root.mediaPlaying
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: 2
                  height: 14
                  Repeater {
                    model: 3
                    delegate: Rectangle {
                      required property int index
                      width: 2.5
                      radius: 1.25
                      color: index === 1 ? theme.barRam : theme.barActive
                      anchors.verticalCenter: parent.verticalCenter
                      property real lvl: 0.4
                      height: 4 + lvl * 10
                      SequentialAnimation on lvl {
                        running: root.mediaPlaying && !screenScope.hasFullscreen && !root.barHidden && Commons.Style.duration(300) > 0
                        loops: Animation.Infinite
                        NumberAnimation { to: 1.0; duration: 310 + index * 90; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 0.2; duration: 350 + index * 65; easing.type: Easing.InOutSine }
                      }
                    }
                  }
                }

                PlainText {
                  anchors.verticalCenter: parent.verticalCenter
                  text: Qt.formatDateTime(root.barNow, "dddd h:mm AP").toUpperCase()
                  color: theme.barClock
                  font.family: theme.clockFont
                  font.pixelSize: 16
                  font.letterSpacing: 0.6
                }

                // Symmetric right cyber node
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: 5
                  height: 5
                  radius: 1
                  rotation: 45
                  color: root.mediaPlaying ? theme.barBattery : theme.barActive
                  opacity: 0.85
                }
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: false
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => {
                  if (mouse.button === Qt.RightButton) root.openDashTab(1, false)
                  else if (root.activeDrawer === "dashboard" && root.requestedDashTab !== 2) root.activeDrawer = ""
                  else root.openDashTab(0, false)
                }
              }
            }

            // The load bars step rather than glide: easing a 2px line redrew the
            // whole bar 30 times per sample, most of the shell's idle work.
            // CENTER-LEFT: CPU + micro load bar · Temp · RAM + micro load bar |
            Row {
              id: centerLeftRow
              anchors.right: clkPill.left
              anchors.rightMargin: 12
              anchors.verticalCenter: parent.verticalCenter
              height: root.barHeight
              spacing: 12

              Item {
                id: resPill
                height: root.barHeight
                width: resLine.implicitWidth + 14
                implicitWidth: width

                HoverHandler {
                  id: resHover
                  cursorShape: Qt.PointingHandCursor
                  onHoveredChanged: {
                    if (hovered) {
                      var p = resPill.mapToItem(null, resPill.width / 2, 0)
                      root.setTip(resPill, "System monitor", p.x)
                    } else {
                      root.clearTip(resPill)
                    }
                  }
                }

                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width
                  height: 28
                  radius: 14
                  color: (root.activeDrawer === "dashboard" && root.requestedDashTab === 2) || resHover.hovered ? theme.alpha(theme.barActive, 0.20) : "transparent"
                  Behavior on color { ColorAnimation { duration: Commons.Style.duration(130) } }
                }

                Row {
                  id: resLine
                  anchors.centerIn: parent
                  spacing: 6

                  Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    Row {
                      id: cpuTxtRow
                      spacing: 5
                      PlainText { text: "CPU"; color: theme.alpha(theme.barText, 0.82); font.family: theme.monoFont; font.pixelSize: 13; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                      PlainText { text: Math.round(sysStats.cpuPct) + "%"; color: sysStats.cpuPct > 80 ? theme.urgent : theme.barCpu; font.family: theme.monoFont; font.pixelSize: 14; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Rectangle {
                      width: cpuTxtRow.implicitWidth
                      height: 2
                      radius: 1
                      color: theme.alpha(theme.barText, 0.14)
                      Rectangle {
                        height: parent.height
                        width: Math.round(parent.width * Math.max(0.04, Math.min(1, sysStats.cpuPct / 100.0)))
                        radius: 1
                        color: sysStats.cpuPct > 80 ? theme.urgent : theme.barCpu
                      }
                    }
                  }

                  PlainText { visible: sysStats.tempC > 0; text: "·"; color: theme.alpha(theme.barText, 0.45); font.family: theme.monoFont; font.pixelSize: 14; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                  PlainText { visible: sysStats.tempC > 0; text: sysStats.tempC + "°C"; color: sysStats.tempC > 75 ? theme.urgent : theme.barTemp; font.family: theme.monoFont; font.pixelSize: 14; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }

                  Item { width: 6; height: 1 }

                  Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    Row {
                      id: ramTxtRow
                      spacing: 5
                      PlainText { text: "RAM"; color: theme.alpha(theme.barText, 0.82); font.family: theme.monoFont; font.pixelSize: 13; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                      PlainText { text: Math.round(sysStats.ramPct) + "%"; color: sysStats.ramPct > 85 ? theme.warn : theme.barRam; font.family: theme.monoFont; font.pixelSize: 14; font.weight: Font.Bold; anchors.verticalCenter: parent.verticalCenter }
                    }
                    Rectangle {
                      width: ramTxtRow.implicitWidth
                      height: 2
                      radius: 1
                      color: theme.alpha(theme.barText, 0.14)
                      Rectangle {
                        height: parent.height
                        width: Math.round(parent.width * Math.max(0.04, Math.min(1, sysStats.ramPct / 100.0)))
                        radius: 1
                        color: sysStats.ramPct > 85 ? theme.warn : theme.barRam
                      }
                    }
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: false
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.openDashTab(2, true)
                }
              }

              BarSep {}
            }

            // CENTER-RIGHT: | Indicators (collapsed dot -> hover-expand) Battery
            Row {
              id: centerRightRow
              anchors.left: clkPill.right
              anchors.leftMargin: 12
              anchors.verticalCenter: parent.verticalCenter
              height: root.barHeight
              spacing: 6

              BarSep {}

              Item { width: 2; height: 1 }

              IndicatorStrip {
                id: indStrip
                pal: theme
                barHeight: root.barHeight
                stayAwake: root.stayAwake
                notifDnd: root.notifDnd
                nightLight: root.nightLight
                nightLightTemp: root.nightLightTemp
                reminderCount: root.reminderCount
                reminderTooltip: root.reminderTooltip
                remoteSessionActive: root.remoteSessionActive
                remotePeers: root.remotePeers
                recActive: root.recActive
                recPaused: root.recPaused
                recTimeText: root.recTimeText
                pwLoginGranted: root.pwLoginGranted
                pwSudoGranted: root.pwSudoGranted
                dictationState: root.dictationState
                dictationActive: root.dictationActive
                onToggleStayAwake: root.toggleStayAwake()
                onToggleDnd: root.toggleDnd()
                onToggleNightLight: root.toggleNightLight()
                onTriggerReminder: root.triggerReminderAction()
                onTriggerRecording: direct => root.toggleScreenRecordingMenu(direct)
                onToggleRecordingPause: {
                  root.runDetached("anik-screenrecord-pause toggle")
                  root.recPaused = !root.recPaused
                }
                onDisablePwLogin: root.disablePasswordlessLogin()
                onDisablePwSudo: root.disablePasswordlessSudo()
                onOpenDictationConfig: root.runDetached("omarchy-voxtype-config")
                onTipRequested: (owner, txt, cx) => root.setTip(owner, txt, cx)
                onTipCleared: owner => root.clearTip(owner)
              }

              Item {
                id: batPill
                visible: root.hasBattery
                height: root.barHeight
                width: batLine.implicitWidth + 14
                implicitWidth: width

                HoverHandler {
                  id: batHover
                  cursorShape: Qt.PointingHandCursor
                  onHoveredChanged: {
                    if (hovered) {
                      var p = batPill.mapToItem(null, batPill.width / 2, 0)
                      var stateTxt = root.batCharging ? " (charging)" : (root.batFull ? " (full)" : (root.batPlugged ? " (plugged in)" : ""))
                      root.setTip(batPill, "Battery " + root.batPct + "%" + stateTxt + " · Control Center", p.x)
                    } else {
                      root.clearTip(batPill)
                    }
                  }
                }

                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width
                  height: 28
                  radius: 14
                  color: (root.activeDrawer === "control" && root.requestedControlPage === "") || batHover.hovered ? theme.alpha(theme.barActive, 0.22) : "transparent"
                  Behavior on color { ColorAnimation { duration: Commons.Style.duration(110) } }
                }

                Row {
                  id: batLine
                  anchors.centerIn: parent
                  spacing: 5
                  PlainText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.batPct + "%"
                    color: root.batPct <= 20 && !root.batCharging ? theme.urgent : theme.barBattery
                    font.family: theme.monoFont
                    font.pixelSize: 14
                    font.weight: Font.Bold
                  }
                  PlainText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.batIconGlyph
                    color: root.batPct <= 20 && !root.batCharging ? theme.urgent : theme.barBattery
                    font.family: theme.iconFont
                    font.pixelSize: 17
                  }
                }

                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: false
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.toggleControlPage("")
                }
              }
            }

            // RIGHT: Tray < · Robot | Audio · Mic · Wi-Fi · BT | Monitor · Bell | Power
            Row {
              id: rightBarRow
              anchors.right: parent.right
              anchors.rightMargin: 12
              height: root.barHeight
              anchors.verticalCenter: parent.verticalCenter
              spacing: 5

              // Inline collapsible system tray with floating QsMenuOpener context menu
              BarIcon {
                visible: SystemTray.items && SystemTray.items.values.length > 0
                glyph: root.trayExpanded ? "󰅂" : "󰅁"
                iconColor: theme.barText
                px: 16
                tooltip: root.trayExpanded ? "Hide tray icons" : ("Tray (" + (SystemTray.items ? SystemTray.items.values.length : 0) + ")")
                onLeftClick: root.trayExpanded = !root.trayExpanded
              }

              Repeater {
                model: root.trayExpanded && SystemTray.items ? SystemTray.items.values : []
                delegate: Item {
                  id: traySlot
                  required property var modelData
                  width: 26
                  height: root.barHeight

                HoverHandler {
                  id: trHover
                  cursorShape: Qt.PointingHandCursor
                  onHoveredChanged: {
                    if (hovered) {
                      var p = traySlot.mapToItem(null, traySlot.width / 2, 0)
                      var nm = String(traySlot.modelData.tooltipTitle || traySlot.modelData.title || traySlot.modelData.id || "Tray app")
                      root.setTip(traySlot, nm + " · Right-click menu", p.x)
                    } else {
                      root.clearTip(traySlot)
                    }
                  }
                }

                property real hoverProg: trHover.hovered ? 1 : 0
                Behavior on hoverProg {
                  NumberAnimation {
                    duration: Commons.Style.duration(trHover.hovered ? 170 : 130)
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Commons.Style.easeOut
                  }
                }

                Rectangle {
                  anchors.centerIn: parent
                  width: 26
                  height: 26
                  radius: width / 2
                  color: theme.alpha(theme.barActive, 0.20)
                  opacity: traySlot.hoverProg
                  scale: 0.80 + 0.20 * traySlot.hoverProg
                }

                Image {
                  anchors.centerIn: parent
                  width: 17; height: 17
                  source: traySlot.modelData.icon || ""
                  fillMode: Image.PreserveAspectFit
                  visible: status === Image.Ready && String(traySlot.modelData.icon || "") !== ""
                }

                PlainText {
                  anchors.centerIn: parent
                  visible: String(traySlot.modelData.icon || "") === ""
                  text: "󰀻"
                  color: theme.barText
                  font.family: theme.iconFont
                  font.pixelSize: 15
                }

                MouseArea {
                  anchors.fill: parent
                  hoverEnabled: false
                  acceptedButtons: Qt.LeftButton | Qt.RightButton
                  cursorShape: Qt.PointingHandCursor
                  onClicked: mouse => {
                      var item = traySlot.modelData
                      var p = traySlot.mapToItem(null, traySlot.width / 2, 0)
                      if (mouse.button === Qt.RightButton || item.onlyMenu) {
                        if (root.activeDrawer === "traymenu" && root.activeTrayItem === item) {
                          root.activeDrawer = ""
                        } else {
                          root.activeTrayItem = item
                          root.trayMenuAnchorX = p.x
                          root.activeDrawer = "traymenu"
                        }
                      } else {
                        item.activate()
                      }
                    }
                  }
                }
              }

              // Agents Robot -> Live real-time AgentsDrawer
              BarIcon {
                id: agIcon
                glyph: "󱚣"
                iconColor: root.activeDrawer === "agents" ? theme.barActive : theme.barText
                activeGlow: root.activeDrawer === "agents"
                px: 18
                tooltip: "AI Agents usage & limits"
                onLeftClick: root.toggleDrawer("agents")
              }

              BarSep {}

              // Audio Speaker -> Audio Mixer subpage (right-click mute, scroll ±5%)
              BarIcon {
                id: audioIcon
                glyph: root.outMuted ? "󰖁" : (root.outVol > 0.5 ? "󰕾" : "󰖀")
                iconColor: root.outMuted ? theme.barMuted : (root.activeDrawer === "control" && root.requestedControlPage === "audio" ? theme.barActive : theme.barText)
                activeGlow: root.activeDrawer === "control" && root.requestedControlPage === "audio"
                px: 17
                tooltip: "Volume: " + Math.round(root.outVol * 100) + "%" + (root.outMuted ? " (muted)" : "") + " · Right-click mute"
                onLeftClick: root.toggleControlPage("audio")
                onRightClick: root.toggleOutMute()
                onScrolled: delta => root.setOutVolume(root.outVol + (delta > 0 ? 0.05 : -0.05))
              }

              // Microphone -> Toggle mute (right-click Audio Mixer, scroll ±5%)
              BarIcon {
                glyph: root.inMuted ? "󰍭" : "󰍬"
                iconColor: root.inMuted ? theme.barMuted : theme.barText
                px: 16
                tooltip: "Mic: " + Math.round(root.inVol * 100) + "%" + (root.inMuted ? " (muted)" : " (live)") + " · Right-click mixer"
                onLeftClick: root.toggleInMute()
                onRightClick: root.toggleControlPage("audio")
                onScrolled: delta => root.setInVolume(root.inVol + (delta > 0 ? 0.05 : -0.05))
              }

              // Wi-Fi -> Wi-Fi subpage (right-click toggle radio)
              BarIcon {
                id: wifiIcon
                glyph: {
                  if (!root.wifiOn) return "󰤭"
                  if (!root.wifiConnected && root.wifiSsid === "") return "󰤯"
                  var s = root.wifiSignalPct
                  if (s >= 60 || s < 0) return "󰤨"
                  if (s >= 45) return "󰤥"
                  if (s >= 25) return "󰤢"
                  return "󰤟"
                }
                iconColor: root.wifiOn ? (root.activeDrawer === "control" && root.requestedControlPage === "wifi" ? theme.barActive : (root.wifiConnected ? theme.barText : theme.barMuted)) : theme.barMuted
                activeGlow: root.activeDrawer === "control" && root.requestedControlPage === "wifi"
                px: 16
                tooltip: root.wifiOn ? ("Wi-Fi: " + (root.wifiSsid || (root.wifiConnected ? "Connected" : "Not connected")) + (root.wifiSignalPct >= 0 ? " (" + root.wifiSignalPct + "%)" : "") + " · Right-click off") : "Wi-Fi: Off · Right-click on"
                onLeftClick: root.toggleControlPage("wifi")
                onRightClick: root.toggleWifiRadio()
              }

              // Bluetooth -> BT subpage (right-click toggle + rfkill unblock)
              BarIcon {
                id: btIcon
                glyph: root.btConnected ? "󰂱" : (root.btOn ? "󰂯" : "󰂲")
                iconColor: root.btConnected ? theme.barRam : (root.btOn ? theme.barTemp : theme.barMuted)
                activeGlow: root.activeDrawer === "control" && root.requestedControlPage === "bt"
                px: 16
                tooltip: root.btConnected ? ("BT: " + root.btDeviceName + " · Right-click off") : (root.btOn ? "Bluetooth: On · Right-click off" : "Bluetooth: Off · Right-click on")
                onLeftClick: root.toggleControlPage("bt")
                onRightClick: root.toggleBtRadio()
              }

              BarSep {}

              // Monitor -> Display/Monitor drawer (scroll adjusts brightness)
              BarIcon {
                id: monIcon
                glyph: "󰍹"
                iconColor: root.activeDrawer === "monitor" ? theme.barActive : theme.barText
                activeGlow: root.activeDrawer === "monitor"
                px: 17
                tooltip: "Displays & brightness" + (root.brightnessFrac >= 0 ? " (" + Math.round(root.brightnessFrac * 100) + "%)" : "") + " · Right-click Night Light"
                onLeftClick: root.toggleDrawer("monitor")
                onRightClick: root.toggleNightLight()
                onScrolled: delta => { if (root.brightnessFrac >= 0) root.setBrightnessLevel(root.brightnessFrac + (delta > 0 ? 0.05 : -0.05)) }
              }

              // Bell -> NotificationsDrawer (right-click DND, middle-click atomic clear all)
              BarIcon {
                id: bellIcon
                glyph: root.notifDnd ? "󰂛" : (root.notifUnread ? "󰂚" : "󰂜")
                iconColor: root.notifDnd ? theme.barMuted : (root.activeDrawer === "notif" ? theme.barActive : theme.barText)
                activeGlow: root.activeDrawer === "notif"
                px: 16
                showDot: root.notifUnread
                dotColor: theme.barActive
                tooltip: root.notifDnd ? "Notifications: DND · Right-click active" : "Notifications · Right-click DND"
                onLeftClick: root.toggleDrawer("notif")
                onRightClick: root.toggleDnd()
                onMiddleClick: {
                  root.optimisticClearNotifs()
                  Quickshell.execDetached(["omarchy-shell", "notifications", "clearAllAndHistory"])
                }
              }

              BarSep {}

              // Session / Power hold-to-confirm drawer
              BarIcon {
                id: powerIcon
                glyph: "󰐥"
                iconColor: root.activeDrawer === "session" ? theme.urgent : theme.barText
                activeGlow: root.activeDrawer === "session"
                px: 16
                tooltip: "Power & session"
                onLeftClick: root.toggleDrawer("session")
              }
            }
          }
        }
      }
    }
  }
}
