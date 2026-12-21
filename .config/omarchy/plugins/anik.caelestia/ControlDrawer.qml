import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import qs.Commons as Commons

// Midnight Velvet Purple Control Center: Hero Connectivity + Glowing Violet Capsule Sliders + Compact Quick Dock.
Item {
  id: root

  required property CaelestiaPalette pal
  required property bool drawerOpen
  required property bool stayAwake
  required property bool nightLight
  required property bool wifiOn
  required property string wifiSsid
  required property bool btOn
  required property bool btConnected
  required property string btDeviceName
  required property real brightnessFrac

  // Live audio state synced from PipeWire + wpctl fallback (passed from Bar.qml)
  required property real outVol
  required property bool outMuted
  required property real inVol
  required property bool inMuted

  // Shared live hardware handles passed from Bar.qml
  property var wifiDevice: null
  property int wifiSignalPct: -1
  property var btAdapter: Bluetooth.defaultAdapter

  // Live battery readout synced from Bar.qml
  property bool hasBattery: false
  property int batPct: -1
  property bool batCharging: false
  property bool batPlugged: false
  property bool batFull: false
  property string batIconGlyph: ""

  signal setOutVolume(real v)
  signal toggleOutMute()
  signal setInVolume(real v)
  signal toggleInMute()
  signal toggleStayAwake()
  signal toggleNightLight()
  signal toggleWifi()
  signal toggleBt()
  signal setBrightness(real frac)
  signal runAction(string cmd)
  signal requestClose()

  property string subPage: ""       // "", "audio", "wifi", "bt"
  property string statusMsg: ""
  property bool statusErr: false
  property string pendingWifiSsid: ""
  property string pendingWifiPw: ""
  property bool owesWifiScanStop: false
  property bool owesBtScanStop: false

  readonly property real targetWidth: 388
  readonly property real targetHeight: subPage === "audio" ? 464 : (subPage !== "" ? 468 : (root.brightnessFrac >= 0 ? 446 : 390))
  implicitWidth: targetWidth
  implicitHeight: targetHeight
  Behavior on implicitHeight { NumberAnimation { duration: Commons.Style.duration(110); easing.type: Easing.OutCubic } }

  // ── Native PowerProfiles (zero forks, real-time) ─────────────────────────
  readonly property int curProfile: PowerProfiles.profile

  function setPowerProfile(prof) {
    try {
      PowerProfiles.profile = prof
    } catch (e) {
      showStatus("Power profile failed", true)
    }
  }

  // ── Native PipeWire mixer snapshots (tracked ONLY while subPage === "audio")
  readonly property var _pwNodes: Pipewire.nodes ? Pipewire.nodes.values : []
  readonly property var _audioNodesForTrack: {
    if (!root.drawerOpen || root.subPage !== "audio") return []
    var out = []
    var list = _pwNodes
    for (var i = 0; i < list.length; i++) {
      var n = list[i]
      if (!n || !n.audio) continue
      out.push(n)
    }
    return out
  }

  PwObjectTracker {
    objects: root._audioNodesForTrack
  }

  function pwNodeForId(id) {
    var list = _pwNodes
    for (var i = 0; i < list.length; i++) {
      if (list[i] && Number(list[i].id) === Number(id)) return list[i]
    }
    return null
  }

  readonly property var sinksList: {
    if (!root.drawerOpen || root.subPage !== "audio") return []
    var defId = Pipewire.defaultAudioSink ? Number(Pipewire.defaultAudioSink.id) : -1
    var out = []
    for (var i = 0; i < _pwNodes.length; i++) {
      var n = _pwNodes[i]
      if (!n || !n.isSink || n.isStream || !n.audio) continue
      out.push({
        id: Number(n.id),
        name: String(n.nickname || n.description || n.name || "Output").slice(0, 36),
        active: Number(n.id) === defId,
        vol: Number(n.audio.volume || 0),
        muted: !!n.audio.muted
      })
    }
    return out
  }

  readonly property var sourcesList: {
    if (!root.drawerOpen || root.subPage !== "audio") return []
    var defId = Pipewire.defaultAudioSource ? Number(Pipewire.defaultAudioSource.id) : -1
    var out = []
    for (var i = 0; i < _pwNodes.length; i++) {
      var n = _pwNodes[i]
      if (!n || n.isSink || n.isStream || !n.audio) continue
      var nm = String(n.nickname || n.description || n.name || "Input")
      if (nm.toLowerCase().indexOf("monitor") >= 0) continue
      out.push({
        id: Number(n.id),
        name: nm.slice(0, 36),
        active: Number(n.id) === defId,
        vol: Number(n.audio.volume || 0),
        muted: !!n.audio.muted
      })
    }
    return out
  }

  readonly property var streamsList: {
    if (!root.drawerOpen || root.subPage !== "audio") return []
    var out = []
    for (var i = 0; i < _pwNodes.length; i++) {
      var n = _pwNodes[i]
      if (!n || !n.isStream || !n.audio) continue
      var props = n.properties || ({})
      var label = String(props["application.name"] || n.nickname || n.description || n.name || "App").slice(0, 30)
      out.push({
        id: Number(n.id),
        name: label,
        vol: Number(n.audio.volume || 0),
        muted: !!n.audio.muted
      })
    }
    return out
  }

  // ── Native Wi-Fi snapshots (plain JS objects; zero Python/nmcli polling) ──
  property var _nmSavedSsids: []

  Process {
    id: wifiSavedProc
    command: ["sh", "-c", "nmcli -t -f TYPE,NAME connection show 2>/dev/null | awk -F: '$1==\"802-11-wireless\"{sub(/^802-11-wireless:/, \"\"); print $0}'"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").split(/\r?\n/)
        var out = []
        for (var i = 0; i < lines.length; i++) {
          var s = lines[i].trim()
          if (s !== "" && out.indexOf(s) < 0) out.push(s)
        }
        root._nmSavedSsids = out
      }
    }
  }

  readonly property var _wifiRaw: (root.wifiDevice && root.wifiDevice.networks) ? root.wifiDevice.networks.values : []
  readonly property var wifiList: {
    if (!root.drawerOpen || root.subPage !== "wifi" || !root.wifiOn) return []
    var seen = ({})
    var list = _wifiRaw
    var savedMap = root._nmSavedSsids
    for (var i = 0; i < list.length; i++) {
      var net = list[i]
      if (!net) continue
      var ssid = String(net.name || "").trim().slice(0, 40)
      if (!ssid) continue
      var sig = Math.max(0, Math.min(100, Math.round(Number(net.signalStrength || 0) * 100)))
      var act = !!net.connected || (root.wifiSsid !== "" && ssid === root.wifiSsid)
      var saved = !!net.known || act || (savedMap.indexOf(ssid) >= 0)
      var isSec = net.security !== WifiSecurityType.Open && net.security !== WifiSecurityType.Unknown
      var prev = seen[ssid]
      if (!prev || act || (!prev.active && sig > prev.signal)) {
        seen[ssid] = { ssid: ssid, signal: act && sig <= 0 && root.wifiSignalPct > 0 ? root.wifiSignalPct : sig, active: act, saved: saved, isSec: isSec }
      }
    }
    if (root.wifiSsid !== "" && !seen[root.wifiSsid]) {
      seen[root.wifiSsid] = {
        ssid: root.wifiSsid,
        signal: root.wifiSignalPct >= 0 ? root.wifiSignalPct : 0,
        active: true,
        saved: true,
        isSec: true
      }
    }
    var out = []
    for (var k in seen) out.push(seen[k])
    out.sort(function(a, b) {
      if (a.active !== b.active) return a.active ? -1 : 1
      if (a.saved !== b.saved) return a.saved ? -1 : 1
      return b.signal - a.signal
    })
    return out.slice(0, 14)
  }

  function networkForSsid(ssid) {
    var list = _wifiRaw
    var best = null
    for (var i = 0; i < list.length; i++) {
      var n = list[i]
      if (!n || String(n.name || "").trim() !== ssid) continue
      if (n.connected) return n
      if (!best || Number(n.signalStrength || 0) > Number(best.signalStrength || 0)) best = n
    }
    return best
  }

  // ── Native Bluetooth snapshots (plain JS objects; zero Python/bluetoothctl)
  readonly property var _btRaw: Bluetooth.devices ? Bluetooth.devices.values : []
  readonly property bool btScanning: !!(root.btAdapter && root.btAdapter.discovering)
  readonly property var btList: {
    if (!root.drawerOpen || root.subPage !== "bt" || !root.btOn) return []
    var out = []
    var list = _btRaw
    for (var i = 0; i < list.length; i++) {
      var d = list[i]
      if (!d) continue
      var mac = String(d.address || "")
      if (!mac) continue
      var nm = String(d.name || d.deviceName || "").trim()
      var paired = !!(d.paired || d.bonded || d.trusted)
      var conn = !!d.connected
      if (!paired && !conn && (!nm || nm.replace(/-/g, ":").toUpperCase() === mac.toUpperCase())) continue
      out.push({
        mac: mac,
        name: (nm || mac).slice(0, 32),
        paired: paired,
        connected: conn
      })
    }
    out.sort(function(a, b) {
      if (a.connected !== b.connected) return a.connected ? -1 : 1
      if (a.paired !== b.paired) return a.paired ? -1 : 1
      return a.name.toLowerCase().localeCompare(b.name.toLowerCase())
    })
    return out.slice(0, 14)
  }

  function btDeviceForMac(mac) {
    var list = _btRaw
    for (var i = 0; i < list.length; i++) {
      if (list[i] && String(list[i].address || "") === mac) return list[i]
    }
    return null
  }

  // ── Scan ownership helpers (always release radio scans on close!) ────────
  function syncWifiScan(enable) {
    if (!root.wifiDevice) return
    if (enable && root.wifiOn) {
      if (!wifiSavedProc.running) wifiSavedProc.running = true
      if (!root.wifiDevice.scannerEnabled) {
        root.wifiDevice.scannerEnabled = true
        root.owesWifiScanStop = true
      }
      wifiScanStopTimer.restart()
    } else if (root.owesWifiScanStop) {
      wifiScanStopTimer.stop()
      root.wifiDevice.scannerEnabled = false
      root.owesWifiScanStop = false
    }
  }

  function stopBtScan() {
    btScanStopTimer.stop()
    if (root.owesBtScanStop && root.btAdapter) {
      root.btAdapter.discovering = false
      root.owesBtScanStop = false
    }
  }

  function startBtScan() {
    if (!root.btOn || !root.btAdapter) return
    if (!root.btAdapter.discovering) {
      root.btAdapter.discovering = true
      root.owesBtScanStop = true
    }
    showStatus("Scanning nearby devices (8s)…", false)
    btScanStopTimer.restart()
  }

  Timer { id: wifiScanStopTimer; interval: 10000; onTriggered: root.syncWifiScan(false) }
  Timer { id: btScanStopTimer; interval: 8000; onTriggered: root.stopBtScan() }

  function showStatus(msg, isErr) {
    statusMsg = String(msg || "")
    statusErr = !!isErr
    statusClearTimer.restart()
  }

  Timer {
    id: statusClearTimer
    interval: 4200
    onTriggered: { root.statusMsg = ""; root.statusErr = false }
  }

  function refreshSubPage() {
    if (subPage === "wifi") {
      syncWifiScan(true)
      showStatus("Scanning Wi-Fi…", false)
    } else if (subPage === "bt") {
      startBtScan()
    }
  }

  function connectWifi(ssid, saved, isSec) {
    var net = networkForSsid(ssid)
    if (saved) {
      pendingWifiSsid = ""
      pendingWifiPw = ""
      showStatus("Connecting to " + ssid + "…", false)
      if (net) {
        net.connect()
      } else {
        netOpProc.opLabel = ssid
        netOpProc.command = ["nmcli", "--wait", "15", "connection", "up", "id", String(ssid)]
        netOpProc.running = true
      }
    } else if (!isSec) {
      pendingWifiSsid = ""
      pendingWifiPw = ""
      showStatus("Connecting to " + ssid + "…", false)
      if (net) {
        net.connect()
      } else {
        netOpProc.opLabel = ssid
        netOpProc.command = ["nmcli", "--wait", "15", "dev", "wifi", "connect", String(ssid)]
        netOpProc.running = true
      }
    } else {
      pendingWifiSsid = String(ssid)
      pendingWifiPw = ""
    }
  }

  function submitWifiPassword() {
    if (!pendingWifiSsid || pendingWifiPw === "") {
      showStatus("Enter a Wi-Fi password", true)
      return
    }
    var target = pendingWifiSsid
    var pw = pendingWifiPw
    pendingWifiPw = ""
    pendingWifiSsid = ""
    showStatus("Connecting to " + target + "…", false)
    if (!netOpProc.running) {
      netOpProc.opLabel = target
      netOpProc.command = ["nmcli", "--wait", "18", "dev", "wifi", "connect", target, "password", pw]
      netOpProc.running = true
    }
  }

  function disconnectWifi() {
    if (root.wifiDevice) {
      root.wifiDevice.disconnect()
      showStatus("Disconnected", false)
    } else if (!netOpProc.running) {
      netOpProc.opLabel = "disconnect"
      netOpProc.command = ["sh", "-c", "dev=$(nmcli -t -f DEVICE,TYPE,STATE dev | awk -F: '$2==\"wifi\" && $3==\"connected\"{print $1; exit}'); [ -n \"$dev\" ] && nmcli dev disconnect \"$dev\" || exit 1"]
      netOpProc.running = true
    }
  }

  onDrawerOpenChanged: {
    if (!drawerOpen) {
      syncWifiScan(false)
      stopBtScan()
      subPage = ""
      pendingWifiSsid = ""
      pendingWifiPw = ""
      statusMsg = ""
      statusErr = false
    } else if (subPage === "wifi") {
      syncWifiScan(true)
    }
  }

  onSubPageChanged: {
    pendingWifiSsid = ""
    pendingWifiPw = ""
    statusMsg = ""
    statusErr = false
    if (subPage === "wifi" && drawerOpen) {
      stopBtScan()
      syncWifiScan(true)
    } else if (subPage === "bt" && drawerOpen) {
      syncWifiScan(false)
    } else {
      syncWifiScan(false)
      stopBtScan()
    }
  }

  Component.onDestruction: {
    syncWifiScan(false)
    stopBtScan()
  }

  Process {
    id: netOpProc
    property string opLabel: ""
    property string errBuf: ""
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: netOpProc.errBuf = text.trim() }
    onExited: code => {
      if (code === 0) {
        root.showStatus(opLabel === "disconnect" ? "Disconnected" : ("Connected to " + opLabel), false)
      } else {
        var msg = (netOpProc.errBuf || "Connection failed").split("\n")[0].slice(0, 56)
        root.showStatus(msg, true)
      }
      netOpProc.errBuf = ""
    }
  }

  // Sleek Horizontal Glowing Purple Glass Slider Capsule (zero cut text, crisp over white)
  component GlassSliderCapsule: Rectangle {
    id: gsc
    property string iconText: ""
    property string labelText: ""
    property color tintStart: root.pal.accentDeep
    property color tintEnd: root.pal.accentBright
    property real value: 0
    property real maxVal: 1.0
    property bool mutedFlag: false
    property real barH: 48
    signal iconClicked()
    signal moved(real v)

    readonly property real frac: Math.max(0, Math.min(1, value / maxVal))
    readonly property string pctText: mutedFlag ? "Muted" : (Math.round(value * 100) + "%")
    readonly property bool hovered: barMa.containsMouse && root.drawerOpen

    Layout.fillWidth: true
    Layout.preferredHeight: gsc.barH
    radius: Math.round(gsc.barH / 2)
    color: hovered ? root.pal.surfaceHigh : root.pal.surfaceCard
    Behavior on color { ColorAnimation { duration: Commons.Style.duration(90) } }

    GlassRim {
      cornerRadius: gsc.radius
      topColor: gsc.mutedFlag ? root.pal.rimTop : root.pal.activeRimTop
      midColor: root.pal.rimMid
      bottomColor: root.pal.rimBot
    }

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: 7
      anchors.rightMargin: 15
      spacing: 11

      // Left Circular Icon Orb (tap to mute / preset)
      Rectangle {
        Layout.preferredWidth: gsc.barH - 14
        Layout.preferredHeight: gsc.barH - 14
        radius: width / 2
        readonly property bool orbHovered: orbMa.containsMouse && root.drawerOpen
        gradient: Gradient {
          GradientStop { position: 0.0; color: gsc.mutedFlag ? (parent.orbHovered ? root.pal.surfaceHover : root.pal.surfaceHigh) : (parent.orbHovered ? gsc.tintEnd : root.pal.accent) }
          GradientStop { position: 1.0; color: gsc.mutedFlag ? root.pal.surfaceCard : gsc.tintStart }
        }
        GlassRim {
          cornerRadius: width / 2
          topColor: gsc.mutedFlag ? root.pal.rimTop : Qt.rgba(1, 1, 1, 0.42)
          midColor: root.pal.rimMid
          bottomColor: root.pal.rimBot
        }
        PlainText {
          anchors.centerIn: parent
          text: gsc.iconText
          color: gsc.mutedFlag ? root.pal.textMuted : "#ffffff"
          font.family: root.pal.iconFont
          font.pixelSize: 15
        }
        MouseArea {
          id: orbMa
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: gsc.iconClicked()
        }
      }

      // Label + Precision Track + Percentage
      ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 4

        RowLayout {
          Layout.fillWidth: true
          Layout.topMargin: 2
          PlainText {
            text: gsc.labelText
            color: gsc.mutedFlag ? root.pal.textMuted : root.pal.textBright
            font.family: root.pal.fontFamily
            font.pixelSize: 12
            font.weight: Font.Medium
            Layout.fillWidth: true
          }
          PlainText {
            text: gsc.pctText
            color: gsc.mutedFlag ? root.pal.urgent : root.pal.accentHi
            font.family: root.pal.fontFamily
            font.pixelSize: 11
            font.weight: Font.DemiBold
          }
        }

        Item {
          Layout.fillWidth: true
          Layout.preferredHeight: 14

          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 6
            radius: 3
            color: root.pal.surfaceInset

            Rectangle {
              height: parent.height
              width: gsc.frac <= 0.005 ? 0 : Math.max(6, parent.width * gsc.frac)
              radius: 3
              gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: gsc.mutedFlag ? root.pal.alpha(root.pal.textMuted, 0.45) : gsc.tintStart }
                GradientStop { position: 1.0; color: gsc.mutedFlag ? root.pal.alpha(root.pal.textMuted, 0.45) : gsc.tintEnd }
              }
            }
          }

          Rectangle {
            width: 13
            height: 13
            radius: 6.5
            color: gsc.mutedFlag ? root.pal.textMuted : "#ffffff"
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(parent.width - width, parent.width * gsc.frac - width / 2))
          }

          MouseArea {
            id: barMa
            anchors.fill: parent
            anchors.topMargin: -16
            anchors.bottomMargin: -4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            function update(mx) {
              var f = Math.max(0, Math.min(1, mx / Math.max(1, width)))
              gsc.moved(f * gsc.maxVal)
            }
            onPressed: mouse => update(mouse.x)
            onPositionChanged: mouse => { if (pressed) update(mouse.x) }
          }
        }
      }
    }
  }

  // Compact Horizontal Slider Row for Audio Mixer subpage streams
  component SliderRow: RowLayout {
    id: srow
    property string iconText: ""
    property string labelText: ""
    property color iconColor: root.pal.accent
    property real value: 0
    property real maxVal: 1.0
    property bool mutedFlag: false
    signal iconClicked()
    signal moved(real v)

    Layout.fillWidth: true
    Layout.preferredHeight: 38
    spacing: 8

    Rectangle {
      Layout.preferredWidth: 34
      Layout.preferredHeight: 34
      radius: 17
      color: srow.mutedFlag ? root.pal.surfaceHigh : root.pal.activeOrb
      PlainText {
        anchors.centerIn: parent
        text: srow.iconText
        color: srow.mutedFlag ? root.pal.textMuted : "#ffffff"
        font.family: root.pal.iconFont
        font.pixelSize: 14
      }
      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: srow.iconClicked()
      }
    }

    Rectangle {
      id: subTrackWrap
      Layout.fillWidth: true
      Layout.preferredHeight: 34
      radius: 17
      readonly property real frac: Math.max(0, Math.min(1, srow.value / srow.maxVal))
      color: root.pal.surfaceCard
      GlassRim { cornerRadius: 17; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }

      RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 10

        PlainText {
          visible: srow.labelText !== ""
          text: srow.labelText
          color: srow.mutedFlag ? root.pal.textMuted : root.pal.textBright
          font.family: root.pal.fontFamily
          font.pixelSize: 11
          font.weight: Font.Medium
        }

        Item {
          Layout.fillWidth: true
          Layout.fillHeight: true
          Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 6; radius: 3; color: root.pal.surfaceInset
            Rectangle {
              height: parent.height
              width: subTrackWrap.frac <= 0.005 ? 0 : Math.max(6, parent.width * subTrackWrap.frac)
              radius: 3
              gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: srow.mutedFlag ? root.pal.alpha(root.pal.textMuted, 0.45) : root.pal.accentDeep }
                GradientStop { position: 1.0; color: srow.mutedFlag ? root.pal.alpha(root.pal.textMuted, 0.45) : root.pal.accentBright }
              }
            }
          }
          Rectangle {
            width: 12; height: 12; radius: 6
            color: srow.mutedFlag ? root.pal.textMuted : "#ffffff"
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(parent.width - width, parent.width * subTrackWrap.frac - width / 2))
          }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            function update(mx) { srow.moved(Math.max(0, Math.min(1, mx / Math.max(1, width))) * srow.maxVal) }
            onPressed: mouse => update(mouse.x)
            onPositionChanged: mouse => { if (pressed) update(mouse.x) }
          }
        }

        PlainText {
          Layout.preferredWidth: 34
          horizontalAlignment: Text.AlignRight
          text: srow.mutedFlag ? "Mute" : (Math.round(srow.value * 100) + "%")
          color: srow.mutedFlag ? root.pal.urgent : root.pal.textBright
          font.family: root.pal.fontFamily
          font.pixelSize: 10
          font.weight: Font.DemiBold
        }
      }
    }
  }

  ColumnLayout {
    anchors.fill: parent
    anchors.leftMargin: 16
    anchors.rightMargin: 16
    anchors.topMargin: 14
    anchors.bottomMargin: 16
    spacing: 10

    // Header
    RowLayout {
      Layout.fillWidth: true
      spacing: 8

      Rectangle {
        visible: root.subPage !== ""
        Layout.preferredWidth: 28
        Layout.preferredHeight: 28
        radius: 14
        color: backMa.containsMouse && root.drawerOpen ? root.pal.surfaceHover : root.pal.surfaceCard
        GlassRim { cornerRadius: 14; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
        PlainText { anchors.centerIn: parent; text: "󰁍"; color: root.pal.textBright; font.family: root.pal.iconFont; font.pixelSize: 14 }
        MouseArea { id: backMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.subPage = "" }
      }

      Rectangle {
        visible: root.subPage === ""
        Layout.preferredWidth: 8
        Layout.preferredHeight: 8
        radius: 4
        color: root.pal.accent
      }

      PlainText {
        text: root.subPage === "wifi" ? "Wi-Fi Networks"
            : root.subPage === "bt" ? "Bluetooth Devices"
            : root.subPage === "audio" ? "Audio & Mixer"
            : "Control Center"
        color: root.pal.textBright
        font.family: root.pal.fontFamily
        font.pixelSize: 15
        font.weight: Font.DemiBold
        Layout.fillWidth: true
      }

      // Frosted battery capsule
      Rectangle {
        id: batPill
        visible: root.hasBattery && root.subPage === ""
        readonly property color batTone: (root.batCharging || root.batPlugged || root.batFull)
          ? root.pal.ok
          : (root.batPct <= 15 ? root.pal.urgent : (root.batPct <= 30 ? root.pal.warning : root.pal.ok))
        Layout.preferredHeight: 24
        Layout.preferredWidth: batRow.implicitWidth + 14
        radius: 12
        color: root.pal.alpha(batPill.batTone, 0.16)
        GlassRim { cornerRadius: 12; topColor: root.pal.alpha(batPill.batTone, 0.36); midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }

        Row {
          id: batRow
          anchors.centerIn: parent
          spacing: 5
          PlainText {
            anchors.verticalCenter: parent.verticalCenter
            text: root.batIconGlyph || "󰁹"
            color: batPill.batTone
            font.family: root.pal.iconFont
            font.pixelSize: 12
          }
          PlainText {
            anchors.verticalCenter: parent.verticalCenter
            text: root.batPct + "%"
            color: root.pal.textBright
            font.family: root.pal.fontFamily
            font.pixelSize: 11
            font.weight: Font.DemiBold
          }
        }
      }

      Rectangle {
        visible: root.subPage === "bt" && root.btOn
        Layout.preferredHeight: 26
        Layout.preferredWidth: scanTxt.implicitWidth + 16
        radius: 13
        color: root.btScanning ? root.pal.activeTile : (scBtMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceCard)
        GlassRim { cornerRadius: 13; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
        PlainText { id: scanTxt; anchors.centerIn: parent; text: root.btScanning ? "Scanning…" : "Scan"; color: root.btScanning ? root.pal.textBright : root.pal.text; font.family: root.pal.fontFamily; font.pixelSize: 11; font.weight: Font.Medium }
        MouseArea { id: scBtMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.startBtScan() }
      }

      Rectangle {
        visible: root.subPage === "wifi" && root.wifiOn && (root.wifiSsid !== "" || !!(root.wifiDevice && root.wifiDevice.connected))
        Layout.preferredHeight: 26
        Layout.preferredWidth: dcTxt.implicitWidth + 16
        radius: 13
        readonly property bool hovered: dcMa.containsMouse && root.drawerOpen
        color: hovered ? root.pal.alpha(root.pal.urgent, 0.28) : root.pal.surfaceCard
        GlassRim { cornerRadius: 13; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
        PlainText { id: dcTxt; anchors.centerIn: parent; text: "Disconnect"; color: parent.hovered ? root.pal.urgent : root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 11 }
        MouseArea { id: dcMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.disconnectWifi() }
      }

      Rectangle {
        visible: root.subPage === "wifi" || root.subPage === "bt"
        Layout.preferredWidth: 26
        Layout.preferredHeight: 26
        radius: 13
        color: refMa.containsMouse && root.drawerOpen ? root.pal.surfaceHover : root.pal.surfaceCard
        GlassRim { cornerRadius: 13; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
        PlainText { anchors.centerIn: parent; text: "󰑐"; color: root.pal.textBright; font.family: root.pal.iconFont; font.pixelSize: 14 }
        MouseArea { id: refMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.refreshSubPage() }
      }
    }

    // Inline status banner
    Rectangle {
      visible: root.statusMsg !== ""
      Layout.fillWidth: true
      implicitHeight: stLbl.implicitHeight + 10
      radius: 11
      color: root.statusErr ? root.pal.alpha(root.pal.urgent, 0.24) : root.pal.activeTile
      GlassRim { cornerRadius: 11; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
      PlainText {
        id: stLbl
        anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 12; anchors.rightMargin: 12
        text: root.statusMsg
        color: root.statusErr ? root.pal.urgent : root.pal.textBright
        font.family: root.pal.fontFamily
        font.pixelSize: 11
        elide: Text.ElideRight
      }
    }

    // ── MAIN PURPLE LIQUID GLASS CONTROL CENTER ───────────────────────────
    Loader {
      id: ctlMainLoader
      Layout.fillWidth: true
      Layout.fillHeight: true
      property bool visited: false
      onLoaded: visited = true
      active: root.subPage === "" || visited
      visible: root.subPage === ""
      sourceComponent: ColumnLayout {
        spacing: 10

      // 1. HERO CONNECTIVITY ROW (Wide side-by-side Wi-Fi & Bluetooth cards)
      RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 74
        spacing: 10

        // Wi-Fi Hero Card
        Rectangle {
          id: wifiCard
          Layout.fillWidth: true
          Layout.fillHeight: true
          implicitWidth: 165
          radius: 20
          clip: true
          readonly property bool wifiLive: root.wifiOn && (root.wifiSsid !== "" || !!(root.wifiDevice && root.wifiDevice.connected))
          readonly property bool pageHovered: wifiPageMa.containsMouse && root.drawerOpen
          color: root.wifiOn
            ? (pageHovered ? root.pal.activeTileHover : root.pal.activeTile)
            : (pageHovered ? root.pal.surfaceHover : root.pal.surfaceCard)
          Behavior on color { ColorAnimation { duration: Commons.Style.duration(90) } }

          GlassRim {
            cornerRadius: 20
            topColor: root.wifiOn ? root.pal.activeRimTop : root.pal.rimTop
            midColor: root.pal.rimMid
            bottomColor: root.wifiOn ? root.pal.activeRimBot : root.pal.rimBot
          }

          RowLayout {
            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 11; spacing: 10

            Rectangle {
              Layout.preferredWidth: 42; Layout.preferredHeight: 42; radius: 21
              readonly property bool togHovered: wifiTogMa.containsMouse && root.drawerOpen
              gradient: Gradient {
                GradientStop { position: 0.0; color: root.wifiOn ? (parent.togHovered ? root.pal.accentBright : root.pal.accent) : (parent.togHovered ? root.pal.surfaceHover : root.pal.surfaceHigh) }
                GradientStop { position: 1.0; color: root.wifiOn ? root.pal.accentDeep : root.pal.surfaceCard }
              }
              GlassRim {
                cornerRadius: 21
                topColor: root.wifiOn ? Qt.rgba(1, 1, 1, 0.44) : root.pal.rimTop
                midColor: root.pal.rimMid
                bottomColor: root.pal.rimBot
              }
              PlainText {
                anchors.centerIn: parent
                text: root.wifiOn ? "󰤨" : "󰤭"
                color: root.wifiOn ? "#ffffff" : root.pal.textMuted
                font.family: root.pal.iconFont
                font.pixelSize: 18
              }
              MouseArea { id: wifiTogMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleWifi() }
            }

            Item {
              Layout.fillWidth: true; Layout.fillHeight: true
              RowLayout {
                anchors.fill: parent; spacing: 3
                Column {
                  Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 2
                  Row {
                    spacing: 5
                    PlainText { text: "Wi-Fi"; color: root.pal.textBright; font.family: root.pal.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                    Rectangle {
                      visible: root.wifiOn
                      width: 6; height: 6; radius: 3
                      anchors.verticalCenter: parent.verticalCenter
                      color: wifiCard.wifiLive ? root.pal.ok : root.pal.accentHi
                    }
                  }
                  PlainText {
                    width: parent.width; elide: Text.ElideRight
                    text: root.wifiOn ? (root.wifiSsid || (wifiCard.wifiLive ? "Connected" : "Ready")) : "Off"
                    color: root.wifiOn ? root.pal.text : root.pal.textDim
                    font.family: root.pal.fontFamily
                    font.pixelSize: 11
                  }
                }
                PlainText { text: "󰅂"; color: root.wifiOn ? root.pal.textBright : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 13 }
              }
              MouseArea { id: wifiPageMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.subPage = "wifi" }
            }
          }
        }

        // Bluetooth Hero Card
        Rectangle {
          id: btCard
          Layout.fillWidth: true
          Layout.fillHeight: true
          implicitWidth: 165
          radius: 20
          clip: true
          readonly property bool pageHovered: btPageMa.containsMouse && root.drawerOpen
          color: root.btOn
            ? (pageHovered ? root.pal.activeTileHover : root.pal.activeTile)
            : (pageHovered ? root.pal.surfaceHover : root.pal.surfaceCard)
          Behavior on color { ColorAnimation { duration: Commons.Style.duration(90) } }

          GlassRim {
            cornerRadius: 20
            topColor: root.btOn ? root.pal.activeRimTop : root.pal.rimTop
            midColor: root.pal.rimMid
            bottomColor: root.btOn ? root.pal.activeRimBot : root.pal.rimBot
          }

          RowLayout {
            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 11; spacing: 10

            Rectangle {
              Layout.preferredWidth: 42; Layout.preferredHeight: 42; radius: 21
              readonly property bool togHovered: btTogMa.containsMouse && root.drawerOpen
              gradient: Gradient {
                GradientStop { position: 0.0; color: root.btOn ? (parent.togHovered ? root.pal.accentBright : root.pal.accent) : (parent.togHovered ? root.pal.surfaceHover : root.pal.surfaceHigh) }
                GradientStop { position: 1.0; color: root.btOn ? root.pal.accentDeep : root.pal.surfaceCard }
              }
              GlassRim {
                cornerRadius: 21
                topColor: root.btOn ? Qt.rgba(1, 1, 1, 0.44) : root.pal.rimTop
                midColor: root.pal.rimMid
                bottomColor: root.pal.rimBot
              }
              PlainText {
                anchors.centerIn: parent
                text: root.btConnected ? "󰂱" : (root.btOn ? "󰂯" : "󰂲")
                color: root.btOn ? "#ffffff" : root.pal.textMuted
                font.family: root.pal.iconFont
                font.pixelSize: 18
              }
              MouseArea { id: btTogMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleBt() }
            }

            Item {
              Layout.fillWidth: true; Layout.fillHeight: true
              RowLayout {
                anchors.fill: parent; spacing: 3
                Column {
                  Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; spacing: 2
                  Row {
                    spacing: 5
                    PlainText { text: "Bluetooth"; color: root.pal.textBright; font.family: root.pal.fontFamily; font.pixelSize: 13; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
                    Rectangle {
                      visible: root.btOn
                      width: 6; height: 6; radius: 3
                      anchors.verticalCenter: parent.verticalCenter
                      color: root.btConnected ? root.pal.ok : root.pal.accentHi
                    }
                  }
                  PlainText {
                    width: parent.width; elide: Text.ElideRight
                    text: root.btConnected ? (root.btDeviceName || "Connected") : (root.btOn ? "Ready" : "Off")
                    color: root.btOn ? root.pal.text : root.pal.textDim
                    font.family: root.pal.fontFamily
                    font.pixelSize: 11
                  }
                }
                PlainText { text: "󰅂"; color: root.btOn ? root.pal.textBright : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 13 }
              }
              MouseArea { id: btPageMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.subPage = "bt" }
            }
          }
        }
      }

      // 2. SLEEK HORIZONTAL GLOWING VIOLET CAPSULE SLIDERS (no bright white blocks!)
      GlassSliderCapsule {
        barH: 48
        labelText: "Output Volume"
        iconText: root.outMuted ? "󰖁" : (root.outVol > 0.5 ? "󰕾" : "󰖀")
        tintStart: root.pal.accentDeep
        tintEnd: root.pal.accentBright
        value: root.outVol
        maxVal: 1.0
        mutedFlag: root.outMuted
        onIconClicked: root.toggleOutMute()
        onMoved: v => root.setOutVolume(v)
      }

      GlassSliderCapsule {
        visible: root.brightnessFrac >= 0
        barH: 48
        labelText: "Display Brightness"
        iconText: root.brightnessFrac > 0.65 ? "󰃠" : (root.brightnessFrac > 0.30 ? "󰃟" : "󰃞")
        tintStart: root.pal.mix(root.pal.blue, root.pal.accent, 0.55)
        tintEnd: root.pal.accentHi
        value: root.brightnessFrac
        maxVal: 1.0
        onIconClicked: root.setBrightness(root.brightnessFrac > 0.5 ? 0.35 : 0.85)
        onMoved: v => root.setBrightness(Math.max(0.05, v))
      }

      GlassSliderCapsule {
        barH: 44
        labelText: "Microphone"
        iconText: root.inMuted ? "󰍭" : "󰍬"
        tintStart: root.pal.accentDeep
        tintEnd: root.pal.magenta
        value: root.inVol
        maxVal: 1.0
        mutedFlag: root.inMuted
        onIconClicked: root.toggleInMute()
        onMoved: v => root.setInVolume(v)
      }

      // 3. POWER MODE SEGMENTED PILL
      Rectangle {
        id: powerCard
        Layout.fillWidth: true
        Layout.preferredHeight: 38
        Layout.minimumHeight: 38
        radius: 19
        color: root.pal.surfaceInset

        GlassRim {
          cornerRadius: 19
          topColor: root.pal.rimTop
          midColor: root.pal.rimMid
          bottomColor: root.pal.rimBot
          z: 3
        }

        readonly property var profileItems: {
          var arr = [
            { p: PowerProfile.PowerSaver, label: "Saver", icon: "󰌪", tone: root.pal.ok },
            { p: PowerProfile.Balanced, label: "Balanced", icon: "󰾅", tone: root.pal.accent },
            { p: PowerProfile.Performance, label: "Perf", icon: "󰓅", tone: root.pal.warn }
          ]
          if (!PowerProfiles.hasPerformanceProfile) arr.pop()
          return arr
        }
        readonly property int activeIndex: {
          for (var i = 0; i < profileItems.length; i++) {
            if (profileItems[i].p === root.curProfile) return i
          }
          return 1
        }
        readonly property color activeTone: profileItems[activeIndex] ? profileItems[activeIndex].tone : root.pal.accent

        Item {
          id: segTrack
          anchors.fill: parent
          anchors.margins: 4

          Rectangle {
            readonly property int n: Math.max(1, powerCard.profileItems.length)
            height: parent.height
            width: Math.max(0, (parent.width - (n - 1) * 4) / n)
            x: Math.round(powerCard.activeIndex * (width + 4))
            radius: 15
            color: root.pal.alpha(root.pal.mix(powerCard.activeTone, root.pal.popupBg, root.pal.isDark ? 0.42 : 0.16), root.pal.isDark ? 0.72 : 0.88)
            Behavior on x { NumberAnimation { duration: Commons.Style.duration(170); easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: Commons.Style.duration(120) } }

            GlassRim {
              cornerRadius: 15
              topColor: root.pal.alpha(Qt.rgba(1, 1, 1, 1), 0.34)
              midColor: root.pal.rimMid
              bottomColor: root.pal.rimBot
            }
          }

          RowLayout {
            anchors.fill: parent
            spacing: 4
            Repeater {
              model: powerCard.profileItems
              delegate: Item {
                required property var modelData
                readonly property bool active: root.curProfile === modelData.p
                Layout.fillWidth: true; Layout.fillHeight: true

                Row {
                  anchors.centerIn: parent; spacing: 5
                  PlainText {
                    text: modelData.icon
                    color: active ? "#ffffff" : root.pal.textDim
                    font.family: root.pal.iconFont; font.pixelSize: 13
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  PlainText {
                    text: modelData.label
                    color: active ? "#ffffff" : (profMa.containsMouse ? root.pal.text : root.pal.textDim)
                    font.family: root.pal.fontFamily; font.pixelSize: 12
                    font.weight: active ? Font.DemiBold : Font.Medium
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }
                MouseArea {
                  id: profMa
                  anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                  onClicked: root.setPowerProfile(modelData.p)
                }
              }
            }
          }
        }
      }

      // 4. COMPACT 4-TILE BOTTOM ACTION DOCK
      RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 68
        spacing: 9

        component DockTile: Rectangle {
          id: dtRoot
          property string iconText: ""
          property string labelText: ""
          property bool activeFlag: false
          property color activeColor: root.pal.accent
          signal clicked()

          readonly property bool hovered: dtMa.containsMouse && root.drawerOpen
          readonly property color fillBg: root.pal.alpha(root.pal.mix(dtRoot.activeColor, root.pal.popupBg, root.pal.isDark ? 0.48 : 0.16), dtRoot.hovered ? 0.74 : 0.62)

          Layout.fillWidth: true
          Layout.fillHeight: true
          radius: 18
          color: dtRoot.activeFlag
            ? dtRoot.fillBg
            : (dtRoot.hovered ? root.pal.surfaceHover : root.pal.surfaceCard)
          Behavior on color { ColorAnimation { duration: Commons.Style.duration(90) } }

          GlassRim {
            cornerRadius: 18
            topColor: dtRoot.activeFlag ? root.pal.alpha(root.pal.mix(dtRoot.activeColor, Qt.rgba(1, 1, 1, 1), 0.54), 0.56) : root.pal.rimTop
            midColor: root.pal.rimMid
            bottomColor: dtRoot.activeFlag ? root.pal.alpha(dtRoot.activeColor, 0.16) : root.pal.rimBot
          }

          Column {
            anchors.centerIn: parent
            spacing: 5

            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              width: 30; height: 30; radius: 15
              gradient: Gradient {
                GradientStop { position: 0.0; color: dtRoot.activeFlag ? root.pal.mix(dtRoot.activeColor, Qt.rgba(1, 1, 1, 1), 0.28) : (dtRoot.hovered ? root.pal.surfaceHover : root.pal.surfaceHigh) }
                GradientStop { position: 1.0; color: dtRoot.activeFlag ? root.pal.mix(dtRoot.activeColor, root.pal.popupBg, 0.22) : root.pal.surfaceCard }
              }
              GlassRim {
                cornerRadius: 15
                topColor: dtRoot.activeFlag ? Qt.rgba(1, 1, 1, 0.42) : root.pal.rimTop
                midColor: root.pal.rimMid
                bottomColor: root.pal.rimBot
              }
              PlainText {
                anchors.centerIn: parent
                text: dtRoot.iconText
                color: dtRoot.activeFlag ? "#ffffff" : (dtRoot.hovered ? root.pal.textBright : root.pal.textDim)
                font.family: root.pal.iconFont
                font.pixelSize: 14
              }
            }

            PlainText {
              anchors.horizontalCenter: parent.horizontalCenter
              text: dtRoot.labelText
              color: dtRoot.activeFlag ? "#ffffff" : root.pal.text
              font.family: root.pal.fontFamily
              font.pixelSize: 11
              font.weight: dtRoot.activeFlag ? Font.DemiBold : Font.Medium
            }
          }

          MouseArea { id: dtMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dtRoot.clicked() }
        }

        DockTile {
          iconText: root.stayAwake ? "󰅶" : "󰛊"
          labelText: "Awake"
          activeFlag: root.stayAwake
          activeColor: root.pal.accent
          onClicked: root.toggleStayAwake()
        }
        DockTile {
          iconText: "󰖔"
          labelText: "Night"
          activeFlag: root.nightLight
          activeColor: root.pal.warn
          onClicked: root.toggleNightLight()
        }
        DockTile {
          iconText: "󰕾"
          labelText: "Mixer"
          onClicked: root.subPage = "audio"
        }
        DockTile {
          iconText: "󰄀"
          labelText: "Shot"
          onClicked: {
            root.requestClose()
            root.runAction("omarchy capture screenshot")
          }
        }
      }
    }
    }

    // ── AUDIO / MIXER SUBPAGE (lazy-loaded, native real-time PipeWire!) ──
    Loader {
      id: ctlAudioLoader
      Layout.fillWidth: true
      Layout.fillHeight: true
      property bool visited: false
      onLoaded: visited = true
      active: root.subPage === "audio" || visited
      visible: root.subPage === "audio"
      sourceComponent: Flickable {
        contentWidth: width
        contentHeight: audCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

      ColumnLayout {
        id: audCol
        width: parent.width
        spacing: 10

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 8
          SliderRow {
            labelText: "Output"
            iconText: root.outMuted ? "󰖁" : (root.outVol > 0.5 ? "󰕾" : "󰖀")
            iconColor: root.pal.accent
            value: root.outVol; maxVal: 1.0; mutedFlag: root.outMuted
            onIconClicked: root.toggleOutMute()
            onMoved: v => root.setOutVolume(v)
          }
          SliderRow {
            labelText: "Mic"
            iconText: root.inMuted ? "󰍭" : "󰍬"
            iconColor: root.pal.magenta
            value: root.inVol; maxVal: 1.0; mutedFlag: root.inMuted
            onIconClicked: root.toggleInMute()
            onMoved: v => root.setInVolume(v)
          }
        }

        PlainText { text: "Output Devices"; color: root.pal.textMuted; font.family: root.pal.fontFamily; font.pixelSize: 11; font.weight: Font.Medium }
        Repeater {
          model: root.sinksList
          delegate: Rectangle {
            required property var modelData
            Layout.fillWidth: true; implicitHeight: 38; radius: 14
            color: modelData.active ? root.pal.activeTile : (skMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceCard)
            GlassRim { cornerRadius: 14; topColor: modelData.active ? root.pal.activeRimTop : root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
            RowLayout {
              anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
              PlainText { text: modelData.active ? "󰄬" : "󰓃"; color: modelData.active ? "#ffffff" : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 13 }
              PlainText { Layout.fillWidth: true; text: modelData.name; color: root.pal.textBright; font.family: root.pal.fontFamily; font.pixelSize: 12; elide: Text.ElideRight }
              PlainText { text: Math.round(modelData.vol * 100) + "%" + (modelData.muted ? " M" : ""); color: modelData.active ? root.pal.text : root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 10 }
            }
            MouseArea {
              id: skMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
              onClicked: {
                var n = root.pwNodeForId(modelData.id)
                if (n) Pipewire.preferredDefaultAudioSink = n
              }
            }
          }
        }

        PlainText { text: "Input Devices"; color: root.pal.textMuted; font.family: root.pal.fontFamily; font.pixelSize: 11; font.weight: Font.Medium }
        Repeater {
          model: root.sourcesList
          delegate: Rectangle {
            required property var modelData
            Layout.fillWidth: true; implicitHeight: 38; radius: 14
            color: modelData.active ? root.pal.activeTile : (srMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceCard)
            GlassRim { cornerRadius: 14; topColor: modelData.active ? root.pal.activeRimTop : root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
            RowLayout {
              anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
              PlainText { text: modelData.active ? "󰄬" : "󰍬"; color: modelData.active ? "#ffffff" : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 13 }
              PlainText { Layout.fillWidth: true; text: modelData.name; color: root.pal.textBright; font.family: root.pal.fontFamily; font.pixelSize: 12; elide: Text.ElideRight }
              PlainText { text: Math.round(modelData.vol * 100) + "%" + (modelData.muted ? " M" : ""); color: modelData.active ? root.pal.text : root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 10 }
            }
            MouseArea {
              id: srMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
              onClicked: {
                var n = root.pwNodeForId(modelData.id)
                if (n) Pipewire.preferredDefaultAudioSource = n
              }
            }
          }
        }

        PlainText {
          visible: root.streamsList.length > 0
          text: "App Streams"
          color: root.pal.textMuted; font.family: root.pal.fontFamily; font.pixelSize: 11; font.weight: Font.Medium
        }
        Repeater {
          model: root.streamsList
          delegate: Rectangle {
            required property var modelData
            Layout.fillWidth: true; implicitHeight: stCol.implicitHeight + 12; radius: 14
            color: root.pal.surfaceCard
            GlassRim { cornerRadius: 14; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
            ColumnLayout {
              id: stCol
              anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; anchors.topMargin: 6; anchors.bottomMargin: 6
              spacing: 2
              PlainText {
                Layout.fillWidth: true
                text: modelData.name
                color: root.pal.textDim
                font.family: root.pal.fontFamily
                font.pixelSize: 10
                elide: Text.ElideRight
              }
              SliderRow {
                iconText: modelData.muted ? "󰖁" : "󰎆"
                iconColor: root.pal.accent
                value: modelData.vol; maxVal: 1.0; mutedFlag: modelData.muted
                onIconClicked: {
                  var n = root.pwNodeForId(modelData.id)
                  if (n && n.audio) n.audio.muted = !n.audio.muted
                }
                onMoved: v => {
                  var n = root.pwNodeForId(modelData.id)
                  if (n && n.audio) n.audio.volume = Math.max(0, Math.min(1.0, v))
                }
              }
            }
          }
        }
      }
    }
    }

    // ── WI-FI SUBPAGE (lazy-loaded, native real-time NetworkManager!) ─────
    Loader {
      id: ctlWifiLoader
      Layout.fillWidth: true
      Layout.fillHeight: true
      property bool visited: false
      onLoaded: visited = true
      active: root.subPage === "wifi" || visited
      visible: root.subPage === "wifi"
      sourceComponent: ColumnLayout {
        spacing: 8

      Rectangle {
        visible: !root.wifiOn
        Layout.fillWidth: true; Layout.fillHeight: true; radius: 18
        color: root.pal.surfaceCard
        GlassRim { cornerRadius: 18; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
        Column {
          anchors.centerIn: parent; spacing: 10
          PlainText { anchors.horizontalCenter: parent.horizontalCenter; text: "󰤭"; color: root.pal.textMuted; font.family: root.pal.iconFont; font.pixelSize: 28 }
          PlainText { anchors.horizontalCenter: parent.horizontalCenter; text: "Wi-Fi is turned off"; color: root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 12 }
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 96; height: 32; radius: 16; color: root.pal.activeOrb
            PlainText { anchors.centerIn: parent; text: "Turn On"; color: "#ffffff"; font.family: root.pal.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleWifi() }
          }
        }
      }

      Rectangle {
        visible: root.wifiOn && root.pendingWifiSsid !== ""
        Layout.fillWidth: true
        implicitHeight: pwCol.implicitHeight + 16
        radius: 14
        color: root.pal.surfaceCard
        GlassRim { cornerRadius: 14; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }

        ColumnLayout {
          id: pwCol
          anchors.fill: parent; anchors.margins: 9; spacing: 6
          PlainText {
            text: "Password for " + root.pendingWifiSsid
            color: root.pal.textBright; font.family: root.pal.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold
            elide: Text.ElideRight; Layout.fillWidth: true
          }
          RowLayout {
            Layout.fillWidth: true; spacing: 6
            Rectangle {
              Layout.fillWidth: true; Layout.preferredHeight: 32; radius: 11
              color: root.pal.surfaceInset
              TextInput {
                id: pwInput
                anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                verticalAlignment: TextInput.AlignVCenter
                color: root.pal.textBright
                font.family: root.pal.fontFamily; font.pixelSize: 12
                echoMode: TextInput.Password
                clip: true
                text: root.pendingWifiPw
                onTextChanged: root.pendingWifiPw = text
                onAccepted: root.submitWifiPassword()
                onVisibleChanged: if (visible) Qt.callLater(function() { forceActiveFocus() })
              }
            }
            Rectangle {
              Layout.preferredWidth: 64; Layout.preferredHeight: 32; radius: 11; color: root.pal.activeOrb
              PlainText { anchors.centerIn: parent; text: "Join"; color: "#ffffff"; font.family: root.pal.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold }
              MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.submitWifiPassword() }
            }
            Rectangle {
              Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 11; color: root.pal.surfaceHigh
              PlainText { anchors.centerIn: parent; text: "󰅖"; color: root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 12 }
              MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.pendingWifiSsid = ""; root.pendingWifiPw = "" } }
            }
          }
        }
      }

      ListView {
        visible: root.wifiOn
        Layout.fillWidth: true; Layout.fillHeight: true
        clip: true; spacing: 7
        model: root.wifiList

        PlainText {
          anchors.centerIn: parent
          visible: root.wifiList.length === 0
          text: root.wifiDevice && root.wifiDevice.scannerEnabled ? "Scanning Wi-Fi…" : "No networks found"
          color: root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 12
        }

        delegate: Rectangle {
          required property var modelData
          width: ListView.view ? ListView.view.width : 0; height: 44; radius: 14
          color: modelData.active ? root.pal.activeTile : (wMa.containsMouse && root.drawerOpen ? root.pal.surfaceHover : root.pal.surfaceCard)
          Behavior on color { ColorAnimation { duration: Commons.Style.duration(90) } }
          GlassRim { cornerRadius: 14; topColor: modelData.active ? root.pal.activeRimTop : root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }

          RowLayout {
            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 9
            PlainText { text: modelData.signal > 65 ? "󰤨" : modelData.signal > 35 ? "󰤢" : "󰤟"; color: modelData.active ? "#ffffff" : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 16 }
            Column {
              Layout.fillWidth: true; spacing: 0
              PlainText { width: parent.width; elide: Text.ElideRight; text: modelData.ssid; color: root.pal.textBright; font.family: root.pal.fontFamily; font.pixelSize: 12; font.weight: modelData.active ? Font.DemiBold : Font.Normal }
              PlainText {
                text: modelData.active ? "Connected" : (modelData.saved ? "Saved" : (modelData.isSec ? "Secured" : "Open"))
                color: modelData.active ? root.pal.ok : root.pal.textMuted
                font.family: root.pal.fontFamily; font.pixelSize: 10
              }
            }
            PlainText { visible: modelData.isSec && !modelData.active; text: "󰌾"; color: root.pal.textMuted; font.family: root.pal.iconFont; font.pixelSize: 11 }
            PlainText { text: modelData.signal + "%"; color: modelData.active ? "#ffffff" : root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 11 }
          }
          MouseArea {
            id: wMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (modelData.active) root.disconnectWifi()
              else root.connectWifi(modelData.ssid, modelData.saved, modelData.isSec)
            }
          }
        }
      }
    }
    }

    // ── BLUETOOTH SUBPAGE (lazy-loaded, native real-time BlueZ!) ──────────
    Loader {
      id: ctlBtLoader
      Layout.fillWidth: true
      Layout.fillHeight: true
      property bool visited: false
      onLoaded: visited = true
      active: root.subPage === "bt" || visited
      visible: root.subPage === "bt"
      sourceComponent: ColumnLayout {
        spacing: 8

      Rectangle {
        visible: !root.btOn
        Layout.fillWidth: true; Layout.fillHeight: true; radius: 18
        color: root.pal.surfaceCard
        GlassRim { cornerRadius: 18; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
        Column {
          anchors.centerIn: parent; spacing: 10
          PlainText { anchors.horizontalCenter: parent.horizontalCenter; text: "󰂲"; color: root.pal.textMuted; font.family: root.pal.iconFont; font.pixelSize: 28 }
          PlainText { anchors.horizontalCenter: parent.horizontalCenter; text: "Bluetooth is turned off"; color: root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 12 }
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 96; height: 32; radius: 16; color: root.pal.activeOrb
            PlainText { anchors.centerIn: parent; text: "Turn On"; color: "#ffffff"; font.family: root.pal.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleBt() }
          }
        }
      }

      ListView {
        visible: root.btOn
        Layout.fillWidth: true; Layout.fillHeight: true
        clip: true; spacing: 7
        model: root.btList

        PlainText {
          anchors.centerIn: parent
          visible: root.btList.length === 0
          text: root.btScanning ? "Scanning nearby devices…" : "No paired or nearby devices"
          color: root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 12
        }

        delegate: Rectangle {
          required property var modelData
          width: ListView.view ? ListView.view.width : 0; height: 44; radius: 14
          color: modelData.connected ? root.pal.activeTile : (bMa.containsMouse && root.drawerOpen ? root.pal.surfaceHover : root.pal.surfaceCard)
          Behavior on color { ColorAnimation { duration: Commons.Style.duration(90) } }
          GlassRim { cornerRadius: 14; topColor: modelData.connected ? root.pal.activeRimTop : root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }

          RowLayout {
            anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 9
            PlainText { text: modelData.connected ? "󰂱" : "󰂯"; color: modelData.connected ? "#ffffff" : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 16 }
            PlainText { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.name; color: root.pal.textBright; font.family: root.pal.fontFamily; font.pixelSize: 12 }
            PlainText {
              text: modelData.connected ? "Disconnect" : (modelData.paired ? "Connect" : "Pair")
              color: modelData.connected ? root.pal.ok : root.pal.textDim
              font.family: root.pal.fontFamily; font.pixelSize: 11
            }
          }
          MouseArea {
            id: bMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: {
              var dev = root.btDeviceForMac(modelData.mac)
              if (!dev) return
              if (modelData.connected) {
                root.showStatus("Disconnecting " + modelData.name + "…", false)
                dev.disconnect()
              } else if (modelData.paired) {
                root.showStatus("Connecting " + modelData.name + "…", false)
                dev.connect()
              } else {
                root.showStatus("Pairing " + modelData.name + "…", false)
                dev.trusted = true
                dev.pair()
              }
            }
          }
        }
      }
    }
    }
  }
}
