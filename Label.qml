import QtQuick

// Antonio, for labels, headings and figures. Its capitals sit low in the line
// box, so a little bottom padding centres them optically.
Text {
  property var ui
  property real size: 14

  textFormat: Text.PlainText
  font.family: ui.displayFont
  font.pixelSize: ui.fs(size)
  font.weight: Font.Medium
  color: ui.c("foreground")
  elide: Text.ElideRight
  maximumLineCount: 1
  verticalAlignment: Text.AlignVCenter
  bottomPadding: Math.round(font.pixelSize * 0.156)
}
