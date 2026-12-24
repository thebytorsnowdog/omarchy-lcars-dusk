import QtQuick

// IBM Plex Sans Condensed, for anything read as a sentence.
Text {
  property var ui
  property real size: 14

  textFormat: Text.PlainText
  font.family: ui.proseFont
  font.pixelSize: ui.fs(size)
  color: ui.c("foreground")
  elide: Text.ElideRight
  maximumLineCount: 1
  verticalAlignment: Text.AlignVCenter
}
