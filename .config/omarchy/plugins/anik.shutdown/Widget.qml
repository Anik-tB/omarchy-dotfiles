import QtQuick
import qs.Commons
import qs.Ui
import "../anik.bar"

// Direct shutdown button at the top right of the bar, separated by a divider.
// Left click immediately triggers `omarchy-system shutdown`.
BarWidget {
  id: root
  moduleName: "anik.shutdown"

  AnikPalette { id: themePalette }
  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    foreground: themePalette.barText
    active: button.tooltipHovered
    activeColor: themePalette.barRose
    text: "󰐥"
    tooltipText: strings.t("tooltip")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton && root.bar) {
        root.bar.run("omarchy-system shutdown")
      }
    }
  }
}
