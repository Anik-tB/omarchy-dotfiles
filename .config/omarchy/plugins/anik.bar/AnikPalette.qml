import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// The full theme palette for the anik bar and its widgets (anik.workspaces,
// anik.resources import this file). Commons.Color only exposes five base
// colours, so this reads the current theme's colors.toml directly and follows
// theme switches. Defaults are the Anik theme's own values.
QtObject {
  id: palette

  property color background: "#14111e"
  property color surface: "#1e1a2c"       // lighter_background
  property color deep: "#0f0d17"          // dark_background: floating islands
  property color outline: "#2e2842"       // selection: pill hairlines
  property color accent: "#a08ae6"        // active workspace, rings
  property color text: "#c5bfe2"          // foreground
  property color textBright: "#e6e2f7"    // bright_foreground
  property color textDim: "#6b6590"       // dark_foreground
  property color muted: "#6e6893"         // empty workspaces, muted icons
  property color alert: "#e2687f"
  property color warn: "#e59a7a"          // orange: busy, not critical
  property color yellow: "#e6c58f"
  property color green: "#8fd4b4"
  property color cyan: "#73c6e2"
  property color blue: "#7d95f5"
  property color magenta: "#c29af0"
  property color brightCyan: "#93d6ec"
  property color brightBlue: "#9cadf8"
  property color brightMagenta: "#d4b6f6"

  // Bar-specific tone scale tracks shell.toml [bar] + [popups] and keeps the
  // entire strip in one cohesive obsidian / ice-lavender / Morpho family.
  readonly property color barBackground: Commons.Color.bar.background
  readonly property color barText: Commons.Color.bar.text
  readonly property color barActive: Commons.Color.bar.active
  readonly property color barBorder: Commons.Color.popups.border
  readonly property color barMuted: muted
  readonly property color barSoft: Qt.rgba(barText.r, barText.g, barText.b, 0.58)
  readonly property color barFaint: Qt.rgba(barMuted.r, barMuted.g, barMuted.b, 0.48)
  readonly property color barHairline: Qt.rgba(barBorder.r, barBorder.g, barBorder.b, 0.65)

  // Logical semantic roles derived from barText, barActive, and colors.toml:
  readonly property color wsActive: barActive
  readonly property color wsInactive: barMuted
  readonly property color barCpu: Qt.tint(magenta, Qt.rgba(barActive.r, barActive.g, barActive.b, 0.25))
  readonly property color barTemp: Qt.tint(blue, Qt.rgba(barText.r, barText.g, barText.b, 0.22))
  readonly property color barRam: Qt.tint(cyan, Qt.rgba(barText.r, barText.g, barText.b, 0.18))
  readonly property color barCpuRam: barRam
  readonly property color barClock: Qt.tint(textBright, Qt.rgba(barActive.r, barActive.g, barActive.b, 0.34))
  readonly property color barLink: barText
  readonly property color barLinkActive: barTemp
  readonly property color barBattery: green
  readonly property color barAudio: barText
  readonly property color barWarm: yellow

  // Status hues (warnings/alerts) from colors.toml
  readonly property color barCoral: warn
  readonly property color barGold: yellow
  readonly property color barRose: alert

  // Panel helpers tracking the active shell surfaces
  readonly property color panelText: Commons.Color.popups.text
  readonly property color panelAccent: barActive

  // One tone scale for everything on the bar, all derived from `text` so the
  // whole strip shares a single hue: primary = text, then these three steps.
  // Accent is reserved for "active/live" (current workspace, visualizer,
  // unread), alert for "needs attention".
  readonly property color soft: Qt.rgba(text.r, text.g, text.b, 0.62)      // labels, paused glyphs
  readonly property color faint: Qt.rgba(text.r, text.g, text.b, 0.4)      // empty workspaces, idle dots
  readonly property color hairline: Qt.rgba(text.r, text.g, text.b, 0.28)  // dividers

  readonly property var keys: ({
    background: "background", lighter_background: "surface", dark_background: "deep", selection: "outline",
    accent: "accent", foreground: "text", bright_foreground: "textBright",
    dark_foreground: "textDim", muted: "muted", red: "alert", orange: "warn",
    yellow: "yellow", green: "green", cyan: "cyan", blue: "blue", magenta: "magenta",
    bright_cyan: "brightCyan", bright_blue: "brightBlue", bright_magenta: "brightMagenta"
  })

  function load(raw) {
    var lines = String(raw || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var m = lines[i].match(/^\s*([a-z_]+)\s*=\s*["']?(#[0-9A-Fa-f]{6})/)
      if (m && keys[m[1]]) palette[keys[m[1]]] = m[2]
    }
  }

  property FileView file: FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme/colors.toml"
    watchChanges: true
    printErrors: false
    onLoaded: palette.load(text())
    onFileChanged: reload()
  }

  // Theme switches replace the theme directory (the file watch goes stale) and
  // reach the shell over IPC, so also re-read whenever the shell's colours move.
  property Timer reloadTimer: Timer { interval: 150; onTriggered: palette.file.reload() }
  property Connections themeChanges: Connections {
    target: Commons.Color
    function onAccentChanged() { palette.reloadTimer.restart() }
    function onBackgroundChanged() { palette.reloadTimer.restart() }
    function onForegroundChanged() { palette.reloadTimer.restart() }
  }
}
