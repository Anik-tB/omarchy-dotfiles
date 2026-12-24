import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons

// Live AI Agents usage & rate-limits drawer in Obsidian Crystal Liquid Glass.
Item {
  id: root

  required property CaelestiaPalette pal
  required property AgentsService agents
  required property bool drawerOpen

  signal requestClose()

  property double nowMs: Date.now()

  readonly property real targetWidth: 416
  property real maxHeight: 760
  // Header, spacing and margins around the list take 74px.
  readonly property real targetHeight: Math.round(Math.max(200, Math.min(maxHeight, agentList.contentHeight + 74)))
  implicitWidth: targetWidth
  implicitHeight: targetHeight

  function fmtTokens(n) {
    var v = Number(n || 0)
    if (v >= 1000000000) return (v / 1000000000).toFixed(1) + "B"
    if (v >= 1000000) return (v / 1000000).toFixed(1) + "M"
    if (v >= 1000) return (v / 1000).toFixed(1) + "K"
    return String(Math.round(v))
  }

  function fmtReset(iso, nowMillis) {
    if (!iso) return ""
    var target = Date.parse(String(iso))
    if (!isFinite(target)) return ""
    var sec = Math.floor((target - nowMillis) / 1000)
    if (sec <= 0) return "resetting"
    var d = Math.floor(sec / 86400)
    var h = Math.floor((sec % 86400) / 3600)
    var m = Math.floor((sec % 3600) / 60)
    if (d > 0) return "in " + d + "d " + h + "h"
    if (h > 0) return "in " + h + "h " + m + "m"
    return "in " + Math.max(1, m) + "m"
  }

  function fmtAge(tsMs, nowMillis) {
    if (!tsMs || tsMs <= 0) return ""
    var sec = Math.max(0, Math.floor((nowMillis - tsMs) / 1000))
    if (sec < 60) return "Live"
    if (sec < 3600) return Math.floor(sec / 60) + "m ago"
    if (sec < 86400) return Math.floor(sec / 3600) + "h ago"
    return Math.floor(sec / 86400) + "d ago"
  }

  function _normalizeProviderKey(id, name) {
    var k = String(id || name || "").toLowerCase().trim()
    if (k === "gemini" || k === "antigravity" || k === "google") return "agy"
    if (k === "anthropic") return "claude"
    if (k === "openai") return "codex"
    return k
  }

  function providerIconUrl(id, name) {
    var k = _normalizeProviderKey(id, name)
    var lightVariants = [
      "agy", "codex", "copilot", "cursor", "devin", "grok",
      "grokbot", "hermes", "kimi", "minimax", "muse", "ollama",
      "opencode", "openrouter", "synthetic", "zai"
    ]
    var fixedVariants = ["claude", "deepseek", "fireworks", "kimchi", "qwen", "vibe"]
    if (lightVariants.indexOf(k) >= 0) {
      return Qt.resolvedUrl("../anik.agents/assets/" + k + (root.pal.isDark ? "" : "-light") + ".svg")
    }
    if (fixedVariants.indexOf(k) >= 0) {
      return Qt.resolvedUrl("../anik.agents/assets/" + k + ".svg")
    }
    return ""
  }

  function providerAccent(id, name) {
    var k = _normalizeProviderKey(id, name)
    if (k === "claude") return root.pal.yellow
    if (k === "codex") return root.pal.ok
    if (k === "agy") return root.pal.accentHi
    if (k === "opencode") return root.pal.blue
    if (k === "deepseek" || k === "qwen" || k === "copilot") return root.pal.cyan
    return root.pal.magenta
  }

  Timer {
    interval: 30000
    repeat: true
    running: root.drawerOpen
    triggeredOnStart: true
    onTriggered: root.nowMs = Date.now()
  }

  onDrawerOpenChanged: if (drawerOpen) root.nowMs = Date.now()

  ColumnLayout {
    anchors.fill: parent
    anchors.leftMargin: 16
    anchors.rightMargin: 16
    anchors.topMargin: 14
    anchors.bottomMargin: 16
    spacing: 12

    // Apple Editorial Header
    RowLayout {
      Layout.fillWidth: true
      spacing: 8

      PlainText {
        text: "AI Agents"
        color: root.pal.textBright
        font.family: root.pal.fontFamily
        font.pixelSize: 15
        font.weight: Font.DemiBold
      }

      Rectangle {
        visible: root.agents.providers.length > 0
        Layout.preferredHeight: 20
        Layout.preferredWidth: cntLbl.implicitWidth + 12
        radius: 10
        color: root.pal.surfaceCard
        GlassRim { cornerRadius: 10; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }
        PlainText {
          id: cntLbl
          anchors.centerIn: parent
          text: root.agents.providers.length + " active"
          color: root.pal.textDim
          font.family: root.pal.fontFamily
          font.pixelSize: 10
          font.weight: Font.Medium
        }
      }

      Item { Layout.fillWidth: true }

      Rectangle {
        id: agePill
        visible: root.agents.statusNote !== "" || root.agents.newestFetchedAtMs > 0
        readonly property bool isFresh: !root.agents.refreshing && root.agents.statusNote === "" && (root.nowMs - root.agents.newestFetchedAtMs) < 120000
        Layout.preferredHeight: 24
        Layout.preferredWidth: ageRow.implicitWidth + 14
        radius: 12
        color: root.agents.refreshing
          ? root.pal.activeTile
          : (agePill.isFresh ? root.pal.alpha(root.pal.ok, 0.16) : root.pal.surfaceCard)
        GlassRim {
          cornerRadius: 12
          topColor: root.agents.refreshing ? root.pal.activeRimTop : (agePill.isFresh ? root.pal.alpha(root.pal.ok, 0.36) : root.pal.rimTop)
          midColor: root.pal.rimMid
          bottomColor: root.pal.rimBot
        }

        Row {
          id: ageRow
          anchors.centerIn: parent
          spacing: 5
          Rectangle {
            width: 6
            height: 6
            radius: 3
            anchors.verticalCenter: parent.verticalCenter
            color: root.agents.refreshing
              ? root.pal.accentHi
              : (agePill.isFresh ? root.pal.ok : root.pal.textDim)
          }
          PlainText {
            anchors.verticalCenter: parent.verticalCenter
            text: root.agents.statusNote !== ""
              ? root.agents.statusNote
              : root.fmtAge(root.agents.newestFetchedAtMs, root.nowMs)
            color: root.agents.refreshing
              ? root.pal.textBright
              : (agePill.isFresh ? root.pal.ok : root.pal.textDim)
            font.family: root.pal.fontFamily
            font.pixelSize: 10
            font.weight: Font.Medium
          }
        }
      }

      Rectangle {
        Layout.preferredWidth: 30
        Layout.preferredHeight: 30
        radius: 15
        color: refMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceCard
        Behavior on color { ColorAnimation { duration: Commons.Style.duration(90) } }
        GlassRim { cornerRadius: 15; topColor: root.pal.rimTop; midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }

        PlainText {
          anchors.centerIn: parent
          text: "󰑐"
          color: root.agents.refreshing ? root.pal.accentHi : root.pal.textBright
          font.family: root.pal.iconFont
          font.pixelSize: 13
          RotationAnimation on rotation {
            from: 0
            to: 360
            duration: 900
            loops: Animation.Infinite
            running: root.agents.refreshing && root.drawerOpen
            onRunningChanged: if (!running) parent.rotation = 0
          }
        }
        MouseArea {
          id: refMa
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          cursorShape: Qt.PointingHandCursor
          onClicked: mouse => root.agents.refresh(mouse.button === Qt.RightButton, false)
        }
      }
    }

    Item {
      Layout.fillWidth: true
      Layout.fillHeight: true

      PlainText {
        anchors.centerIn: parent
        visible: root.agents.providers.length === 0
        text: "No agent usage records found"
        color: root.pal.textDim
        font.family: root.pal.fontFamily
        font.pixelSize: 12
      }

      ListView {
        id: agentList
        anchors.fill: parent
        cacheBuffer: 4000  // keeps every card built, so contentHeight is exact
        visible: root.agents.providers.length > 0
        clip: true
        spacing: 11
        boundsBehavior: Flickable.StopAtBounds
        model: root.agents.providers

        delegate: Rectangle {
          id: card
          required property var modelData
          readonly property color brandAccent: root.providerAccent(modelData.id, modelData.name)
          readonly property bool isExpiredOrErr: String(modelData.status || "") !== ""
          readonly property bool hasActivityToday: Number(modelData.todayTokens || 0) > 0 || Number(modelData.todayPrompts || 0) > 0
          readonly property string logoSource: root.providerIconUrl(modelData.id, modelData.name)
          readonly property real maxBar: {
            var arr = modelData.bars || []
            var m = 1
            for (var i = 0; i < arr.length; i++) if (Number(arr[i]) > m) m = Number(arr[i])
            return m
          }

          width: ListView.view ? ListView.view.width : 0
          implicitHeight: cardCol.implicitHeight + 24
          radius: 19
          color: card.hasActivityToday
            ? root.pal.mix(root.pal.surfaceHigh, card.brandAccent, 0.11)
            : root.pal.surfaceCard

          GlassRim {
            cornerRadius: 19
            topColor: card.isExpiredOrErr
              ? root.pal.alpha(root.pal.urgent, 0.42)
              : (card.hasActivityToday ? root.pal.alpha(card.brandAccent, 0.44) : root.pal.rimTop)
            midColor: root.pal.rimMid
            bottomColor: root.pal.rimBot
          }

          ColumnLayout {
            id: cardCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 9

            // Provider Identity
            RowLayout {
              Layout.fillWidth: true
              spacing: 10

              Rectangle {
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: 18
                color: root.pal.alpha(card.brandAccent, card.isExpiredOrErr ? 0.14 : 0.22)
                GlassRim { cornerRadius: 18; topColor: root.pal.alpha(card.brandAccent, 0.42); midColor: root.pal.rimMid; bottomColor: root.pal.rimBot }

                Image {
                  id: providerLogo
                  anchors.centerIn: parent
                  width: 19
                  height: 19
                  source: card.logoSource
                  sourceSize: Qt.size(38, 38)
                  fillMode: Image.PreserveAspectFit
                  smooth: true
                  mipmap: true
                  visible: card.logoSource !== "" && status === Image.Ready
                  opacity: card.isExpiredOrErr ? 0.80 : 1.0
                }

                PlainText {
                  anchors.centerIn: parent
                  visible: !providerLogo.visible
                  text: "󱚣"
                  color: card.brandAccent
                  font.family: root.pal.iconFont
                  font.pixelSize: 16
                }
              }

              ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                RowLayout {
                  Layout.fillWidth: true
                  spacing: 6

                  PlainText {
                    text: card.modelData.name
                    color: root.pal.textBright
                    font.family: root.pal.fontFamily
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                  }

                  Rectangle {
                    visible: card.modelData.tier !== ""
                    radius: 8
                    color: root.pal.alpha(card.brandAccent, 0.18)
                    Layout.preferredWidth: tierTxt.implicitWidth + 10
                    Layout.preferredHeight: 16
                    PlainText {
                      id: tierTxt
                      anchors.centerIn: parent
                      text: card.modelData.tier
                      color: card.brandAccent
                      font.family: root.pal.fontFamily
                      font.pixelSize: 9
                      font.weight: Font.DemiBold
                    }
                  }

                  Item { Layout.fillWidth: true }

                  Rectangle {
                    visible: card.isExpiredOrErr || card.modelData.stale
                    radius: 9
                    color: card.isExpiredOrErr
                      ? root.pal.alpha(root.pal.urgent, 0.22)
                      : root.pal.alpha(root.pal.warning, 0.20)
                    Layout.preferredWidth: stTxt.implicitWidth + 12
                    Layout.preferredHeight: 18
                    PlainText {
                      id: stTxt
                      anchors.centerIn: parent
                      text: card.isExpiredOrErr ? card.modelData.status : "Stale"
                      color: card.isExpiredOrErr ? root.pal.urgent : root.pal.warning
                      font.family: root.pal.fontFamily
                      font.pixelSize: 10
                      font.weight: Font.DemiBold
                    }
                  }
                }

                // Clean proportional account + model line
                RowLayout {
                  Layout.fillWidth: true
                  visible: card.modelData.account !== "" || card.modelData.topModel !== ""
                  spacing: 8

                  PlainText {
                    visible: card.modelData.account !== ""
                    Layout.fillWidth: true
                    text: card.modelData.account
                    color: root.pal.textDim
                    font.family: root.pal.fontFamily
                    font.pixelSize: 10
                    elide: Text.ElideRight
                  }

                  PlainText {
                    visible: card.modelData.topModel !== ""
                    Layout.maximumWidth: 165
                    text: card.modelData.topModel
                    color: root.pal.textMuted
                    font.family: root.pal.fontFamily
                    font.pixelSize: 10
                    elide: Text.ElideMiddle
                  }
                }
              }
            }

            // Sleek Rate-Limit Progress Meters
            ColumnLayout {
              visible: (card.modelData.limits || []).length > 0
              Layout.fillWidth: true
              spacing: 7
              opacity: card.isExpiredOrErr ? 0.78 : 1.0

              Repeater {
                model: card.modelData.limits || []
                delegate: ColumnLayout {
                  required property var modelData
                  readonly property real frac: Math.max(0, Math.min(1, Number(modelData.pct || 0)))
                  readonly property color meterCol: card.isExpiredOrErr
                    ? root.pal.textMuted
                    : (frac >= 0.90 ? root.pal.urgent : (frac >= 0.80 ? root.pal.warn : card.brandAccent))
                  readonly property string resetLabel: root.fmtReset(modelData.resetsAt, root.nowMs)
                  Layout.fillWidth: true
                  spacing: 4

                  RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    PlainText {
                      text: String(modelData.label || "Limit")
                      color: root.pal.text
                      font.family: root.pal.fontFamily
                      font.pixelSize: 11
                      font.weight: Font.Medium
                      Layout.fillWidth: true
                    }

                    PlainText {
                      visible: String(modelData.resetsAt || "") !== "" && resetLabel !== ""
                      text: resetLabel
                      color: root.pal.textMuted
                      font.family: root.pal.fontFamily
                      font.pixelSize: 10
                    }

                    PlainText {
                      text: Math.round(frac * 100) + "%"
                      color: card.isExpiredOrErr ? root.pal.textMuted : root.pal.textBright
                      font.family: root.pal.fontFamily
                      font.pixelSize: 11
                      font.weight: Font.DemiBold
                    }
                  }

                  Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 6
                    radius: 3
                    color: root.pal.surfaceInset

                    Rectangle {
                      height: parent.height
                      width: frac <= 0.005 ? 0 : Math.max(6, parent.width * frac)
                      radius: 3
                      gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: root.pal.alpha(meterCol, 0.78) }
                        GradientStop { position: 1.0; color: meterCol }
                      }
                      Behavior on width { NumberAnimation { duration: Commons.Style.duration(220); easing.type: Easing.OutCubic } }
                    }
                  }
                }
              }
            }

            // Stats + Clean 7-Day Activity Bars
            RowLayout {
              Layout.fillWidth: true
              spacing: 10

              Column {
                spacing: 2
                Layout.fillWidth: true

                Row {
                  spacing: 6
                  PlainText {
                    text: "TODAY"
                    color: root.pal.textMuted
                    font.family: root.pal.fontFamily
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  PlainText {
                    text: card.modelData.todayPrompts + (card.modelData.todayPrompts === 1 ? " prompt" : " prompts")
                    color: card.hasActivityToday ? root.pal.textBright : root.pal.textDim
                    font.family: root.pal.fontFamily
                    font.pixelSize: 11
                    font.weight: card.hasActivityToday ? Font.DemiBold : Font.Normal
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  PlainText {
                    text: "·"
                    color: root.pal.textMuted
                    font.family: root.pal.fontFamily
                    font.pixelSize: 11
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  PlainText {
                    text: root.fmtTokens(card.modelData.todayTokens) + " tok"
                    color: card.hasActivityToday ? card.brandAccent : root.pal.textDim
                    font.family: root.pal.fontFamily
                    font.pixelSize: 11
                    font.weight: card.hasActivityToday ? Font.DemiBold : Font.Normal
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                PlainText {
                  text: "Total: " + card.modelData.totalPrompts + (card.modelData.totalPrompts === 1 ? " prompt · " : " prompts · ") + card.modelData.activeDays + (card.modelData.activeDays === 1 ? " active day" : " active days")
                  color: root.pal.textMuted
                  font.family: root.pal.fontFamily
                  font.pixelSize: 10
                }
              }

              Row {
                id: barsRow
                visible: (card.modelData.bars || []).length > 0
                spacing: 3
                height: 22

                readonly property int barCount: (card.modelData.bars || []).length

                Repeater {
                  model: card.modelData.bars || []
                  delegate: Item {
                    required property real modelData
                    required property int index
                    readonly property bool isTodayBar: index === (barsRow.barCount - 1)
                    width: 6
                    height: barsRow.height

                    Rectangle {
                      anchors.bottom: parent.bottom
                      width: parent.width
                      height: modelData > 0 ? Math.max(4, Math.round((modelData / card.maxBar) * parent.height)) : 3
                      radius: 3
                      opacity: modelData > 0 ? (isTodayBar ? 1.0 : 0.72) : 0.65
                      color: modelData > 0 ? (isTodayBar ? card.brandAccent : root.pal.accent2) : root.pal.alpha(root.pal.textMuted, 0.30)
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
