import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Ui
import "../../anik.bar"

// Service is null under anik.bar (see Dnd.qml); fall back to the CLI.
BarIndicator {
  id: root

  AnikPalette { id: themePalette }

  readonly property var nightlightService: bar?.shell?.firstPartyServiceFor("omarchy.nightlight")
  property bool cliEnabled: false

  active: nightlightService ? nightlightService.enabled : cliEnabled
  activeText: "󰔎"
  inactiveText: "󰔎"
  useActiveColor: true
  activeColor: themePalette.barCoral
  activeTooltipText: I18n.t("bar.dayLight")
  inactiveTooltipText: I18n.t("bar.nightLight")

  function refresh() {
    if (!root.nightlightService && !statusProc.running && !toggleProc.running) statusProc.running = true
  }

  function toggle() {
    if (root.nightlightService) {
      root.nightlightService.setNightlight(!root.active)
    } else if (!toggleProc.running) {
      toggleProc.running = true
    }
  }

  Component.onCompleted: refresh()

  Connections {
    target: root.indicatorHost
    ignoreUnknownSignals: true
    function onRefreshRequested() { root.refresh() }
  }

  // hyprsunset profiles can change the temperature on their own.
  Timer {
    interval: 30000
    repeat: true
    running: !root.nightlightService
    onTriggered: root.refresh()
  }

  Process {
    id: statusProc
    command: ["omarchy-toggle-nightlight", "--status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { root.cliEnabled = JSON.parse(text).enabled === true } catch (e) {}
      }
    }
  }

  Process {
    id: toggleProc
    command: ["omarchy-toggle-nightlight"]
    // The widget has two copies of each indicator (active row and hidden row),
    // each with its own CLI state. Refresh them all, or they disagree and the
    // icon vanishes from both rows until the 30 s poll.
    onExited: {
      if (root.indicatorHost && typeof root.indicatorHost.refresh === "function") root.indicatorHost.refresh()
      else root.refresh()
    }
  }

  onPressed: function() { root.toggle() }
}
