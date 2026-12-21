import QtQuick
import QtQuick.Layouts
import Quickshell

// Floating System Tray context-menu drawer using QsMenuOpener recursively.
// Never calls QsMenuEntry.display() because omarchy-shell runs without QApplication.
Item {
  id: root

  required property CaelestiaPalette pal
  required property bool drawerOpen
  property var trayItem: null

  signal requestClose()

  property var submenuStack: []
  readonly property int submenuDepth: submenuStack.length
  readonly property string currentTitle: submenuDepth > 0
    ? submenuStack[submenuDepth - 1].title
    : (trayItem ? String(trayItem.title || trayItem.id || "Menu") : "Menu")
  readonly property var currentChildren: submenuDepth > 0
    ? submenuStack[submenuDepth - 1].opener.children
    : rootOpener.children

  property bool settling: false
  Timer { id: settleTimer; interval: 220; onTriggered: root.settling = false }
  Component { id: subOpenerComp; QsMenuOpener {} }

  QsMenuOpener {
    id: rootOpener
    menu: root.trayItem ? root.trayItem.menu : null
  }

  function resetMenu() {
    settling = false
    settleTimer.stop()
    var stack = submenuStack
    submenuStack = []
    for (var i = stack.length - 1; i >= 0; i--) {
      if (stack[i] && stack[i].opener) stack[i].opener.destroy()
    }
    menuFlick.contentY = 0
  }

  function enterSubmenu(entry, title) {
    if (!entry) return
    var opener = subOpenerComp.createObject(root, { menu: entry })
    if (!opener) return
    var next = submenuStack.slice()
    next.push({ opener: opener, title: String(title || "Submenu") })
    submenuStack = next
    menuFlick.contentY = 0
    settling = true
    settleTimer.restart()
  }

  function leaveSubmenu() {
    if (submenuStack.length === 0) return
    var next = submenuStack.slice()
    var top = next.pop()
    submenuStack = next
    if (top && top.opener) top.opener.destroy()
    menuFlick.contentY = 0
    settling = true
    settleTimer.restart()
  }

  onTrayItemChanged: resetMenu()
  onDrawerOpenChanged: if (!drawerOpen) resetMenu()
  Component.onDestruction: resetMenu()

  readonly property real targetWidth: 260
  readonly property real maxListHeight: 340
  readonly property real targetHeight: Math.min(maxListHeight + 52, Math.max(108, headerRow.implicitHeight + menuCol.implicitHeight + 36))
  implicitWidth: targetWidth
  implicitHeight: targetHeight

  ColumnLayout {
    anchors.fill: parent
    anchors.margins: 12
    spacing: 8

    // Header (shows app title, or Back button when inside a submenu)
    RowLayout {
      id: headerRow
      Layout.fillWidth: true
      spacing: 8

      Rectangle {
        visible: root.submenuDepth > 0
        Layout.preferredWidth: 24
        Layout.preferredHeight: 24
        radius: 12
        color: backMa.containsMouse ? root.pal.surfaceHover : root.pal.surfaceCard
        PlainText {
          anchors.centerIn: parent
          text: "󰁍"
          color: root.pal.textBright
          font.family: root.pal.iconFont
          font.pixelSize: 13
        }
        MouseArea {
          id: backMa
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: if (!root.settling) root.leaveSubmenu()
        }
      }

      PlainText {
        Layout.fillWidth: true
        text: root.currentTitle
        color: root.pal.textBright
        font.family: root.pal.fontFamily
        font.pixelSize: 13
        font.weight: Font.DemiBold
        elide: Text.ElideRight
      }

      Rectangle {
        Layout.preferredWidth: 24
        Layout.preferredHeight: 24
        radius: 12
        color: clsMa.containsMouse ? root.pal.surfaceHover : "transparent"
        PlainText {
          anchors.centerIn: parent
          text: "󰅖"
          color: root.pal.textDim
          font.family: root.pal.iconFont
          font.pixelSize: 12
        }
        MouseArea {
          id: clsMa
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.requestClose()
        }
      }
    }

    Flickable {
      id: menuFlick
      Layout.fillWidth: true
      Layout.fillHeight: true
      contentWidth: width
      contentHeight: menuCol.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      Column {
        id: menuCol
        width: menuFlick.width
        spacing: 2

        PlainText {
          visible: !root.currentChildren || root.currentChildren.length === 0
          width: parent.width
          topPadding: 14
          bottomPadding: 14
          horizontalAlignment: Text.AlignHCenter
          text: "No menu actions"
          color: root.pal.textDim
          font.family: root.pal.fontFamily
          font.pixelSize: 11
        }

        Repeater {
          model: root.currentChildren
          delegate: Item {
            id: mRow
            required property var modelData
            required property int index

            readonly property string rowText: String(modelData.text || "")
            readonly property string activeTitle: root.trayItem ? String(root.trayItem.title || root.trayItem.id || "") : ""
            readonly property bool atRoot: root.submenuDepth === 0
            readonly property bool dupTitle: atRoot && index === 0 && modelData.hasChildren && rowText.toLowerCase() === activeTitle.toLowerCase()
            readonly property bool leadSep: atRoot && modelData.isSeparator && index <= 1
            readonly property bool hidden: dupTitle || leadSep

            visible: !hidden
            width: menuCol.width
            height: hidden ? 0 : (modelData.isSeparator ? 9 : 30)
            opacity: modelData.enabled ? 1.0 : 0.45

            Rectangle {
              visible: mRow.modelData.isSeparator
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: 8
              anchors.rightMargin: 8
              anchors.verticalCenter: parent.verticalCenter
              height: 1
              color: root.pal.line
            }

            Rectangle {
              visible: !mRow.modelData.isSeparator
              anchors.fill: parent
              radius: 9
              color: rowMa.containsMouse && mRow.modelData.enabled ? root.pal.surfaceHover : "transparent"
            }

            RowLayout {
              visible: !mRow.modelData.isSeparator
              anchors.fill: parent
              anchors.leftMargin: 9
              anchors.rightMargin: 9
              spacing: 7

              PlainText {
                visible: mRow.modelData.buttonType !== QsMenuButtonType.None
                Layout.preferredWidth: 14
                text: mRow.modelData.checkState === Qt.Checked ? "󰄬" : ""
                color: root.pal.accentHi
                font.family: root.pal.iconFont
                font.pixelSize: 12
              }

              Image {
                visible: String(mRow.modelData.icon || "") !== ""
                Layout.preferredWidth: 15
                Layout.preferredHeight: 15
                fillMode: Image.PreserveAspectFit
                source: mRow.modelData.icon || ""
              }

              PlainText {
                Layout.fillWidth: true
                text: mRow.rowText
                color: root.pal.text
                font.family: root.pal.fontFamily
                font.pixelSize: 12
                elide: Text.ElideRight
              }

              PlainText {
                visible: mRow.modelData.hasChildren
                text: "󰅂"
                color: root.pal.textDim
                font.family: root.pal.iconFont
                font.pixelSize: 13
              }
            }

            MouseArea {
              id: rowMa
              anchors.fill: parent
              hoverEnabled: true
              enabled: !mRow.hidden && !mRow.modelData.isSeparator && mRow.modelData.enabled
              cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: {
                if (root.settling) return
                if (mRow.modelData.hasChildren) {
                  root.enterSubmenu(mRow.modelData, mRow.rowText)
                } else {
                  mRow.modelData.triggered()
                  root.requestClose()
                }
              }
            }
          }
        }
      }
    }
  }
}
