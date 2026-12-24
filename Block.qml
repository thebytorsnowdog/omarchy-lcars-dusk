import QtQuick
import qs.Commons

// One sidebar block: it names the section beside it and carries its key figure.
// Large blocks are `lit`: a dark tint of their colour with the lettering in the
// full colour, so a wall of sidebar does not glare in a dark room.
Rectangle {
  id: root
  property var ui
  property string name: ""
  property string figure: ""
  property real figureSize: 52
  property real nameSize: 17
  property string hue: ""
  readonly property bool lit: hue !== ""
  readonly property color ink: lit ? ui.c(hue) : ui.c("background")

  color: lit ? ui.mix(hue, 0.16) : "transparent"

  Behavior on color { ColorAnimation { duration: Style.duration(180) } }

  readonly property real pad: ui.px(10)
  // The figure shrinks with a short block, and goes when it would be small.
  readonly property real figureRoom: (height - nameText.height - pad * 1.2) / 1.12
  readonly property bool roomy: figureRoom >= ui.fs(20)

  Label {
    id: nameText
    ui: root.ui
    size: root.nameSize
    text: root.name
    color: root.ink
    font.weight: Font.DemiBold
    horizontalAlignment: Text.AlignRight
    height: Math.round(font.pixelSize * 1.2)
    anchors { left: parent.left; right: parent.right; bottom: parent.bottom
      leftMargin: root.pad * 0.6; rightMargin: root.pad
      bottomMargin: root.height < nameText.height + root.pad * 1.4 ? Math.round((root.height - nameText.height) / 2) : root.pad * 0.7 }
  }
  Label {
    id: figureText
    ui: root.ui
    font.pixelSize: Math.max(11, Math.min(root.ui.fs(root.figureSize), Math.floor(root.figureRoom)))
    text: root.figure
    visible: root.roomy && text !== ""
    color: root.ink
    font.weight: Font.DemiBold
    fontSizeMode: Text.HorizontalFit
    minimumPixelSize: Math.min(font.pixelSize, root.ui.fs(18))
    horizontalAlignment: Text.AlignRight
    verticalAlignment: Text.AlignBottom
    bottomPadding: 0
    height: Math.round(font.pixelSize * 1.12)
    anchors { left: parent.left; right: parent.right; bottom: nameText.top
      leftMargin: root.pad * 0.6; rightMargin: root.pad }
  }
}
