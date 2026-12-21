import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// Live theme-driven palette (defaults = Obsidian Moss, Sage Cream & Smoked Mineral Ash).
QtObject {
  id: root

  // Base colors read directly from colors.toml
  property color baseBg: "#040704"
  property color baseFg: "#d3d7b5"
  property color baseSurface: "#1d201d"
  property color baseDeep: "#020402"
  property color baseOutline: "#1d201d"
  property color baseAccent: "#9ea49b"
  property color baseTextBright: "#dee1c8"
  property color baseTextDim: "#585d58"
  property color baseMuted: "#585d58"
  property color baseAlert: "#ee585d"
  property color baseWarn: "#ee585d"
  property color baseYellow: "#d3dd2c"
  property color baseGreen: "#747f11"
  property color baseBrightGreen: "#8fa20a"
  property color baseCyan: "#7d7a56"
  property color baseBrightCyan: "#89974a"
  property color baseBlue: "#9ea49b"
  property color baseBrightBlue: "#b8beb5"
  property color baseMagenta: "#82887f"
  property color baseBrightMagenta: "#cdd2ca"
  property color baseBrightYellow: "#d9ec04"

  // Live shell.toml roles
  readonly property color _popupBgRaw: Commons.Color.popups.background
  readonly property color popupBg: Qt.rgba(_popupBgRaw.r, _popupBgRaw.g, _popupBgRaw.b, 1.0)
  readonly property color _popupTextRaw: Commons.Color.popups.text
  readonly property color popupText: Qt.rgba(_popupTextRaw.r, _popupTextRaw.g, _popupTextRaw.b, 1.0)
  readonly property color _popupBorderRaw: Commons.Color.popups.border
  readonly property color popupBorder: Qt.rgba(_popupBorderRaw.r, _popupBorderRaw.g, _popupBorderRaw.b, 1.0)

  readonly property color barText: Commons.Color.bar.text
  readonly property color barActive: Commons.Color.bar.active
  readonly property bool isDark: luma(popupBg) < 0.45

  // Keep filled accent orbs/buttons smoked enough for crisp #ffffff glyphs while keeping bright silver-ash accents
  readonly property color accent: (isDark && luma(barActive) > 0.34) ? mix(barActive, popupBg, 0.34) : barActive
  readonly property color accentDeep: mix(accent, popupBg, 0.36)
  readonly property color accentBright: mix(barActive, textBright, 0.48)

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

  // High-contrast frost typography anchored for pure white & dark backgrounds
  readonly property color textBright: isDark ? mix(baseTextBright, Qt.rgba(1, 1, 1, 1), 0.55) : mix(baseTextBright, Qt.rgba(0.04, 0.05, 0.04, 1), 0.35)
  readonly property color text: isDark ? mix(popupText, Qt.rgba(1, 1, 1, 1), 0.34) : mix(popupText, Qt.rgba(0.05, 0.06, 0.05, 1), 0.22)
  readonly property color textDim: isDark ? mix(baseFg, Qt.rgba(1, 1, 1, 1), 0.16) : mix(popupText, popupBg, 0.28)
  readonly property color textMuted: isDark ? mix(mix(baseMuted, baseFg, 0.45), textBright, 0.18) : mix(popupText, popupBg, 0.42)

  // Semantic roles derived dynamically from palette colors
  readonly property color alert: isDark ? mix(baseAlert, textBright, 0.20) : mix(baseAlert, baseDeep, 0.22)
  readonly property color warn: isDark ? mix(baseWarn, textBright, 0.22) : mix(baseWarn, baseDeep, 0.24)
  readonly property color yellow: isDark ? mix(baseBrightYellow, textBright, 0.22) : mix(baseYellow, baseDeep, 0.24)
  readonly property color green: isDark ? mix(baseBrightGreen, textBright, 0.26) : mix(baseGreen, baseDeep, 0.24)
  readonly property color cyan: isDark ? mix(baseBrightCyan, textBright, 0.28) : mix(baseCyan, baseDeep, 0.22)
  readonly property color blue: isDark ? mix(baseBrightBlue, textBright, 0.20) : mix(baseBlue, baseDeep, 0.18)
  readonly property color magenta: isDark ? mix(baseBrightMagenta, textBright, 0.20) : mix(baseMagenta, baseDeep, 0.18)
  readonly property color urgent: alert
  readonly property color warning: yellow
  readonly property color muted: textMuted
  readonly property color ok: green

  // Translucent smoky charcoal-ash glass surfaces
  readonly property color frame: isDark ? alpha(mix(popupBg, baseDeep, 0.20), 0.56) : alpha(mix(popupBg, Qt.rgba(1, 1, 1, 1), 0.28), 0.72)
  readonly property color surface: popupBg
  readonly property color surfaceCard: isDark ? alpha(mix(popupBg, baseFg, 0.12), 0.48) : alpha(mix(popupBg, Qt.rgba(1, 1, 1, 1), 0.42), 0.64)
  readonly property color surfaceHigh: isDark ? alpha(mix(popupBg, baseFg, 0.19), 0.56) : alpha(mix(popupBg, Qt.rgba(1, 1, 1, 1), 0.54), 0.74)
  readonly property color surfaceHover: isDark ? alpha(mix(popupBg, baseFg, 0.27), 0.64) : alpha(mix(popupBg, Qt.rgba(1, 1, 1, 1), 0.66), 0.84)
  readonly property color surfaceInset: isDark ? alpha(mix(popupBg, baseDeep, 0.35), 0.50) : alpha(mix(popupBg, Qt.rgba(0, 0, 0, 1), 0.07), 0.54)

  // Smoked pewter-ash active tiles & glowing orbs (crisp white glyphs on light & dark)
  readonly property color activeTile: isDark ? alpha(mix(barActive, popupBg, 0.46), 0.70) : alpha(mix(barActive, Qt.rgba(1, 1, 1, 1), 0.14), 0.86)
  readonly property color activeTileHover: isDark ? alpha(mix(barActive, popupBg, 0.34), 0.78) : alpha(barActive, 0.92)
  readonly property color activeOrb: isDark ? mix(barActive, popupBg, 0.40) : barActive
  readonly property color orbGlyph: "#ffffff"

  // Fresnel optical bevel rims tinted with theme cream & mineral ash
  readonly property color rimTop: isDark ? alpha(mix(baseTextBright, Qt.rgba(1, 1, 1, 1), 0.55), 0.32) : alpha(Qt.rgba(1, 1, 1, 1), 0.84)
  readonly property color rimMid: isDark ? alpha(baseFg, 0.18) : alpha(Qt.rgba(0, 0, 0, 1), 0.10)
  readonly property color rimBot: isDark ? alpha(mix(baseFg, barActive, 0.22), 0.16) : alpha(Qt.rgba(0, 0, 0, 1), 0.14)
  readonly property color activeRimTop: isDark ? alpha(mix(barActive, Qt.rgba(1, 1, 1, 1), 0.58), 0.64) : alpha(barActive, 0.65)
  readonly property color activeRimBot: isDark ? alpha(mix(barActive, baseTextBright, 0.25), 0.32) : alpha(barActive, 0.28)
  readonly property color tileRim: rimTop

  // Liquid-glass outer shell & top bar tokens
  readonly property color glassShell: alpha(mix(popupBg, baseFg, 0.08), isDark ? 0.58 : 0.72)
  readonly property color barGlass: alpha(mix(popupBg, baseFg, 0.14), isDark ? 0.42 : 0.64)
  readonly property color barRim: alpha(baseTextBright, isDark ? 0.22 : 0.36)
  readonly property color glassBorder: isDark ? alpha(mix(baseTextBright, barActive, 0.22), 0.32) : alpha(mix(popupBorder, Qt.rgba(0, 0, 0, 1), 0.15), 0.38)
  readonly property color glassBorderBot: isDark ? alpha(mix(baseFg, barActive, 0.28), 0.28) : alpha(mix(popupBorder, Qt.rgba(0, 0, 0, 1), 0.20), 0.34)
  readonly property color glassInnerRim: isDark ? alpha(mix(baseTextBright, Qt.rgba(1, 1, 1, 1), 0.50), 0.28) : alpha(Qt.rgba(1, 1, 1, 1), 0.76)
  readonly property color glassSheen: isDark ? alpha(mix(baseTextBright, Qt.rgba(1, 1, 1, 1), 0.65), 0.44) : alpha(Qt.rgba(1, 1, 1, 1), 0.90)
  readonly property color glassSheenTop: isDark ? alpha(baseTextBright, 0.14) : alpha(Qt.rgba(1, 1, 1, 1), 0.38)
  readonly property color glassSheenMid: isDark ? alpha(baseTextBright, 0.04) : alpha(Qt.rgba(1, 1, 1, 1), 0.10)
  readonly property color cardSheen: rimTop

  readonly property color accentHi: isDark ? mix(barActive, textBright, 0.42) : mix(barActive, baseDeep, 0.18)
  readonly property color accentSoft: activeTile
  readonly property color accentStrong: activeTileHover
  readonly property color accentBorder: alpha(barActive, isDark ? 0.54 : 0.42)
  readonly property color onAccent: luma(barActive) > 0.68 ? baseBg : Qt.rgba(1, 1, 1, 1)
  readonly property color accent2: cyan

  // Cohesive Obsidian-Moss + Mineral Silver-Ash + Sage-Cream bar readouts
  readonly property color barCpu: mix(baseBrightMagenta, textBright, 0.22)
  readonly property color barTemp: mix(baseBrightCyan, textBright, 0.26)
  readonly property color barRam: mix(baseBrightGreen, textBright, 0.28)
  readonly property color barClock: textBright
  readonly property color barBattery: mix(baseBrightGreen, textBright, 0.24)
  readonly property color barWarm: mix(baseYellow, textBright, 0.22)
  readonly property color barLink: barText
  readonly property color barMuted: mix(baseMuted, baseFg, 0.34)
  readonly property color barHairline: alpha(barText, 0.32)
  readonly property color barFaint: alpha(barMuted, 0.58)

  readonly property color line: isDark ? alpha(baseFg, 0.12) : alpha(Qt.rgba(0, 0, 0, 1), 0.09)
  readonly property color lineStrong: alpha(barActive, isDark ? 0.46 : 0.35)

  readonly property string fontFamily: "Adwaita Sans"
  readonly property string iconFont: "CaskaydiaMono Nerd Font"
  property bool _hasJbAlias: false
  readonly property string monoFont: _hasJbAlias ? "AnikJetBrainsMono" : "JetBrainsMono Nerd Font"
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
    baseSurface = parsed.lighter_background || parsed.selection || (dark ? mix(baseBg, baseFg, 0.08) : mix(baseBg, Qt.rgba(0, 0, 0, 1), 0.06))
    baseDeep = parsed.dark_background || (dark ? mix(baseBg, Qt.rgba(0, 0, 0, 1), 0.25) : mix(baseBg, Qt.rgba(1, 1, 1, 1), 0.25))
    baseOutline = parsed.selection || mix(baseBg, baseFg, 0.16)
    baseTextBright = parsed.bright_foreground || (dark ? mix(baseFg, Qt.rgba(1, 1, 1, 1), 0.35) : mix(baseFg, Qt.rgba(0, 0, 0, 1), 0.25))
    baseTextDim = parsed.dark_foreground || mix(baseFg, baseBg, 0.42)
    baseMuted = parsed.muted || parsed.color8 || mix(baseFg, baseBg, 0.45)
    baseAlert = parsed.red || parsed.color1 || Commons.Color.urgent
    baseWarn = parsed.orange || parsed.red || parsed.color1 || Commons.Color.warning
    baseYellow = parsed.yellow || parsed.color3 || Commons.Color.warning
    baseBrightYellow = parsed.bright_yellow || baseYellow
    baseGreen = parsed.green || parsed.color2 || "#747f11"
    baseBrightGreen = parsed.bright_green || baseGreen
    baseCyan = parsed.cyan || parsed.color6 || "#7d7a56"
    baseBrightCyan = parsed.bright_cyan || baseCyan
    baseBlue = parsed.blue || parsed.color4 || "#9ea49b"
    baseBrightBlue = parsed.bright_blue || baseBlue
    baseMagenta = parsed.magenta || parsed.color5 || "#82887f"
    baseBrightMagenta = parsed.bright_magenta || baseMagenta
  }

  property FileView themeFile: FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme/colors.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.loadColors(text())
    onFileChanged: reload()
  }

  property FileView fontAliasFile: FileView {
    path: Quickshell.env("HOME") + "/.config/fontconfig/fonts.conf"
    watchChanges: true
    printErrors: false
    onLoaded: root._hasJbAlias = String(text() || "").indexOf("AnikJetBrainsMono") >= 0
    onFileChanged: reload()
  }

  Component.onCompleted: {
    themeFile.reload()
    fontAliasFile.reload()
  }
}
