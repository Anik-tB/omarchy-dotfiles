import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// Floating Notifications drawer backed by Bar.qml's single shared state mirror
// of anik.notifications ({live,history,quiet}.json) and atomic IPC commands.
// All dynamic text uses PlainText so notification content can never inject markup.
Item {
  id: root

  required property CaelestiaPalette pal
  required property bool drawerOpen
  property bool dnd: false
  property var entries: []
  property int liveCount: 0

  signal runAction(string cmd)
  signal seenNow()
  signal requestReload()
  signal requestToggleDnd()
  signal optimisticClear()
  signal optimisticDismiss(string key, string closedTs)

  property double nowMs: Date.now()
  property var dismissQueue: []
  property bool clearPending: false

  readonly property real targetWidth: 356
  readonly property real targetHeight: 392
  implicitWidth: targetWidth
  implicitHeight: targetHeight

  readonly property string openAppScript: Quickshell.env("HOME") + "/.config/omarchy/plugins/anik.notifications/open-app.sh"

  function safeExecArgv(raw) {
    if (!raw) return null
    try {
      var arr = JSON.parse(String(raw))
      if (!Array.isArray(arr) || arr.length === 0) return null
      var out = []
      for (var i = 0; i < arr.length; i++) {
        if (typeof arr[i] !== "string" && typeof arr[i] !== "number") return null
        out.push(String(arr[i]))
      }
      if (!out[0] || out[0].charAt(0) === "-") return null
      return out
    } catch (e) {
      return null
    }
  }

  function relTime(tsSec, nowMillis) {
    var sec = Math.max(0, Math.floor((nowMillis - Number(tsSec || 0) * 1000) / 1000))
    if (sec < 60) return "now"
    if (sec < 3600) return Math.floor(sec / 60) + "m"
    if (sec < 86400) return Math.floor(sec / 3600) + "h"
    return Math.floor(sec / 86400) + "d"
  }

  function openEntry(entry) {
    var argv = safeExecArgv(entry.execArgv)
    if (argv) {
      Quickshell.execDetached(argv)
    } else if (entry.app || entry.appIcon) {
      Quickshell.execDetached([root.openAppScript, String(entry.app || ""), String(entry.appIcon || "")])
    }
  }

  function runNextDismiss() {
    if (removeProc.running || dismissQueue.length === 0) return
    var next = dismissQueue[0]
    dismissQueue = dismissQueue.slice(1)
    if (next.isLive && next.key !== "") {
      removeProc.command = ["omarchy-shell", "notifications", "dismissKey", next.key]
    } else if (next.isLive) {
      removeProc.command = ["omarchy-shell", "notifications", "dismiss", next.summary]
    } else if (next.key !== "") {
      removeProc.command = ["omarchy-shell", "notifications", "removeHistory", next.key, next.closedTs]
    } else {
      runNextDismiss()
      return
    }
    removeProc.running = true
  }

  function dismissEntry(entry) {
    if (!entry) return
    var k = String(entry.key || "")
    var cts = String(entry.closedTs || "")
    root.optimisticDismiss(k, cts)
    var q = dismissQueue.slice()
    q.push({
      key: k,
      closedTs: cts,
      summary: String(entry.summary || ""),
      isLive: !!entry.isLive
    })
    dismissQueue = q
    runNextDismiss()
  }

  function clearAll() {
    dismissQueue = []
    root.optimisticClear()
    root.seenNow()
    if (clearProc.running) {
      clearPending = true
      return
    }
    clearProc.running = true
  }

  Timer {
    interval: 30000
    repeat: true
    running: root.drawerOpen
    triggeredOnStart: true
    onTriggered: root.nowMs = Date.now()
  }

  onDrawerOpenChanged: {
    if (drawerOpen) {
      root.nowMs = Date.now()
      root.requestReload()
      root.seenNow()
    }
  }

  Process {
    id: removeProc
    onExited: {
      if (root.dismissQueue.length > 0) {
        root.runNextDismiss()
      } else {
        root.requestReload()
      }
    }
  }

  Process {
    id: clearProc
    command: ["omarchy-shell", "notifications", "clearAllAndHistory"]
    onExited: {
      root.seenNow()
      if (root.clearPending) {
        root.clearPending = false
        clearProc.running = true
      } else {
        root.requestReload()
      }
    }
  }

  ColumnLayout {
    anchors.fill: parent
    anchors.margins: 14
    spacing: 10

    RowLayout {
      Layout.fillWidth: true
      spacing: 8

      PlainText {
        text: "Notifications"
        color: root.pal.textBright
        font.family: root.pal.fontFamily
        font.pixelSize: 14
        font.weight: Font.DemiBold
        Layout.fillWidth: true
      }

      // Focus / DND Toggle Pill
      Rectangle {
        Layout.preferredHeight: 28
        Layout.preferredWidth: dndRow.implicitWidth + 16
        radius: 14
        color: root.dnd ? root.pal.activeTile : (dndMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceCard)
        Behavior on color { ColorAnimation { duration: Commons.Style.duration(100) } }

        Row {
          id: dndRow
          anchors.centerIn: parent
          spacing: 5
          PlainText { text: root.dnd ? "󰂛" : "󰂚"; color: root.dnd ? root.pal.textBright : root.pal.textDim; font.family: root.pal.iconFont; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
          PlainText { text: root.dnd ? "DND" : "Active"; color: root.dnd ? root.pal.textBright : root.pal.textDim; font.family: root.pal.fontFamily; font.pixelSize: 10; font.weight: root.dnd ? Font.DemiBold : Font.Normal; anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea {
          id: dndMa
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.requestToggleDnd()
        }
      }

      // Clear All button
      Rectangle {
        Layout.preferredHeight: 28
        Layout.preferredWidth: clrTxt.implicitWidth + 16
        radius: 14
        visible: root.entries.length > 0
        color: clrMa.containsMouse ? root.pal.alpha(root.pal.urgent, 0.28) : root.pal.surfaceCard
        Behavior on color { ColorAnimation { duration: Commons.Style.duration(100) } }
        PlainText {
          id: clrTxt
          anchors.centerIn: parent
          text: "Clear"
          color: clrMa.containsMouse ? root.pal.urgent : root.pal.textDim
          font.family: root.pal.fontFamily
          font.pixelSize: 10
        }
        MouseArea {
          id: clrMa
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.clearAll()
        }
      }
    }

    Item {
      Layout.fillWidth: true
      Layout.fillHeight: true

      Column {
        anchors.centerIn: parent
        visible: root.entries.length === 0
        spacing: 6
        PlainText {
          anchors.horizontalCenter: parent.horizontalCenter
          text: root.dnd ? "󰂛" : "󰂜"
          color: root.pal.textMuted
          font.family: root.pal.iconFont
          font.pixelSize: 28
        }
        PlainText {
          anchors.horizontalCenter: parent.horizontalCenter
          text: root.dnd ? "Do Not Disturb is on" : "All caught up"
          color: root.pal.textDim
          font.family: root.pal.fontFamily
          font.pixelSize: 12
        }
      }

      ListView {
        anchors.fill: parent
        clip: true
        spacing: 7
        visible: root.entries.length > 0
        model: root.entries

        delegate: Rectangle {
          id: nCard
          required property var modelData
          width: ListView.view ? ListView.view.width : 0
          implicitHeight: cardCol.implicitHeight + 18
          radius: 16
          color: cardMa.containsMouse
            ? root.pal.surfaceHover
            : (modelData.isLive ? root.pal.mix(root.pal.surfaceHigh, root.pal.accent, 0.14) : root.pal.surfaceCard)
          Behavior on color { ColorAnimation { duration: Commons.Style.duration(90) } }

          GlassRim {
            cornerRadius: 16
            topColor: modelData.isLive ? root.pal.activeRimTop : root.pal.rimTop
            midColor: root.pal.rimMid
            bottomColor: root.pal.rimBot
          }

          MouseArea {
            id: cardMa
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => {
              if (mouse.button === Qt.RightButton) root.dismissEntry(nCard.modelData)
              else root.openEntry(nCard.modelData)
            }
          }

          ColumnLayout {
            id: cardCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 8
            anchors.leftMargin: 11
            anchors.rightMargin: 9
            spacing: 2

            RowLayout {
              Layout.fillWidth: true
              spacing: 6
              PlainText {
                Layout.fillWidth: true
                text: nCard.modelData.app
                color: root.pal.accentHi
                font.family: root.pal.fontFamily
                font.pixelSize: 10
                font.weight: Font.Medium
                elide: Text.ElideRight
              }
              PlainText {
                text: root.relTime(nCard.modelData.ts, root.nowMs)
                color: root.pal.textMuted
                font.family: root.pal.monoFont
                font.pixelSize: 9
              }
              Rectangle {
                Layout.preferredWidth: 18
                Layout.preferredHeight: 18
                radius: 9
                color: xMa.containsMouse ? root.pal.alpha(root.pal.urgent, 0.25) : "transparent"
                PlainText {
                  anchors.centerIn: parent
                  text: "󰅖"
                  color: xMa.containsMouse ? root.pal.urgent : root.pal.textMuted
                  font.family: root.pal.iconFont
                  font.pixelSize: 10
                }
                MouseArea {
                  id: xMa
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.dismissEntry(nCard.modelData)
                }
              }
            }

            PlainText {
              Layout.fillWidth: true
              visible: nCard.modelData.summary !== ""
              text: nCard.modelData.summary
              color: root.pal.textBright
              font.family: root.pal.fontFamily
              font.pixelSize: 12
              font.weight: Font.DemiBold
              wrapMode: Text.WordWrap
              maximumLineCount: 2
              elide: Text.ElideRight
            }

            PlainText {
              Layout.fillWidth: true
              visible: nCard.modelData.body !== ""
              text: nCard.modelData.body
              color: root.pal.text
              font.family: root.pal.fontFamily
              font.pixelSize: 11
              wrapMode: Text.WordWrap
              maximumLineCount: 2
              elide: Text.ElideRight
            }
          }
        }
      }
    }
  }
}
