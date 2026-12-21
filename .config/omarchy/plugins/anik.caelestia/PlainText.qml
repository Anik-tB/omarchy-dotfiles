import QtQuick

// Safe plain-text element: never interprets untrusted strings as rich markup.
Text {
  textFormat: Text.PlainText
  renderType: Text.QtRendering
}
