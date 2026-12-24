import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell.Services.Mpris
import qs.Commons as Commons

// Classic Caelestia 4-tab Dashboard drawer (Overview, Media+Cava+Lyrics, System, Weather)
// fused with Astraeus-style ambient media glow, live rings, and synced lyrics.
Item {
  id: root

  required property CaelestiaPalette pal
  required property SysStats stats
  required property WeatherService weather
  required property CavaService cava
  required property LyricsService lyrics
  required property var activePlayer
  required property bool drawerOpen
  property int currentTab: 0    // 0 Overview, 1 Media, 2 System, 3 Weather
  property bool showLyrics: true
  property bool stayAwake: false
  property bool nightLight: false

  signal toggleStayAwake()
  signal toggleNightLight()
  signal runAction(string cmd)
  signal requestClose()

  readonly property real targetWidth: 710
  readonly property real targetHeight: 372
  implicitWidth: targetWidth
  implicitHeight: targetHeight

  // Soft layered ambient glow clipped strictly to a card's rounded interior
  // (Qt Quick's `clip: true` only clips to the square bounding box).
  component AmbientGlow: Canvas {
    id: glowCanvas
    property real cornerRadius: 17
    property color tint: root.pal.accent
    property var circles: []

    function paintSoon() {
      if (visible && width > 2 && height > 2) requestPaint()
    }

    anchors.fill: parent
    anchors.margins: 1
    antialiasing: true
    onVisibleChanged: paintSoon()
    onWidthChanged: paintSoon()
    onHeightChanged: paintSoon()
    onTintChanged: paintSoon()
    onCornerRadiusChanged: paintSoon()
    onCirclesChanged: paintSoon()

    onPaint: {
      var ctx = getContext("2d")
      var w = width
      var h = height
      ctx.reset()
      if (w <= 2 || h <= 2) return

      var r = Math.max(0, Math.min(glowCanvas.cornerRadius, Math.min(w, h) / 2))
      ctx.beginPath()
      ctx.moveTo(r, 0)
      ctx.lineTo(w - r, 0)
      ctx.arcTo(w, 0, w, r, r)
      ctx.lineTo(w, h - r)
      ctx.arcTo(w, h, w - r, h, r)
      ctx.lineTo(r, h)
      ctx.arcTo(0, h, 0, h - r, r)
      ctx.lineTo(0, r)
      ctx.arcTo(0, 0, r, 0, r)
      ctx.closePath()
      ctx.clip()

      var list = glowCanvas.circles || []
      var c = glowCanvas.tint
      for (var i = 0; i < list.length; i++) {
        var item = list[i]
        if (!item || !(item.r > 0) || !(item.alpha > 0)) continue
        ctx.beginPath()
        ctx.arc(item.cx, item.cy, item.r, 0, Math.PI * 2, false)
        ctx.fillStyle = Qt.rgba(c.r, c.g, c.b, item.alpha)
        ctx.fill()
      }
    }
  }

  // Album art thumbnail masked to its rounded interior so cropped cover art
  // never bleeds past rounded corners.
  component RoundedCoverArt: Rectangle {
    id: coverBox
    property real boxSize: 60
    property real cornerRadius: 12
    property int borderPx: 0
    property color borderTint: "transparent"
    property int fallbackIconPx: 24

    Layout.preferredWidth: boxSize
    Layout.preferredHeight: boxSize
    width: boxSize
    height: boxSize
    radius: cornerRadius
    color: root.pal.surfaceHigh
    border.width: borderPx
    border.color: borderTint

    Rectangle {
      id: coverMask
      anchors.fill: parent
      anchors.margins: coverBox.borderPx
      radius: Math.max(0, coverBox.cornerRadius - coverBox.borderPx)
      color: "black"
      visible: false
      layer.enabled: true
    }

    Item {
      id: coverSource
      anchors.fill: parent
      anchors.margins: coverBox.borderPx
      visible: false
      layer.enabled: true

      Image {
        anchors.fill: parent
        source: root.trackArt
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        opacity: 0.35
        visible: root.trackArt !== ""
      }
      Image {
        anchors.fill: parent
        source: root.trackArt
        fillMode: Image.PreserveAspectFit
        smooth: true
        asynchronous: true
        visible: root.trackArt !== ""
      }
    }

    MultiEffect {
      anchors.fill: coverSource
      visible: root.trackArt !== ""
      source: coverSource
      maskEnabled: true
      maskSource: coverMask
      maskThresholdMin: 0.5
      maskSpreadAtMin: 1.0
    }

    PlainText {
      anchors.centerIn: parent
      visible: root.trackArt === ""
      text: "󰎆"
      color: root.pal.accent
      font.family: root.pal.iconFont
      font.pixelSize: coverBox.fallbackIconPx
    }
  }

  // Minute-aligned clock updated ONLY while drawer is open (no seconds shown)
  property date nowDate: new Date()
  function _scheduleDashClock() {
    if (!root.drawerOpen) return
    var now = new Date()
    root.nowDate = now
    dashClockTimer.interval = Math.max(500, (60 - now.getSeconds()) * 1000 - now.getMilliseconds() + 250)
    dashClockTimer.restart()
  }
  Timer {
    id: dashClockTimer
    repeat: false
    onTriggered: root._scheduleDashClock()
  }

  // Live track position ticker (only while Media/Overview is open & playing)
  property real trackPos: 0
  property real trackLen: 0
  readonly property bool isPlaying: !!(activePlayer && activePlayer.playbackState === MprisPlaybackState.Playing)
  readonly property string trackTitle: activePlayer ? String(activePlayer.trackTitle || "") : ""
  readonly property string trackArtist: activePlayer ? String(activePlayer.trackArtist || "") : ""
  readonly property string trackAlbum: activePlayer ? String(activePlayer.trackAlbum || "") : ""
  readonly property string trackArt: activePlayer ? String(activePlayer.trackArtUrl || "") : ""
  readonly property int activeLyricIdx: lyrics.currentLineIndex(trackPos)

  function formatSec(s) {
    var total = Math.max(0, Math.floor(s || 0))
    var m = Math.floor(total / 60)
    var sec = total % 60
    return m + ":" + (sec < 10 ? "0" : "") + sec
  }

  function seekTo(targetSec) {
    if (!root.activePlayer || !root.activePlayer.canSeek) return
    var clamped = Math.max(0, root.trackLen > 0 ? Math.min(root.trackLen, targetSec) : targetSec)
    var cur = Number(root.activePlayer.position || 0)
    root.activePlayer.seek(clamped - cur)
    root.trackPos = clamped
  }

  function syncTrackPos() {
    if (!root.activePlayer) {
      root.trackPos = 0
      root.trackLen = 0
      return
    }
    root.trackPos = Number(root.activePlayer.position || 0)
    root.trackLen = Number(root.activePlayer.length || 0)
  }

  onActivePlayerChanged: if (drawerOpen) syncTrackPos()

  Timer {
    interval: 400
    running: root.drawerOpen && (root.currentTab === 0 || root.currentTab === 1) && root.isPlaying
    repeat: true
    triggeredOnStart: true
    onTriggered: root.syncTrackPos()
  }

  onCurrentTabChanged: {
    if (drawerOpen && currentTab === 3) weather.ensureFresh(false)
    if (drawerOpen && (currentTab === 0 || currentTab === 1)) syncTrackPos()
  }
  onDrawerOpenChanged: {
    if (drawerOpen) {
      _scheduleDashClock()
      syncTrackPos()
      if (currentTab === 3) weather.ensureFresh(false)
    } else {
      dashClockTimer.stop()
    }
  }
  Component.onCompleted: {
    if (drawerOpen) {
      _scheduleDashClock()
      syncTrackPos()
      if (currentTab === 3) weather.ensureFresh(false)
    }
  }

  // Calendar helper data for current month
  readonly property var calModel: {
    var d = root.nowDate
    var y = d.getFullYear()
    var m = d.getMonth()
    var today = d.getDate()
    var first = new Date(y, m, 1).getDay()
    var daysInMonth = new Date(y, m + 1, 0).getDate()
    var cells = []
    for (var b = 0; b < first; b++) cells.push({ label: "", today: false })
    for (var day = 1; day <= daysInMonth; day++) cells.push({ label: String(day), today: day === today })
    return {
      title: Qt.formatDate(d, "MMMM yyyy"),
      cells: cells
    }
  }

  ColumnLayout {
    anchors.fill: parent
    anchors.leftMargin: 18
    anchors.rightMargin: 18
    anchors.topMargin: 10
    anchors.bottomMargin: 16
    spacing: 12

    // ── Pill Tab Strip ───────────────────────────────────────────────────
    Rectangle {
      Layout.fillWidth: true
      Layout.preferredHeight: 38
      radius: 19
      color: root.pal.surfaceInset
      GlassRim { cornerRadius: 19; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot; z: 3 }

      RowLayout {
        anchors.fill: parent
        anchors.margins: 4
        spacing: 4

        Repeater {
          model: [
            { icon: "󰕮", label: "Overview" },
            { icon: "󰎆", label: "Media" },
            { icon: "󰓅", label: "System" },
            { icon: "󰖕", label: "Weather" }
          ]
          delegate: Rectangle {
            required property int index
            required property var modelData
            readonly property bool selected: root.currentTab === index

            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 15
            color: selected
              ? root.pal.activeTile
              : (tabMouse.containsMouse ? root.pal.surfaceHover : "transparent")
            GlassRim {
              visible: selected
              cornerRadius: 15
              topColor: root.pal.activeRimTop
              midColor: root.pal.rimMid
              bottomColor: root.pal.activeRimBot
            }

            Behavior on color { ColorAnimation { duration: Commons.Style.duration(90) } }

            Row {
              anchors.centerIn: parent
              spacing: 7

              PlainText {
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.icon
                color: selected ? root.pal.accentHi : root.pal.textDim
                font.family: root.pal.iconFont
                font.pixelSize: 14
              }

              PlainText {
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.label
                color: selected ? root.pal.textBright : root.pal.textDim
                font.family: root.pal.fontFamily
                font.pixelSize: 12
                font.weight: selected ? Font.DemiBold : Font.Normal
              }
            }

            MouseArea {
              id: tabMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.currentTab = index
            }
          }
        }
      }
    }

    // ── Active Tab Content ───────────────────────────────────────────────
    Item {
      Layout.fillWidth: true
      Layout.fillHeight: true
      clip: true

      // TAB 0: OVERVIEW (lazy-loaded on first visit) ──────────────────────
      Loader {
        id: tab0Loader
        anchors.fill: parent
        property bool visited: false
        onLoaded: visited = true
        active: root.currentTab === 0 || visited
        visible: opacity > 0.01
        opacity: root.currentTab === 0 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(100); easing.type: Easing.OutCubic } }
        sourceComponent: RowLayout {
          spacing: 12

        // Left column: Hero clock + Mini Media + Quick toggles
        ColumnLayout {
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.preferredWidth: 420
          spacing: 10

          // Hero clock card with soft layered ambient glow
          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 96
            Layout.maximumHeight: 96
            Layout.fillHeight: false
            radius: 18
            color: root.pal.surfaceCard

            GlassRim { cornerRadius: 18; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot; z: 3 }

            AmbientGlow {
              cornerRadius: 17
              tint: root.pal.accent
              circles: [
                { cx: width - 29, cy: height / 2, r: 140, alpha: 0.04 },
                { cx: width - 29, cy: height / 2, r: 100, alpha: 0.055 },
                { cx: width - 29, cy: height / 2, r: 60, alpha: 0.07 }
              ]
            }

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 18
              anchors.rightMargin: 18
              spacing: 12

              Column {
                Layout.fillWidth: true
                spacing: 2

                PlainText {
                  text: {
                    var h = root.nowDate.getHours()
                    return h < 5 ? "Good night, Anik" : h < 12 ? "Good morning, Anik" : h < 18 ? "Good afternoon, Anik" : "Good evening, Anik"
                  }
                  color: root.pal.accentHi
                  font.family: root.pal.fontFamily
                  font.pixelSize: 11
                  font.weight: Font.Medium
                }

                PlainText {
                  text: Qt.formatTime(root.nowDate, "h:mm AP")
                  color: root.pal.textBright
                  font.family: root.pal.fontFamily
                  font.pixelSize: 32
                  font.weight: Font.Bold
                }

                PlainText {
                  text: Qt.formatDate(root.nowDate, "dddd, d MMMM yyyy")
                  color: root.pal.textDim
                  font.family: root.pal.fontFamily
                  font.pixelSize: 11
                }
              }

              Column {
                Layout.alignment: Qt.AlignVCenter
                spacing: 6

                Rectangle {
                  radius: 10
                  color: root.pal.surfaceHigh
                  implicitWidth: upRow.implicitWidth + 16
                  implicitHeight: 24
                  Row {
                    id: upRow
                    anchors.centerIn: parent
                    spacing: 5
                    PlainText { text: "󰅐"; color: root.pal.accent2; font.family: root.pal.iconFont; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                    PlainText { text: root.stats.uptimeText || "—"; color: root.pal.text; font.family: root.pal.monoFont; font.pixelSize: 10; anchors.verticalCenter: parent.verticalCenter }
                  }
                }

                Rectangle {
                  radius: 10
                  color: root.pal.surfaceHigh
                  implicitWidth: tmpRow.implicitWidth + 16
                  implicitHeight: 24
                  visible: root.stats.tempC > 0
                  Row {
                    id: tmpRow
                    anchors.centerIn: parent
                    spacing: 5
                    PlainText { text: "󰔏"; color: root.stats.tempC > 75 ? root.pal.urgent : root.pal.warning; font.family: root.pal.iconFont; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                    PlainText { text: root.stats.tempC + "°C"; color: root.pal.text; font.family: root.pal.monoFont; font.pixelSize: 10; anchors.verticalCenter: parent.verticalCenter }
                  }
                }
              }
            }
          }

          // Mini Media Card
          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 82
            Layout.maximumHeight: 82
            Layout.fillHeight: false
            radius: 18
            color: root.pal.surfaceCard
            clip: true
            GlassRim { cornerRadius: 18; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot; z: 3 }

            RowLayout {
              anchors.fill: parent
              anchors.margins: 11
              spacing: 12

              RoundedCoverArt {
                boxSize: 60
                cornerRadius: 12
                fallbackIconPx: 24
              }

              Column {
                Layout.fillWidth: true
                spacing: 2
                PlainText {
                  width: parent.width
                  elide: Text.ElideRight
                  text: root.trackTitle !== "" ? root.trackTitle : "Nothing playing"
                  color: root.pal.textBright
                  font.family: root.pal.fontFamily
                  font.pixelSize: 13
                  font.weight: Font.DemiBold
                }
                PlainText {
                  width: parent.width
                  elide: Text.ElideRight
                  text: root.trackArtist !== "" ? root.trackArtist : "Play music to show controls"
                  color: root.pal.textDim
                  font.family: root.pal.fontFamily
                  font.pixelSize: 11
                }
              }

              Row {
                spacing: 4
                Rectangle {
                  width: 30; height: 30; radius: 15
                  color: prevMini.containsMouse ? root.pal.surfaceHover : "transparent"
                  PlainText { anchors.centerIn: parent; text: "󰒮"; color: root.pal.text; font.family: root.pal.iconFont; font.pixelSize: 16 }
                  MouseArea { id: prevMini; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.activePlayer && root.activePlayer.canGoPrevious) root.activePlayer.previous() }
                }
                Rectangle {
                  width: 34; height: 34; radius: 17
                  color: root.pal.accent
                  PlainText { anchors.centerIn: parent; text: root.isPlaying ? "󰏤" : "󰐊"; color: root.pal.onAccent; font.family: root.pal.iconFont; font.pixelSize: 18 }
                  MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.activePlayer && root.activePlayer.canTogglePlaying) root.activePlayer.togglePlaying() }
                }
                Rectangle {
                  width: 30; height: 30; radius: 15
                  color: nextMini.containsMouse ? root.pal.surfaceHover : "transparent"
                  PlainText { anchors.centerIn: parent; text: "󰒭"; color: root.pal.text; font.family: root.pal.iconFont; font.pixelSize: 16 }
                  MouseArea { id: nextMini; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.activePlayer && root.activePlayer.canGoNext) root.activePlayer.next() }
                }
              }
            }

            MouseArea {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.bottom: parent.bottom
              anchors.rightMargin: 124
              cursorShape: Qt.PointingHandCursor
              onClicked: root.currentTab = 1
            }
          }

          // Mini Resource Rings Row
          Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: root.pal.surfaceCard
            GlassRim { cornerRadius: 18; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot; z: 3 }

            RowLayout {
              anchors.fill: parent
              anchors.margins: 10
              spacing: 8

              RingGauge {
                Layout.alignment: Qt.AlignCenter
                size: 76
                strokeWidth: 5
                value: root.stats.cpuPct / 100.0
                arcColor: root.pal.accent
                trackColor: root.pal.surfaceHigh
                textColor: root.pal.textBright
                labelColor: root.pal.textDim
                fontFamily: root.pal.monoFont
                valueText: Math.round(root.stats.cpuPct) + "%"
                label: "CPU"
              }

              RingGauge {
                Layout.alignment: Qt.AlignCenter
                size: 76
                strokeWidth: 5
                value: root.stats.ramPct / 100.0
                arcColor: root.pal.accent2
                trackColor: root.pal.surfaceHigh
                textColor: root.pal.textBright
                labelColor: root.pal.textDim
                fontFamily: root.pal.monoFont
                valueText: Math.round(root.stats.ramPct) + "%"
                label: "RAM"
              }

              RingGauge {
                Layout.alignment: Qt.AlignCenter
                size: 76
                strokeWidth: 5
                value: root.stats.diskPct / 100.0
                arcColor: root.pal.ok
                trackColor: root.pal.surfaceHigh
                textColor: root.pal.textBright
                labelColor: root.pal.textDim
                fontFamily: root.pal.monoFont
                valueText: Math.round(root.stats.diskPct) + "%"
                label: "DISK"
              }

              Column {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 6

                PlainText { text: "󰇚 " + root.stats.formatRate(root.stats.downBps); color: root.pal.accent2; font.family: root.pal.fontFamily; font.pixelSize: 11; font.weight: Font.Medium }
                PlainText { text: "󰕒 " + root.stats.formatRate(root.stats.upBps); color: root.pal.accentHi; font.family: root.pal.fontFamily; font.pixelSize: 11; font.weight: Font.Medium }
                PlainText { text: root.stats.ramUsedGb.toFixed(1) + " / " + root.stats.ramTotalGb.toFixed(1) + " GB"; color: root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 10 }
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.currentTab = 2
            }
          }
        }

        // Right column: Mini Calendar + Quick actions
        ColumnLayout {
          Layout.preferredWidth: 238
          Layout.minimumWidth: 238
          Layout.maximumWidth: 238
          Layout.fillHeight: true
          spacing: 10

          Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            color: root.pal.surfaceCard
            clip: true
            GlassRim { cornerRadius: 18; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot; z: 3 }

            Column {
              anchors.fill: parent
              anchors.margins: 12
              spacing: 8

              PlainText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.calModel.title
                color: root.pal.textBright
                font.family: root.pal.fontFamily
                font.pixelSize: 13
                font.weight: Font.DemiBold
              }

              Grid {
                anchors.horizontalCenter: parent.horizontalCenter
                columns: 7
                columnSpacing: 2
                rowSpacing: 3

                Repeater {
                  model: ["S", "M", "T", "W", "T", "F", "S"]
                  delegate: Item {
                    required property string modelData
                    width: 28; height: 18
                    PlainText {
                      anchors.centerIn: parent
                      text: modelData
                      color: root.pal.textMuted
                      font.family: root.pal.fontFamily
                      font.pixelSize: 10
                      font.weight: Font.DemiBold
                    }
                  }
                }

                Repeater {
                  model: root.calModel.cells
                  delegate: Rectangle {
                    required property var modelData
                    width: 28; height: 26
                    radius: 8
                    color: modelData.today ? root.pal.activeOrb : "transparent"
                    PlainText {
                      anchors.centerIn: parent
                      text: modelData.label
                      color: modelData.today ? "#ffffff" : root.pal.text
                      font.family: root.pal.fontFamily
                      font.pixelSize: 11
                      font.weight: modelData.today ? Font.Bold : Font.Normal
                    }
                  }
                }
              }
            }
          }

          // Quick mini action bar
          RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 42
            Layout.maximumHeight: 42
            Layout.fillHeight: false
            spacing: 8

            Rectangle {
              Layout.fillWidth: true
              Layout.preferredHeight: 42
              radius: 14
              color: root.stayAwake ? root.pal.activeTile : root.pal.surfaceCard
              GlassRim { cornerRadius: 14; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
              PlainText { anchors.centerIn: parent; text: root.stayAwake ? "󰅶" : "󰛊"; color: root.stayAwake ? root.pal.textBright : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 16 }
              MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleStayAwake() }
            }
            Rectangle {
              Layout.fillWidth: true
              Layout.preferredHeight: 42
              radius: 14
              color: root.nightLight ? root.pal.alpha(root.pal.mix(root.pal.warn, root.pal.popupBg, 0.42), 0.72) : root.pal.surfaceCard
              GlassRim { cornerRadius: 14; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
              PlainText { anchors.centerIn: parent; text: "󰖔"; color: root.nightLight ? root.pal.textBright : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 16 }
              MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toggleNightLight() }
            }
            Rectangle {
              Layout.fillWidth: true
              Layout.preferredHeight: 42
              radius: 14
              color: shotMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceCard
              GlassRim { cornerRadius: 14; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
              PlainText { anchors.centerIn: parent; text: "󰄀"; color: root.pal.text; font.family: root.pal.iconFont; font.pixelSize: 16 }
              MouseArea {
                id: shotMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.requestClose()
                  root.runAction("omarchy capture screenshot")
                }
              }
            }
            Rectangle {
              Layout.fillWidth: true
              Layout.preferredHeight: 42
              radius: 14
              color: pickMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceCard
              GlassRim { cornerRadius: 14; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
              PlainText { anchors.centerIn: parent; text: "󰈋"; color: root.pal.text; font.family: root.pal.iconFont; font.pixelSize: 16 }
              MouseArea {
                id: pickMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.requestClose()
                  root.runAction("hyprpicker -a")
                }
              }
            }
          }
        }
      }
      }

      // TAB 1: MEDIA + CAVA + SYNCED LYRICS (lazy-loaded on first visit) ────
      Loader {
        id: tab1Loader
        anchors.fill: parent
        property bool visited: false
        onLoaded: visited = true
        active: root.currentTab === 1 || visited
        visible: opacity > 0.01
        opacity: root.currentTab === 1 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(100); easing.type: Easing.OutCubic } }
        sourceComponent: Rectangle {
          radius: 20
          color: root.pal.surfaceCard
          GlassRim { cornerRadius: 20; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot; z: 3 }

        // Soft layered ambient glow behind album art (Astraeus signature!)
        AmbientGlow {
          cornerRadius: 19
          tint: root.pal.accent
          opacity: root.isPlaying ? 1.0 : 0.467
          Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(280) } }
          circles: [
            { cx: 119, cy: 139, r: 210, alpha: 0.05 },
            { cx: 119, cy: 139, r: 155, alpha: 0.065 },
            { cx: 119, cy: 139, r: 100, alpha: 0.075 }
          ]
        }

        RowLayout {
          anchors.fill: parent
          anchors.margins: 18
          spacing: 20

          // Cover + Info + Seek + Controls + Cava Visualizer (scoped cleanly to player column)
          ColumnLayout {
            Layout.fillWidth: !root.showLyrics
            Layout.preferredWidth: root.showLyrics ? 344 : 630
            Layout.maximumWidth: root.showLyrics ? 344 : 630
            Layout.minimumWidth: 300
            Layout.fillHeight: true
            spacing: 12

            RowLayout {
              Layout.fillWidth: true
              spacing: 16

              RoundedCoverArt {
                boxSize: 112
                cornerRadius: 18
                borderPx: 0
                fallbackIconPx: 40
              }

              ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                PlainText {
                  Layout.fillWidth: true
                  text: root.trackTitle !== "" ? root.trackTitle : "No active player"
                  color: root.pal.textBright
                  font.family: root.pal.fontFamily
                  font.pixelSize: 18
                  font.weight: Font.Bold
                  wrapMode: Text.WordWrap
                  maximumLineCount: 2
                  elide: Text.ElideRight
                }
                PlainText {
                  Layout.fillWidth: true
                  text: root.trackArtist || "Start Spotify, browser media, or cliamp"
                  color: root.pal.accentHi
                  font.family: root.pal.fontFamily
                  font.pixelSize: 13
                  elide: Text.ElideRight
                }
                PlainText {
                  Layout.fillWidth: true
                  visible: root.trackAlbum !== ""
                  text: root.trackAlbum
                  color: root.pal.textDim
                  font.family: root.pal.fontFamily
                  font.pixelSize: 11
                  elide: Text.ElideRight
                }
              }
            }

            // Interactive Seek Bar
            ColumnLayout {
              Layout.fillWidth: true
              spacing: 4

              Item {
                id: seekBar
                Layout.fillWidth: true
                Layout.preferredHeight: 18
                readonly property real frac: root.trackLen > 0 ? Math.max(0, Math.min(1, root.trackPos / root.trackLen)) : 0

                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width
                  height: 5
                  radius: 3
                  color: root.pal.surfaceHigh

                  Rectangle {
                    height: parent.height
                    width: parent.width * seekBar.frac
                    radius: 3
                    gradient: Gradient {
                      orientation: Gradient.Horizontal
                      GradientStop { position: 0.0; color: root.pal.accent }
                      GradientStop { position: 1.0; color: root.pal.accent2 }
                    }
                  }
                }

                Rectangle {
                  width: 12; height: 12; radius: 6
                  color: root.pal.textBright
                  border.width: 2
                  border.color: root.pal.accent
                  anchors.verticalCenter: parent.verticalCenter
                  x: Math.max(0, Math.min(parent.width - width, parent.width * seekBar.frac - width / 2))
                }

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: mouse => {
                    if (root.activePlayer && root.activePlayer.canSeek && root.trackLen > 0) {
                      root.seekTo((mouse.x / width) * root.trackLen)
                    }
                  }
                }
              }

              RowLayout {
                Layout.fillWidth: true
                PlainText { text: root.formatSec(root.trackPos); color: root.pal.textDim; font.family: root.pal.monoFont; font.pixelSize: 10 }
                Item { Layout.fillWidth: true }
                PlainText { text: root.formatSec(root.trackLen); color: root.pal.textDim; font.family: root.pal.monoFont; font.pixelSize: 10 }
              }
            }

            // Playback Controls
            Row {
              Layout.alignment: Qt.AlignHCenter
              spacing: 12

              Rectangle {
                width: 34; height: 34; radius: 17
                anchors.verticalCenter: parent.verticalCenter
                color: root.activePlayer && root.activePlayer.shuffle ? root.pal.accentSoft : "transparent"
                PlainText { anchors.centerIn: parent; text: "󰒝"; color: root.activePlayer && root.activePlayer.shuffle ? root.pal.accentHi : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 16 }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.activePlayer && root.activePlayer.shuffleSupported) root.activePlayer.shuffle = !root.activePlayer.shuffle }
              }
              Rectangle {
                width: 38; height: 38; radius: 19
                anchors.verticalCenter: parent.verticalCenter
                color: prevBig.containsMouse ? root.pal.surfaceHover : root.pal.surfaceHigh
                PlainText { anchors.centerIn: parent; text: "󰒮"; color: root.pal.textBright; font.family: root.pal.iconFont; font.pixelSize: 18 }
                MouseArea { id: prevBig; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.activePlayer && root.activePlayer.canGoPrevious) root.activePlayer.previous() }
              }
              Rectangle {
                width: 48; height: 48; radius: 24
                color: root.pal.accent
                PlainText { anchors.centerIn: parent; text: root.isPlaying ? "󰏤" : "󰐊"; color: root.pal.onAccent; font.family: root.pal.iconFont; font.pixelSize: 24 }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.activePlayer && root.activePlayer.canTogglePlaying) root.activePlayer.togglePlaying() }
              }
              Rectangle {
                width: 38; height: 38; radius: 19
                anchors.verticalCenter: parent.verticalCenter
                color: nextBig.containsMouse ? root.pal.surfaceHover : root.pal.surfaceHigh
                PlainText { anchors.centerIn: parent; text: "󰒭"; color: root.pal.textBright; font.family: root.pal.iconFont; font.pixelSize: 18 }
                MouseArea { id: nextBig; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.activePlayer && root.activePlayer.canGoNext) root.activePlayer.next() }
              }
              Rectangle {
                width: 34; height: 34; radius: 17
                anchors.verticalCenter: parent.verticalCenter
                color: root.showLyrics ? root.pal.accentSoft : "transparent"
                PlainText { anchors.centerIn: parent; text: "󰧮"; color: root.showLyrics ? root.pal.accentHi : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 16 }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.showLyrics = !root.showLyrics }
              }
            }

            // Live Cava visualizer cleanly below controls (zero bleed into lyrics box)
            Item {
              Layout.fillWidth: true
              Layout.fillHeight: true
              Layout.minimumHeight: 36

              Row {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Math.min(54, parent.height)
                spacing: 4
                opacity: root.isPlaying ? 0.55 : 0.16
                Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(240) } }

                Repeater {
                  model: root.cava.barCount
                  delegate: Rectangle {
                    required property int index
                    readonly property real lvl: (root.cava.values && index < root.cava.values.length) ? Number(root.cava.values[index] || 0) : 0
                    anchors.bottom: parent.bottom
                    width: Math.max(4, (parent.width - (root.cava.barCount - 1) * 4) / root.cava.barCount)
                    height: Math.max(4, lvl * Math.max(20, parent.height - 4))
                    radius: width / 2
                    gradient: Gradient {
                      GradientStop { position: 0.0; color: root.pal.accent2 }
                      GradientStop { position: 1.0; color: root.pal.accent }
                    }
                    Behavior on height { NumberAnimation { duration: Commons.Style.duration(65); easing.type: Easing.OutQuad } }
                  }
                }
              }
            }
          }

          // Synced Lyrics Column (click any line to seek!)
          Rectangle {
            visible: root.showLyrics
            Layout.fillWidth: true
            Layout.preferredWidth: 270
            Layout.minimumWidth: 220
            Layout.fillHeight: true
            radius: 16
            color: root.pal.surfaceInset
            clip: true

            PlainText {
              anchors.centerIn: parent
              visible: root.lyrics.lines.length === 0
              text: root.trackTitle === ""
                ? "Synced lyrics appear here"
                : root.lyrics.status === "loading"
                  ? "Fetching lyrics…"
                  : "No lyrics found"
              color: root.pal.textMuted
              font.family: root.pal.fontFamily
              font.pixelSize: 12
            }

            ListView {
              id: lyricsList
              anchors.fill: parent
              anchors.margins: 12
              clip: true
              spacing: 8
              model: root.lyrics.lines
              visible: root.lyrics.lines.length > 0

              Connections {
                target: root
                function onActiveLyricIdxChanged() {
                  if (root.drawerOpen && root.currentTab === 1 && root.showLyrics && root.lyrics.synced && root.activeLyricIdx >= 0 && lyricsList.count > root.activeLyricIdx) {
                    lyricsList.positionViewAtIndex(root.activeLyricIdx, ListView.Center)
                  }
                }
              }

              delegate: PlainText {
                required property int index
                required property var modelData
                readonly property bool isCurrent: root.lyrics.synced && index === root.activeLyricIdx

                width: lyricsList.width
                text: modelData.text
                wrapMode: Text.WordWrap
                color: !root.lyrics.synced
                  ? root.pal.text
                  : (isCurrent ? root.pal.accentHi : root.pal.alpha(root.pal.textDim, Math.abs(index - root.activeLyricIdx) === 1 ? 0.88 : 0.64))
                font.family: root.pal.fontFamily
                font.pixelSize: isCurrent ? 14 : 12
                font.weight: isCurrent ? Font.Bold : Font.Normal
                Behavior on color { ColorAnimation { duration: Commons.Style.duration(160) } }

                MouseArea {
                  anchors.fill: parent
                  enabled: root.lyrics.synced
                  cursorShape: root.lyrics.synced ? Qt.PointingHandCursor : Qt.ArrowCursor
                  onClicked: {
                    if (root.lyrics.synced && root.activePlayer && root.activePlayer.canSeek) {
                      root.seekTo(modelData.time)
                    }
                  }
                }
              }
            }
          }
        }
      }
      }

      // TAB 2: SYSTEM PERFORMANCE (lazy-loaded on first visit) ──────────────
      Loader {
        id: tab2Loader
        anchors.fill: parent
        property bool visited: false
        onLoaded: visited = true
        active: root.currentTab === 2 || visited
        visible: opacity > 0.01
        opacity: root.currentTab === 2 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(100); easing.type: Easing.OutCubic } }
        sourceComponent: ColumnLayout {
          spacing: 10

        // Top 3 Gauge Cards
        RowLayout {
          Layout.fillWidth: true
          Layout.preferredHeight: 104
          Layout.maximumHeight: 104
          Layout.fillHeight: false
          spacing: 10

          Rectangle {
            Layout.fillWidth: true; Layout.fillHeight: true; radius: 18
            GlassRim { cornerRadius: 18; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
            color: root.pal.surfaceCard
            RowLayout {
              anchors.fill: parent; anchors.margins: 12; spacing: 10
              RingGauge {
                size: 76; strokeWidth: 5; value: root.stats.cpuPct / 100.0
                arcColor: root.pal.accent; trackColor: root.pal.surfaceHigh
                textColor: root.pal.textBright; labelColor: root.pal.textDim
                fontFamily: root.pal.monoFont
                valueText: Math.round(root.stats.cpuPct) + "%"; label: "CPU"
              }
              Column {
                Layout.fillWidth: true; spacing: 3
                PlainText { text: "Processor"; color: root.pal.textBright; font.family: root.pal.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold }
                PlainText { text: root.stats.tempC > 0 ? root.stats.tempC + "°C package" : "Active load"; color: root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 11 }
              }
            }
          }

          Rectangle {
            Layout.fillWidth: true; Layout.fillHeight: true; radius: 18
            GlassRim { cornerRadius: 18; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
            color: root.pal.surfaceCard
            RowLayout {
              anchors.fill: parent; anchors.margins: 12; spacing: 10
              RingGauge {
                size: 76; strokeWidth: 5; value: root.stats.ramPct / 100.0
                arcColor: root.pal.accent2; trackColor: root.pal.surfaceHigh
                textColor: root.pal.textBright; labelColor: root.pal.textDim
                fontFamily: root.pal.monoFont
                valueText: Math.round(root.stats.ramPct) + "%"; label: "RAM"
              }
              Column {
                Layout.fillWidth: true; spacing: 3
                PlainText { text: "Memory"; color: root.pal.textBright; font.family: root.pal.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold }
                PlainText { text: root.stats.ramUsedGb.toFixed(1) + " / " + root.stats.ramTotalGb.toFixed(1) + " GB"; color: root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 11 }
              }
            }
          }

          Rectangle {
            Layout.fillWidth: true; Layout.fillHeight: true; radius: 18
            GlassRim { cornerRadius: 18; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
            color: root.pal.surfaceCard
            RowLayout {
              anchors.fill: parent; anchors.margins: 12; spacing: 10
              RingGauge {
                size: 76; strokeWidth: 5; value: root.stats.diskPct / 100.0
                arcColor: root.pal.ok; trackColor: root.pal.surfaceHigh
                textColor: root.pal.textBright; labelColor: root.pal.textDim
                fontFamily: root.pal.monoFont
                valueText: Math.round(root.stats.diskPct) + "%"; label: "DISK"
              }
              Column {
                Layout.fillWidth: true; spacing: 3
                PlainText { text: "Storage /"; color: root.pal.textBright; font.family: root.pal.fontFamily; font.pixelSize: 12; font.weight: Font.DemiBold }
                PlainText { text: Math.round(root.stats.diskUsedGb) + " / " + Math.round(root.stats.diskTotalGb) + " GB"; color: root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 11 }
              }
            }
          }
        }

        // Bottom: Sparkline Charts + Top Processes
        RowLayout {
          Layout.fillWidth: true
          Layout.fillHeight: true
          Layout.preferredHeight: 176
          spacing: 10

          Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 18
            GlassRim { cornerRadius: 18; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
            color: root.pal.surfaceCard

            ColumnLayout {
              anchors.fill: parent
              anchors.margins: 12
              spacing: 8

              RowLayout {
                Layout.fillWidth: true
                PlainText { text: "CPU History"; color: root.pal.textBright; font.family: root.pal.fontFamily; font.pixelSize: 11; font.weight: Font.DemiBold }
                Item { Layout.fillWidth: true }
                PlainText { text: Math.round(root.stats.cpuPct) + "%"; color: root.pal.accentHi; font.family: root.pal.monoFont; font.pixelSize: 11 }
              }
              Sparkline {
                Layout.fillWidth: true
                Layout.preferredHeight: 54
                samples: root.stats.cpuHist
                maxValue: 1.0
                strokeColor: root.pal.accent
              }

              RowLayout {
                Layout.fillWidth: true
                PlainText { text: "Network"; color: root.pal.textBright; font.family: root.pal.fontFamily; font.pixelSize: 11; font.weight: Font.DemiBold }
                Item { Layout.fillWidth: true }
                PlainText { text: "↓ " + root.stats.formatRate(root.stats.downBps) + "   ↑ " + root.stats.formatRate(root.stats.upBps); color: root.pal.accent2; font.family: root.pal.monoFont; font.pixelSize: 10 }
              }
              Sparkline {
                Layout.fillWidth: true
                Layout.fillHeight: true
                samples: root.stats.downHist
                maxValue: Math.max(1024 * 64, Math.max.apply(null, root.stats.downHist.length ? root.stats.downHist : [1]))
                strokeColor: root.pal.accent2
              }
            }
          }

          Rectangle {
            Layout.preferredWidth: 256
            Layout.fillHeight: true
            radius: 18
            GlassRim { cornerRadius: 18; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
            color: root.pal.surfaceCard

            ColumnLayout {
              anchors.fill: parent
              anchors.margins: 12
              spacing: 6

              PlainText {
                text: "Top Processes"
                color: root.pal.textBright
                font.family: root.pal.fontFamily
                font.pixelSize: 11
                font.weight: Font.DemiBold
              }

              Repeater {
                model: root.stats.topProcs
                delegate: RowLayout {
                  required property var modelData
                  Layout.fillWidth: true
                  spacing: 6

                  PlainText {
                    Layout.fillWidth: true
                    text: String(modelData.name || "")
                    elide: Text.ElideRight
                    color: root.pal.text
                    font.family: root.pal.monoFont
                    font.pixelSize: 11
                  }
                  PlainText {
                    text: Number(modelData.cpu || 0).toFixed(1) + "%"
                    color: root.pal.accentHi
                    font.family: root.pal.monoFont
                    font.pixelSize: 10
                  }
                  PlainText {
                    Layout.preferredWidth: 46
                    horizontalAlignment: Text.AlignRight
                    text: Math.round(Number(modelData.memMb || 0)) + "M"
                    color: root.pal.textDim
                    font.family: root.pal.monoFont
                    font.pixelSize: 10
                  }
                }
              }

              Item { Layout.fillHeight: true }
            }
          }
        }
      }
      }

      // TAB 3: WEATHER (lazy-loaded on first visit) ─────────────────────────
      Loader {
        id: tab3Loader
        anchors.fill: parent
        property bool visited: false
        onLoaded: visited = true
        active: root.currentTab === 3 || visited
        visible: opacity > 0.01
        opacity: root.currentTab === 3 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(100); easing.type: Easing.OutCubic } }
        sourceComponent: Rectangle {
          radius: 20
          color: root.pal.surfaceCard
          GlassRim { cornerRadius: 20; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot; z: 3 }

        PlainText {
          anchors.centerIn: parent
          visible: !root.weather.ready
          text: root.weather.loading ? "Loading forecast…" : (root.weather.error || "Click refresh to fetch weather")
          color: root.pal.textDim
          font.family: root.pal.fontFamily
          font.pixelSize: 13
        }

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: 18
          visible: root.weather.ready
          spacing: 14

          RowLayout {
            Layout.fillWidth: true
            spacing: 16

            PlainText {
              text: root.weather.iconFor(root.weather.code, root.weather.isDay)
              color: root.pal.warning
              font.family: root.pal.iconFont
              font.pixelSize: 48
            }

            Column {
              Layout.fillWidth: true
              spacing: 2
              Row {
                spacing: 10
                PlainText { text: root.weather.tempC + "°C"; color: root.pal.textBright; font.family: root.pal.monoFont; font.pixelSize: 30; font.weight: Font.Bold }
                PlainText { text: root.weather.descFor(root.weather.code); color: root.pal.accentHi; font.family: root.pal.fontFamily; font.pixelSize: 15; anchors.verticalCenter: parent.verticalCenter }
              }
              PlainText {
                text: root.weather.place + "  ·  Feels " + root.weather.feelsC + "°  ·  Humidity " + root.weather.humidity + "%  ·  Wind " + root.weather.windKmh + " km/h"
                color: root.pal.textDim
                font.family: root.pal.fontFamily
                font.pixelSize: 11
              }
            }

            Rectangle {
              Layout.preferredWidth: 34
              Layout.preferredHeight: 34
              radius: 17
              color: wxRef.containsMouse ? root.pal.surfaceHover : root.pal.surfaceHigh
              PlainText { anchors.centerIn: parent; text: "󰑐"; color: root.pal.text; font.family: root.pal.iconFont; font.pixelSize: 16 }
              MouseArea { id: wxRef; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.weather.ensureFresh(true) }
            }
          }

          // Hourly Strip
          RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Repeater {
              model: root.weather.hours
              delegate: Rectangle {
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 74
                radius: 14
                color: root.pal.surfaceHigh
                Column {
                  anchors.centerIn: parent
                  spacing: 4
                  PlainText { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.hour + ":00"; color: root.pal.textDim; font.family: root.pal.monoFont; font.pixelSize: 10 }
                  PlainText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: {
                      var hr = parseInt(modelData.hour, 10)
                      return root.weather.iconFor(modelData.code, hr >= 6 && hr < 18)
                    }
                    color: {
                      var hr2 = parseInt(modelData.hour, 10)
                      return (hr2 >= 6 && hr2 < 18) ? root.pal.warning : root.pal.accent2
                    }
                    font.family: root.pal.iconFont
                    font.pixelSize: 18
                  }
                  PlainText { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.tempC + "°"; color: root.pal.textBright; font.family: root.pal.monoFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                }
              }
            }
          }

          // 5-day Forecast
          ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 6
            Repeater {
              model: root.weather.days
              delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                PlainText { Layout.preferredWidth: 70; text: modelData.label; color: root.pal.text; font.family: root.pal.fontFamily; font.pixelSize: 12 }
                PlainText { Layout.preferredWidth: 32; text: root.weather.iconFor(modelData.code, true); color: root.pal.warning; font.family: root.pal.iconFont; font.pixelSize: 15 }
                PlainText { Layout.fillWidth: true; text: root.weather.descFor(modelData.code); color: root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 11 }
                PlainText { text: modelData.loC + "° / " + modelData.hiC + "°"; color: root.pal.textBright; font.family: root.pal.monoFont; font.pixelSize: 11 }
              }
            }
          }
        }
      }
      }
    }
  }
}
