import QtQuick

// The rest of a horizontal bar after an elbow: a segment, a heading sitting in
// a gap, and a closing segment (round when the bar ends there).
Item {
  id: root
  property var ui
  property string heading: ""
  property string prose: ""
  property color color
  property color endColor
  property real endWidth: ui.px(22)
  property bool roundEnd: false
  // The upper bar's headings sit at its right, the lower bar's at its left, so
  // that they never stack.
  property bool headingFirst: false

  readonly property real gap: ui.px(5)
  readonly property bool titled: heading !== "" && width > ui.px(120)
  readonly property real textGap: ui.px(9)
  readonly property real room: width - endWidth - gap * 2 - textGap * 2 - ui.px(24)
  readonly property real headW: titled ? Math.min(room, Math.ceil(head.implicitWidth)) : 0
  readonly property real proseRoom: room - headW - textGap
  readonly property real proseW: titled && prose !== "" && proseRoom > ui.px(60) ? Math.min(proseRoom, Math.ceil(sub.implicitWidth)) : 0
  readonly property real textW: titled ? headW + (proseW > 0 ? proseW + textGap : 0) + textGap * 2 : 0

  Rectangle {
    id: lead
    height: parent.height
    x: root.headingFirst && root.titled ? root.textW - root.gap : 0
    width: root.width - root.endWidth - (root.titled ? root.textW : root.gap)
    color: root.color
  }
  Label {
    id: head
    ui: root.ui
    // Capitals as tall as the bar.
    font.pixelSize: Math.round(root.height / 0.86)
    text: root.heading
    fontSizeMode: Text.HorizontalFit
    minimumPixelSize: Math.round(font.pixelSize * 0.75)
    visible: root.titled
    x: (root.headingFirst ? -root.gap : lead.width) + root.textGap
    width: root.headW
    height: root.height
    color: root.ui.c("light_foreground")
  }
  Prose {
    id: sub
    ui: root.ui
    size: 15
    text: root.prose
    visible: root.proseW > 0
    x: head.x + head.width + root.textGap
    width: root.proseW
    height: root.height
  }
  Rectangle {
    anchors.right: parent.right
    height: parent.height
    width: root.endWidth
    color: root.endColor
    topRightRadius: root.roundEnd ? height / 2 : 0
    bottomRightRadius: topRightRadius
  }
}
