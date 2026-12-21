import QtQuick
import QtQuick.Layouts

// Caelestia-style session power strip with Astraeus hold-to-confirm safety
// for destructive actions (Reboot / Shutdown).
Item {
  id: root

  required property CaelestiaPalette pal
  signal runAction(string cmd)
  signal requestClose()

  implicitWidth: 224
  implicitHeight: 274

  ColumnLayout {
    anchors.fill: parent
    anchors.leftMargin: 14
    anchors.rightMargin: 14
    anchors.topMargin: 10
    anchors.bottomMargin: 14
    spacing: 8

    HoldButton {
      Layout.fillWidth: true
      Layout.fillHeight: true
      iconText: "󰌾"
      labelText: "Lock"
      baseColor: root.pal.surfaceCard
      hoverColor: root.pal.surfaceHover
      borderColor: root.pal.line
      dangerColor: root.pal.urgent
      textColor: root.pal.textBright
      subColor: root.pal.textDim
      fontFamily: root.pal.fontFamily
      iconFont: root.pal.iconFont
      onTriggered: {
        root.requestClose()
        root.runAction("omarchy system lock")
      }
    }

    HoldButton {
      Layout.fillWidth: true
      Layout.fillHeight: true
      iconText: "󰤄"
      labelText: "Sleep"
      baseColor: root.pal.surfaceCard
      hoverColor: root.pal.surfaceHover
      borderColor: root.pal.line
      dangerColor: root.pal.urgent
      textColor: root.pal.textBright
      subColor: root.pal.textDim
      fontFamily: root.pal.fontFamily
      iconFont: root.pal.iconFont
      onTriggered: {
        root.requestClose()
        root.runAction("systemctl suspend")
      }
    }

    HoldButton {
      Layout.fillWidth: true
      Layout.fillHeight: true
      iconText: "󰍃"
      labelText: "Logout"
      baseColor: root.pal.surfaceCard
      hoverColor: root.pal.surfaceHover
      borderColor: root.pal.line
      dangerColor: root.pal.warning
      textColor: root.pal.textBright
      subColor: root.pal.textDim
      fontFamily: root.pal.fontFamily
      iconFont: root.pal.iconFont
      requireHold: true
      onTriggered: {
        root.requestClose()
        root.runAction("omarchy system logout")
      }
    }

    HoldButton {
      Layout.fillWidth: true
      Layout.fillHeight: true
      iconText: "󰜉"
      labelText: "Reboot"
      baseColor: root.pal.surfaceCard
      hoverColor: root.pal.surfaceHover
      borderColor: root.pal.line
      dangerColor: root.pal.urgent
      textColor: root.pal.textBright
      subColor: root.pal.textDim
      fontFamily: root.pal.fontFamily
      iconFont: root.pal.iconFont
      requireHold: true
      onTriggered: {
        root.requestClose()
        root.runAction("omarchy system reboot")
      }
    }

    HoldButton {
      Layout.fillWidth: true
      Layout.fillHeight: true
      iconText: "󰐥"
      labelText: "Shut Down"
      baseColor: root.pal.surfaceCard
      hoverColor: root.pal.surfaceHover
      borderColor: root.pal.line
      dangerColor: root.pal.urgent
      textColor: root.pal.textBright
      subColor: root.pal.textDim
      fontFamily: root.pal.fontFamily
      iconFont: root.pal.iconFont
      requireHold: true
      onTriggered: {
        root.requestClose()
        root.runAction("omarchy system shutdown")
      }
    }
  }
}
