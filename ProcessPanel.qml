import QtQuick

// The busiest processes by name.
Item {
  id: root
  property var ui
  readonly property var processes: ui.processes
  readonly property int cols: width >= ui.px(620) ? 2 : 1
  readonly property real rowMin: ui.px(21)
  readonly property int shown: Math.min(processes.length, Math.floor((height + 1) / rowMin) * cols)
  readonly property int rows: Math.max(1, Math.ceil(shown / cols))
  readonly property real rowH: Math.min(ui.px(30), Math.floor(height / rows))
  readonly property real colGap: ui.px(28)
  readonly property real cell: Math.floor((width - (cols - 1) * colGap) / cols)

  Repeater {
    model: root.shown
    Item {
      id: row
      required property int index
      readonly property var process: root.ui.at(root.processes, index)
      x: Math.floor(index / root.rows) * (root.cell + root.colGap)
      y: (index % root.rows) * root.rowH
      width: root.cell; height: root.rowH
      Prose {
        ui: root.ui; size: 15
        text: row.process ? row.process.name : ""
        width: cpu.x - root.ui.px(9); height: parent.height
      }
      Label {
        id: cpu
        ui: root.ui; size: 15
        text: row.process ? Math.round(row.process.cpu_pct) + "%" : ""
        horizontalAlignment: Text.AlignRight
        width: root.ui.px(42); x: mem.x - root.ui.px(9) - width; height: parent.height
      }
      Label {
        id: mem
        ui: root.ui; size: 15
        text: row.process ? root.ui.bytes(row.process.rss, 1024) : ""
        color: root.ui.c("dark_foreground")
        horizontalAlignment: Text.AlignRight
        width: root.ui.px(88); x: parent.width - width; height: parent.height
      }
    }
  }
}
