import QtQuick
import qs.Commons as Commons

// Hover-expandable indicator strip matching anik.indicators:
// - Active indicators sit on the fixed left edge (next to the clock divider).
// - Inactive indicators collapse into a stationary faint dot and glide open rightward on hover.
// - Each icon gets a blooming circular hover highlight (never dimmed by icon opacity).
Item {
  id: root

  required property CaelestiaPalette pal
  property int barHeight: 40

  // Indicator states supplied by Bar.qml
  property bool stayAwake: false
  property bool notifDnd: false
  property bool nightLight: false
  property var nightLightTemp: null
  property int reminderCount: 0
  property string reminderTooltip: "Set Reminder"
  property bool remoteSessionActive: false
  property var remotePeers: []
  property bool recActive: false
  property bool recPaused: false
  property string recTimeText: "00:00"
  property bool pwLoginGranted: false
  property bool pwSudoGranted: false
  property string dictationState: "idle"
  property bool dictationActive: false

  signal toggleStayAwake()
  signal toggleDnd()
  signal toggleNightLight()
  signal triggerReminder()
  signal triggerRecording(bool directCapture)
  signal toggleRecordingPause()
  signal disablePwLogin()
  signal disablePwSudo()
  signal openDictationConfig()
  signal tipRequested(var owner, string text, real centerX)
  signal tipCleared(var owner)

  // Order outward from the clock (matches anik.indicators in centerEnd).
  readonly property var indicatorIds: [
    "stayAwake",
    "dnd",
    "nightLight",
    "reminder",
    "remoteSession",
    "recording",
    "pwLogin",
    "pwSudo",
    "dictation"
  ]

  property bool areaHovered: false
  property var hoveredItems: []
  readonly property bool itemHovered: hoveredItems.length > 0
  property bool hoverRevealHeld: false
  readonly property bool revealInactive: hoverRevealHeld

  // Unified normalized reveal progress so dot shrink, container expansion,
  // and icon cascade stay perfectly synchronized without chained-Behavior lag.
  property real revealProg: revealInactive ? 1 : 0
  Behavior on revealProg {
    NumberAnimation {
      duration: Commons.Style.duration(root.revealInactive ? 220 : 170)
      easing.type: Easing.Bezier
      easing.bezierCurve: Commons.Style.easeOut
    }
  }

  function setItemHovered(hovered, item) {
    var next = hoveredItems.filter(function(existing) { return existing !== item })
    if (hovered) next.push(item)
    hoveredItems = next
    syncHoverReveal()
  }

  function syncHoverReveal() {
    if (areaHovered || itemHovered) {
      hideTimer.stop()
      hoverRevealHeld = true
    } else {
      hideTimer.restart()
    }
  }

  function isActive(id) {
    switch (id) {
      case "stayAwake": return stayAwake
      case "dnd": return notifDnd
      case "nightLight": return nightLight
      case "reminder": return reminderCount > 0
      case "remoteSession": return remoteSessionActive
      case "recording": return recActive
      case "pwLogin": return pwLoginGranted
      case "pwSudo": return pwSudoGranted
      case "dictation": return dictationActive
    }
    return false
  }

  function revealWhenInactive(id) {
    return id !== "remoteSession" && id !== "pwLogin" && id !== "pwSudo"
  }

  function glyphFor(id) {
    switch (id) {
      case "stayAwake": return "󰅶"
      case "dnd": return "󰂛"
      case "nightLight": return "󰔎"
      case "reminder": return "󰢌"
      case "remoteSession": return "󰢹"
      case "recording": return (recActive && recPaused) ? "󰏤" : "󰻂"
      case "pwLogin": return ""
      case "pwSudo": return "󰟵"
      case "dictation": return dictationState === "transcribing" ? "󰔟" : "󰍬"
    }
    return ""
  }

  function activeColorFor(id) {
    switch (id) {
      case "stayAwake": return pal.barWarm
      case "dnd": return pal.urgent
      case "nightLight": return pal.warn
      case "reminder": return pal.barClock
      case "remoteSession": return pal.urgent
      case "recording": return recPaused ? pal.barWarm : pal.urgent
      case "pwLogin": return pal.urgent
      case "pwSudo": return pal.urgent
      case "dictation": return pal.barRam
    }
    return pal.barText
  }

  function pxFor(id) {
    if (id === "pwLogin") return 15
    return 16
  }

  function labelTextFor(id) {
    if (id === "recording" && recActive) return recTimeText
    return ""
  }

  function pressableFor(id) {
    return id !== "remoteSession"
  }

  function tooltipFor(id) {
    switch (id) {
      case "stayAwake":
        return stayAwake ? "Allow idle lock & screensaver" : "Stay awake"
      case "dnd":
        return notifDnd ? "Allow notifications" : "Silence notifications"
      case "nightLight":
        return nightLight
          ? ("Day light" + (nightLightTemp ? " (" + nightLightTemp + "K)" : ""))
          : "Night light"
      case "reminder":
        return reminderTooltip || "Set Reminder"
      case "remoteSession":
        return (remotePeers && remotePeers.length > 0)
          ? ("Remote session from " + remotePeers.join(", "))
          : "Remote session active"
      case "recording":
        if (!recActive) return "Screen recording · Right-click capture"
        return (recPaused ? "Paused " : "Recording ") + recTimeText + " · Click stop · Right-click pause"
      case "pwLogin":
        return "Disable passwordless login"
      case "pwSudo":
        return "Disable passwordless sudo"
      case "dictation":
        return dictationActive ? ("Dictation: " + dictationState) : "Dictate"
    }
    return ""
  }

  function handleClick(id, button) {
    switch (id) {
      case "stayAwake":
        toggleStayAwake()
        break
      case "dnd":
        toggleDnd()
        break
      case "nightLight":
        toggleNightLight()
        break
      case "reminder":
        triggerReminder()
        break
      case "recording":
        if (button === Qt.RightButton) {
          if (recActive) toggleRecordingPause()
          else triggerRecording(true)
        } else {
          triggerRecording(false)
        }
        break
      case "pwLogin":
        disablePwLogin()
        break
      case "pwSudo":
        disablePwSudo()
        break
      case "dictation":
        openDictationConfig()
        break
    }
  }

  Timer {
    id: hideTimer
    interval: 130
    onTriggered: if (!root.areaHovered && !root.itemHovered) root.hoverRevealHeld = false
  }

  implicitWidth: activeRow.implicitWidth + inactiveArea.implicitWidth
  implicitHeight: root.barHeight
  width: implicitWidth
  height: implicitHeight

  HoverHandler {
    id: stripHover
    onHoveredChanged: {
      root.areaHovered = hovered
      root.syncHoverReveal()
    }
  }

  IndicatorBlock {
    id: activeRow
    x: 0
    anchors.verticalCenter: parent.verticalCenter
    isInactiveBlock: false
  }

  Item {
    id: inactiveArea
    readonly property bool hasInactive: inactiveRow.hasVisibleSlots

    x: activeRow.width
    implicitWidth: !hasInactive
      ? 0
      : (20 + Math.max(0, inactiveRow.implicitWidth - 20) * root.revealProg)
    implicitHeight: root.barHeight
    width: implicitWidth
    height: implicitHeight
    clip: true

    // Stationary faint dot pinned at collapsed center (never slides across expanding strip).
    Rectangle {
      x: Math.round((20 - width) / 2)
      anchors.verticalCenter: parent.verticalCenter
      width: 4
      height: 4
      radius: 2
      color: root.pal.barFaint
      opacity: inactiveArea.hasInactive ? Math.max(0, 1 - root.revealProg * 4.0) : 0
      scale: Math.max(0.25, 1 - root.revealProg * 0.75)
    }

    IndicatorBlock {
      id: inactiveRow
      anchors.verticalCenter: parent.verticalCenter
      isInactiveBlock: true
      x: -5 * (1 - root.revealProg)
    }
  }

  component IndicatorBlock: Row {
    id: blockRow
    property bool isInactiveBlock: false
    property bool hasVisibleSlots: false
    spacing: 0

    function syncVisibleSlots() {
      for (var i = 0; i < root.indicatorIds.length; i++) {
        var id = root.indicatorIds[i]
        var active = root.isActive(id)
        if (blockRow.isInactiveBlock ? (!active && root.revealWhenInactive(id)) : active) {
          hasVisibleSlots = true
          return
        }
      }
      hasVisibleSlots = false
    }

    Component.onCompleted: syncVisibleSlots()
    Connections {
      target: root
      function onStayAwakeChanged() { blockRow.syncVisibleSlots() }
      function onNotifDndChanged() { blockRow.syncVisibleSlots() }
      function onNightLightChanged() { blockRow.syncVisibleSlots() }
      function onReminderCountChanged() { blockRow.syncVisibleSlots() }
      function onRemoteSessionActiveChanged() { blockRow.syncVisibleSlots() }
      function onRecActiveChanged() { blockRow.syncVisibleSlots() }
      function onPwLoginGrantedChanged() { blockRow.syncVisibleSlots() }
      function onPwSudoGrantedChanged() { blockRow.syncVisibleSlots() }
      function onDictationActiveChanged() { blockRow.syncVisibleSlots() }
    }

    Repeater {
      model: root.indicatorIds

      delegate: Item {
        id: indBtn
        required property string modelData

        readonly property string indId: modelData
        readonly property bool indActive: root.isActive(indId)
        readonly property bool indRevealable: root.revealWhenInactive(indId)
        readonly property bool slotShown: blockRow.isInactiveBlock
          ? (!indActive && indRevealable)
          : indActive
        readonly property bool canInteract: slotShown && (!blockRow.isInactiveBlock || root.revealProg > 0.40)
        readonly property bool pressable: root.pressableFor(indId)
        readonly property string labelText: root.labelTextFor(indId)
        readonly property color activeCol: root.activeColorFor(indId)
        readonly property bool showPillFill: indId === "recording" && indActive
        readonly property string tip: root.tooltipFor(indId)
        readonly property real targetWidth: labelText !== "" ? Math.max(28, contentRow.implicitWidth + 14) : 28

        // Smooth active <-> inactive slot resize so toggling never jerks neighbors.
        property real slotWidth: slotShown ? targetWidth : 0
        Behavior on slotWidth {
          NumberAnimation {
            duration: Commons.Style.duration(180)
            easing.type: Easing.Bezier
            easing.bezierCurve: Commons.Style.easeOut
          }
        }

        property real slotPresence: slotShown ? 1 : 0
        Behavior on slotPresence {
          NumberAnimation { duration: Commons.Style.duration(160); easing.type: Easing.OutCubic }
        }

        // Phase-locked per-icon reveal: gated after dot shrinks away, and tied to
        // container edge sweep so no icon is ever clipped mid-motion.
        readonly property real revealGate: Math.max(0, Math.min(1, (root.revealProg - 0.10) / 0.35))
        readonly property real sweepFrac: Math.max(0, Math.min(1, (inactiveArea.width - (x + 2)) / Math.max(1, targetWidth - 2)))
        readonly property real revealFrac: blockRow.isInactiveBlock ? (revealGate * sweepFrac) : 1.0
        readonly property real visualFrac: slotPresence * revealFrac

        property real hoverProg: (slotHover.hovered && indBtn.canInteract) ? 1 : 0
        Behavior on hoverProg {
          NumberAnimation {
            duration: Commons.Style.duration(slotHover.hovered ? 170 : 130)
            easing.type: Easing.Bezier
            easing.bezierCurve: Commons.Style.easeOut
          }
        }

        property real pressScale: (pressable && slotMa.pressed) ? 0.9 : 1.0
        Behavior on pressScale {
          NumberAnimation {
            duration: Commons.Style.duration(140)
            easing.type: Easing.Bezier
            easing.bezierCurve: Commons.Style.easeOut
          }
        }

        function clearHoverAndTip() {
          root.setItemHovered(false, indBtn)
          root.tipCleared(indBtn)
        }

        visible: slotShown || slotWidth > 0.5
        width: slotWidth
        height: root.barHeight
        implicitWidth: width
        implicitHeight: height
        clip: !slotShown || slotWidth < targetWidth - 0.5

        onVisibleChanged: if (!visible) clearHoverAndTip()
        onCanInteractChanged: if (!canInteract) clearHoverAndTip()
        Component.onDestruction: clearHoverAndTip()

        onTipChanged: {
          if (slotHover.hovered && indBtn.canInteract && tip !== "") {
            var p = indBtn.mapToItem(null, indBtn.width / 2, 0)
            root.tipRequested(indBtn, tip, p.x)
          }
        }

        HoverHandler {
          id: slotHover
          enabled: indBtn.canInteract
          cursorShape: indBtn.pressable ? Qt.PointingHandCursor : Qt.ArrowCursor
          onHoveredChanged: {
            root.setItemHovered(hovered && indBtn.canInteract, indBtn)
            if (hovered && indBtn.canInteract && indBtn.tip !== "") {
              var p = indBtn.mapToItem(null, indBtn.width / 2, 0)
              root.tipRequested(indBtn, indBtn.tip, p.x)
            } else {
              root.tipCleared(indBtn)
            }
          }
        }

        // Blooming circular hover highlight (pill when recording timer shows).
        Rectangle {
          anchors.centerIn: parent
          width: indBtn.labelText !== "" ? indBtn.width : 28
          height: 28
          radius: 14
          color: indBtn.showPillFill
            ? root.pal.alpha(indBtn.activeCol, 0.22 + 0.08 * indBtn.hoverProg)
            : root.pal.alpha(root.pal.barActive, 0.20)
          opacity: indBtn.visualFrac * (indBtn.showPillFill ? 1.0 : indBtn.hoverProg)
          scale: indBtn.showPillFill
            ? (0.88 + 0.12 * indBtn.visualFrac)
            : ((0.80 + 0.20 * indBtn.hoverProg) * (0.88 + 0.12 * indBtn.visualFrac))
        }

        Row {
          id: contentRow
          anchors.centerIn: parent
          spacing: 5
          opacity: (indBtn.indActive ? 1.0 : 0.45) * indBtn.visualFrac
          scale: (0.86 + 0.14 * indBtn.visualFrac) * indBtn.pressScale

          PlainText {
            anchors.verticalCenter: parent.verticalCenter
            text: root.glyphFor(indBtn.indId)
            color: indBtn.indActive ? indBtn.activeCol : root.pal.barText
            font.family: root.pal.iconFont
            font.pixelSize: root.pxFor(indBtn.indId)
          }

          PlainText {
            visible: indBtn.labelText !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: indBtn.labelText
            color: indBtn.activeCol
            font.family: root.pal.monoFont
            font.pixelSize: 12
            font.weight: Font.Bold
          }
        }

        MouseArea {
          id: slotMa
          anchors.fill: parent
          hoverEnabled: false
          enabled: indBtn.canInteract && indBtn.pressable
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          cursorShape: indBtn.pressable ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: mouse => root.handleClick(indBtn.indId, mouse.button)
        }
      }
    }
  }
}
