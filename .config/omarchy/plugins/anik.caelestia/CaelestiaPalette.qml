import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// Merged live palette: Midnight Velvet Purple Liquid Glass with Adwaita Sans typography.
QtObject {
  id: root

  // Base colors read directly from colors.toml (defaults = Soft Velvet Lavender)
  property color baseBg: "#131022"
  property color baseFg: "#ebe4fc"
  property color baseSurface: "#1d1833"
  property color baseDeep: "#0d0b18"
  property color baseOutline: "#2b2349"
  property color baseAccent: "#a78bfa"
  property color baseTextBright: "#ffffff"
  property color baseTextDim: "#968cc0"
  property color baseMuted: "#8b81b0"
  property color baseAlert: "#fb7185"
  property color baseWarn: "#f59e0b"
  property color baseYellow: "#fbbf24"
  property color baseGreen: "#34d399"
  property color baseCyan: "#67e8f9"
  property color baseBlue: "#93a5fd"
  property color baseMagenta: "#c4b5fd"

  // Live shell.toml roles
  readonly property color accent: Commons.Color.bar.active
  readonly property color accentDeep: mix(barActive, Qt.rgba(0.42, 0.25, 0.82, 1), 0.34)
  readonly property color accentBright: mix(barActive, Qt.rgba(0.95, 0.91, 1.0, 1), 0.46)
  readonly property color barText: Commons.Color.bar.text
  readonly property color barActive: Commons.Color.bar.active
  readonly property color _popupBgRaw: Commons.Color.popups.background
  readonly property color popupBg: Qt.rgba(_popupBgRaw.r, _popupBgRaw.g, _popupBgRaw.b, 1.0)
  readonly property color _popupTextRaw: Commons.Color.popups.text
  readonly property color popupText: Qt.rgba(_popupTextRaw.r, _popupTextRaw.g, _popupTextRaw.b, 1.0)
  readonly property color _popupBorderRaw: Commons.Color.popups.border
  readonly property color popupBorder: Qt.rgba(_popupBorderRaw.r, _popupBorderRaw.g, _popupBorderRaw.b, 1.0)

  function mix(a, b, t) {
    var k = Math.max(0, Math.min(1, t))
    return Qt.rgba(
      a.r + (b.r - a.r) * k,
      a.g + (b.g - a.g) * k,
      a.b + (b.b - a.b) * k,
      a.a + (b.a - a.a) * k
    )
  }

  function alpha(c, a) {
    return Qt.rgba(c.r, c.g, c.b, Math.max(0, Math.min(1, a)))
  }

  function luma(c) {
    return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
  }

  readonly property bool isDark: luma(popupBg) < 0.45

  // High-contrast frost typography anchored for pure white & dark backgrounds
  readonly property color textBright: isDark ? Qt.rgba(1, 1, 1, 1) : mix(baseTextBright, Qt.rgba(0.05, 0.04, 0.10, 1), 0.35)
  readonly property color text: isDark ? mix(popupText, Qt.rgba(1, 1, 1, 1), 0.42) : mix(popupText, Qt.rgba(0.06, 0.05, 0.12, 1), 0.22)
  readonly property color textDim: isDark ? mix(popupText, Qt.rgba(0.88, 0.84, 1.0, 1), 0.40) : mix(popupText, popupBg, 0.28)
  readonly property color textMuted: isDark ? mix(mix(baseMuted, Qt.rgba(0.92, 0.88, 1.0, 1), 0.58), popupText, 0.24) : mix(popupText, popupBg, 0.42)

  // Semantic roles boosted for frosted velvet glass
  readonly property color alert: isDark ? mix(baseAlert, textBright, 0.22) : mix(baseAlert, baseDeep, 0.22)
  readonly property color warn: isDark ? mix(baseWarn, textBright, 0.24) : mix(baseWarn, baseDeep, 0.24)
  readonly property color yellow: isDark ? mix(baseYellow, textBright, 0.20) : mix(baseYellow, baseDeep, 0.24)
  readonly property color green: isDark ? mix(baseGreen, textBright, 0.20) : mix(baseGreen, baseDeep, 0.24)
  readonly property color cyan: isDark ? mix(baseCyan, textBright, 0.18) : mix(baseCyan, baseDeep, 0.22)
  readonly property color blue: isDark ? mix(baseBlue, textBright, 0.20) : mix(baseBlue, baseDeep, 0.18)
  readonly property color magenta: isDark ? mix(baseMagenta, textBright, 0.20) : mix(baseMagenta, baseDeep, 0.18)
  readonly property color urgent: alert
  readonly property color warning: yellow
  readonly property color muted: textMuted
  readonly property color ok: green

  // Translucent Soft Amethyst-Lavender surfaces (lighter, airier purple glass)
  readonly property color frame: isDark ? alpha(mix(baseDeep, Qt.rgba(0.08, 0.06, 0.16, 1), 0.20), 0.50) : alpha(mix(popupBg, Qt.rgba(1, 1, 1, 1), 0.28), 0.72)
  readonly property color surface: popupBg
  readonly property color surfaceCard: isDark ? alpha(mix(popupBg, Qt.rgba(0.84, 0.78, 1.0, 1), 0.16), 0.46) : alpha(mix(popupBg, Qt.rgba(1, 1, 1, 1), 0.42), 0.64)
  readonly property color surfaceHigh: isDark ? alpha(mix(popupBg, Qt.rgba(0.87, 0.82, 1.0, 1), 0.23), 0.54) : alpha(mix(popupBg, Qt.rgba(1, 1, 1, 1), 0.54), 0.74)
  readonly property color surfaceHover: isDark ? alpha(mix(popupBg, Qt.rgba(0.90, 0.86, 1.0, 1), 0.32), 0.62) : alpha(mix(popupBg, Qt.rgba(1, 1, 1, 1), 0.66), 0.84)
  readonly property color surfaceInset: isDark ? alpha(mix(popupBg, Qt.rgba(0.02, 0.01, 0.06, 1), 0.36), 0.44) : alpha(mix(popupBg, Qt.rgba(0, 0, 0, 1), 0.07), 0.54)

  // Luminous soft violet active tiles & orbs (white glyphs stay sharp over both dark & white)
  readonly property color activeTile: isDark ? alpha(mix(barActive, popupBg, 0.38), 0.58) : alpha(mix(barActive, Qt.rgba(1, 1, 1, 1), 0.14), 0.86)
  readonly property color activeTileHover: isDark ? alpha(mix(barActive, popupBg, 0.28), 0.70) : alpha(barActive, 0.92)
  readonly property color activeOrb: isDark ? mix(barActive, Qt.rgba(0.48, 0.30, 0.90, 1), 0.28) : barActive
  readonly property color orbGlyph: "#ffffff"

  // Fresnel optical bevel rims (bright overhead catchlight with clearly defined side & bottom edges)
  readonly property color rimTop: isDark ? alpha(Qt.rgba(0.96, 0.93, 1.0, 1), 0.30) : alpha(Qt.rgba(1, 1, 1, 1), 0.84)
  readonly property color rimMid: isDark ? alpha(Qt.rgba(0.93, 0.88, 1.0, 1), 0.17) : alpha(Qt.rgba(0, 0, 0, 1), 0.10)
  readonly property color rimBot: isDark ? alpha(mix(Qt.rgba(0.92, 0.87, 1.0, 1), barActive, 0.25), 0.16) : alpha(Qt.rgba(0, 0, 0, 1), 0.14)
  readonly property color activeRimTop: isDark ? alpha(mix(barActive, Qt.rgba(1, 1, 1, 1), 0.60), 0.64) : alpha(barActive, 0.65)
  readonly property color activeRimBot: isDark ? alpha(mix(barActive, Qt.rgba(0.90, 0.85, 1.0, 1), 0.25), 0.32) : alpha(barActive, 0.28)
  readonly property color tileRim: rimTop

  // Liquid-glass outer shell & top specular glow (lighter airy plum glass)
  readonly property color glassShell: alpha(popupBg, isDark ? 0.56 : 0.72)
  readonly property color glassBorder: isDark ? alpha(mix(Qt.rgba(0.95, 0.90, 1.0, 1), barActive, 0.28), 0.32) : alpha(mix(popupBorder, Qt.rgba(0, 0, 0, 1), 0.15), 0.38)
  readonly property color glassBorderBot: isDark ? alpha(mix(Qt.rgba(0.92, 0.86, 1.0, 1), barActive, 0.36), 0.30) : alpha(mix(popupBorder, Qt.rgba(0, 0, 0, 1), 0.20), 0.34)
  readonly property color glassInnerRim: isDark ? alpha(Qt.rgba(0.97, 0.94, 1.0, 1), 0.28) : alpha(Qt.rgba(1, 1, 1, 1), 0.76)
  readonly property color glassSheen: isDark ? alpha(Qt.rgba(0.98, 0.96, 1.0, 1), 0.42) : alpha(Qt.rgba(1, 1, 1, 1), 0.90)
  readonly property color glassSheenTop: isDark ? alpha(Qt.rgba(0.90, 0.84, 1.0, 1), 0.14) : alpha(Qt.rgba(1, 1, 1, 1), 0.38)
  readonly property color glassSheenMid: isDark ? alpha(Qt.rgba(0.90, 0.84, 1.0, 1), 0.04) : alpha(Qt.rgba(1, 1, 1, 1), 0.10)
  readonly property color cardSheen: rimTop

  readonly property color accentHi: isDark ? mix(barActive, Qt.rgba(0.97, 0.94, 1.0, 1), 0.54) : mix(barActive, baseDeep, 0.18)
  readonly property color accentSoft: activeTile
  readonly property color accentStrong: activeTileHover
  readonly property color accentBorder: alpha(barActive, isDark ? 0.52 : 0.42)
  readonly property color onAccent: luma(barActive) > 0.68 ? Qt.rgba(0.05, 0.04, 0.10, 1) : Qt.rgba(1, 1, 1, 1)
  readonly property color accent2: blue

  // Exact harmonious Midnight Velvet top-bar strip colors
  readonly property color barCpu: Qt.tint(baseMagenta, alpha(barActive, 0.22))
  readonly property color barTemp: Qt.tint(baseBlue, alpha(barText, 0.20))
  readonly property color barRam: Qt.tint(baseCyan, alpha(barText, 0.16))
  readonly property color barClock: Qt.tint(textBright, alpha(barActive, 0.26))
  readonly property color barBattery: baseGreen
  readonly property color barWarm: baseYellow
  readonly property color barLink: barText
  readonly property color barMuted: baseMuted
  readonly property color barHairline: alpha(barText, 0.30)
  readonly property color barFaint: alpha(baseMuted, 0.55)

  readonly property color line: isDark ? alpha(Qt.rgba(0.92, 0.85, 1.0, 1), 0.11) : alpha(Qt.rgba(0, 0, 0, 1), 0.09)
  readonly property color lineStrong: alpha(barActive, isDark ? 0.45 : 0.35)

  readonly property string fontFamily: "Adwaita Sans"
  readonly property string iconFont: "CaskaydiaMono Nerd Font"
  readonly property string monoFont: "JetBrainsMono Nerd Font"
  readonly property string clockFont: "Electroharmonix"
  readonly property string omarchyFont: "omarchy"

  function loadColors(raw) {
    var lines = String(raw || "").split("\n")
    var parsed = ({})
    for (var i = 0; i < lines.length; i++) {
      var m = lines[i].match(/^\s*([a-z0-9_]+)\s*=\s*["']?(#[0-9A-Fa-f]{6})/)
      if (m) parsed[m[1]] = m[2]
    }
    baseBg = parsed.background || parsed.color0 || Commons.Color.background
    baseFg = parsed.foreground || parsed.color7 || Commons.Color.foreground
    baseAccent = parsed.accent || parsed.color4 || Commons.Color.accent
    var dark = luma(baseBg) < 0.45
    baseSurface = parsed.lighter_background || (dark ? mix(baseBg, baseFg, 0.08) : mix(baseBg, Qt.rgba(0, 0, 0, 1), 0.06))
    baseDeep = parsed.dark_background || (dark ? mix(baseBg, Qt.rgba(0, 0, 0, 1), 0.25) : mix(baseBg, Qt.rgba(1, 1, 1, 1), 0.25))
    baseOutline = parsed.selection || mix(baseBg, baseFg, 0.16)
    baseTextBright = parsed.bright_foreground || (dark ? mix(baseFg, Qt.rgba(1, 1, 1, 1), 0.35) : mix(baseFg, Qt.rgba(0, 0, 0, 1), 0.25))
    baseTextDim = parsed.dark_foreground || mix(baseFg, baseBg, 0.42)
    baseMuted = parsed.muted || parsed.color8 || mix(baseFg, baseBg, 0.45)
    baseAlert = parsed.red || parsed.color1 || Commons.Color.urgent
    baseWarn = parsed.orange || parsed.yellow || parsed.color3 || Commons.Color.warning
    baseYellow = parsed.yellow || parsed.color3 || Commons.Color.warning
    baseGreen = parsed.green || parsed.color2 || "#34d399"
    baseCyan = parsed.cyan || parsed.color6 || "#67e8f9"
    baseBlue = parsed.blue || parsed.color4 || "#818cf8"
    baseMagenta = parsed.magenta || parsed.color5 || "#c084fc"
  }

  property FileView themeFile: FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme/colors.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.loadColors(text())
    onFileChanged: reload()
  }

  property Timer reloadTimer: Timer { interval: 150; onTriggered: root.themeFile.reload() }
  property Connections themeConn: Connections {
    target: Commons.Color
    function onAccentChanged() { root.reloadTimer.restart() }
    function onBackgroundChanged() { root.reloadTimer.restart() }
    function onForegroundChanged() { root.reloadTimer.restart() }
  }
}
