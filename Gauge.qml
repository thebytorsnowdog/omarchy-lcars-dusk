import QtQuick
import qs.Commons

// A segmented bar with round ends. `fraction` 0 to 1.
Item {
  id: root
  property var ui
  property real fraction: 0
  property color color
  property int segments: Math.max(10, Math.floor(width / ui.px(13)))
  property real gap: Math.max(2, ui.px(2))

  readonly property real step: (width + gap) / segments
  // Anything above nothing lights a segment; only full lights the last.
  readonly property int lit: fraction <= 0 ? 0 : fraction >= 1 ? segments
    : Math.max(1, Math.min(segments - 1, Math.round(fraction * segments)))

  Repeater {
    model: root.segments
    Rectangle {
      required property int index
      readonly property real from: Math.round(index * root.step)
      x: from
      width: Math.round((index + 1) * root.step) - root.gap - from
      height: root.height
      topLeftRadius: index === 0 ? height / 2 : 0
      bottomLeftRadius: topLeftRadius
      topRightRadius: index === root.segments - 1 ? height / 2 : 0
      bottomRightRadius: topRightRadius
      color: index < root.lit ? root.color : root.ui.c("selection")
      Behavior on color { ColorAnimation { duration: Style.duration(180) } }
    }
  }
}
