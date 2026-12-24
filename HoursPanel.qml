import QtQuick
import qs.Commons

// Runs asked for in each of the last 24 hours, the current hour at the right.
Item {
  id: root
  property var ui
  readonly property var hours: ui.t3 && ui.t3.hours ? ui.t3.hours : []
  readonly property int count: hours.length
  readonly property real most: Math.max(1, Math.max.apply(null, count ? hours : [1]))
  readonly property int thisHour: new Date(ui.now).getHours()
  readonly property real labelH: ui.px(18)
  readonly property real topH: ui.px(17)
  readonly property real chartH: height - labelH - topH
  readonly property real step: count ? width / count : 0
  readonly property int peak: count ? hours.indexOf(most) : -1

  Repeater {
    model: root.count
    Item {
      id: slot
      required property int index
      readonly property int runs: Number(root.ui.at(root.hours, index)) || 0
      readonly property bool current: index === root.count - 1
      readonly property int hour: (root.thisHour - (root.count - 1 - index) + 48) % 24
      readonly property bool labelled: current || (hour % 6 === 0 && index < root.count - 2)
      x: Math.round(index * root.step)
      width: Math.round((index + 1) * root.step) - x - Math.max(2, root.ui.px(3))
      height: root.height

      Rectangle {
        width: parent.width
        height: slot.runs > 0 ? Math.max(root.ui.px(4), Math.round(root.chartH * slot.runs / root.most)) : Math.max(2, root.ui.px(2))
        y: root.topH + root.chartH - height
        topLeftRadius: slot.runs > 0 ? Math.min(width / 2, root.ui.px(4)) : 0
        topRightRadius: topLeftRadius
        color: slot.runs === 0 ? root.ui.c("selection") : slot.current ? root.ui.c("accent") : root.ui.mix("cyan", 0.7)
        Behavior on height { NumberAnimation { duration: Style.duration(180) } }
      }
      // Only the busiest hour and the current one are worth a figure.
      Label {
        ui: root.ui
        visible: slot.runs > 0 && (slot.current || slot.index === root.peak)
        size: 13
        text: slot.runs
        color: root.ui.c(slot.current ? "accent" : "foreground")
        horizontalAlignment: Text.AlignHCenter
        width: root.ui.px(24); x: (parent.width - width) / 2
        height: root.topH
        y: root.chartH - Math.round(root.chartH * slot.runs / root.most)
      }
      Label {
        ui: root.ui
        visible: slot.labelled
        size: 12.5
        text: (slot.hour < 10 ? "0" : "") + slot.hour
        color: root.ui.c(slot.current ? "accent" : "dark_foreground")
        horizontalAlignment: slot.current ? Text.AlignRight : Text.AlignHCenter
        width: root.ui.px(24)
        x: slot.current ? parent.width - width : (parent.width - width) / 2
        height: root.labelH
        y: root.height - height
      }
    }
  }
}
