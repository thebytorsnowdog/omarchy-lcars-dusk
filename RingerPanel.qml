import QtQuick

// Ringer runs: active ones with a progress bar, the last one with its counts.
Item {
  id: root
  property var ui
  readonly property var runs: ui.ringerRuns
  readonly property real rowMin: ui.px(38)
  readonly property int shown: Math.min(runs.length, Math.max(1, Math.floor((height + 1) / rowMin)))
  // Active runs only, to agree with the figure in the sidebar.
  readonly property int hidden: Math.max(0, ui.ringerLive - shown)
  readonly property real rowH: shown > 0 ? Math.min(ui.px(50), Math.floor(height / shown)) : 0

  Repeater {
    model: root.shown
    HitRow {
      id: row
      required property int index
      readonly property var run: root.ui.at(root.runs, index)
      readonly property bool live: !!run && run.live
      readonly property bool hasFailed: !!run && run.fail > 0
      ui: root.ui
      accessibleName: run ? "Open Ringside for " + (run.name || "Ringer run") : ""
      accessibleDescription: run ? root.ui.join([live ? run.done + " of " + run.total + " done" : count.text, progress.text]) : ""
      y: index * root.rowH
      width: root.width
      height: root.rowH
      onClicked: root.ui.openRingside()

      Prose {
        ui: root.ui
        size: 16
        text: row.run ? row.run.name : ""
        font.weight: Font.Medium
        color: root.ui.c(row.live ? "foreground" : "dark_foreground")
        width: count.x - root.ui.px(10); height: root.ui.px(20)
      }
      Label {
        id: count
        ui: root.ui
        size: 16
        text: !row.run ? "" : row.live ? row.run.done + " / " + row.run.total : root.ui.span(root.ui.now - row.run.finished_ms) + " AGO"
        color: root.ui.c(row.live ? "light_foreground" : "dark_foreground")
        horizontalAlignment: Text.AlignRight
        width: root.ui.px(80); x: root.width - width; height: root.ui.px(20)
      }
      Gauge {
        id: gauge
        ui: root.ui
        visible: row.live
        width: Math.round(root.width * 0.46)
        height: root.ui.px(9)
        y: root.ui.px(24)
        segments: row.run ? Math.max(1, Math.min(24, row.run.total)) : 1
        fraction: row.run && row.run.total > 0 ? row.run.done / row.run.total : 0
        color: root.ui.c("blue")
      }
      Prose {
        id: progress
        ui: root.ui
        size: 13.5
        text: !row.run ? "" : root.ui.join([row.live ? row.run.running + " running" : "Last run", row.live ? "" : row.run.pass + " passed", row.run.fail + " failed",
          root.hidden > 0 && row.index === root.shown - 1 ? "+" + root.hidden + " more" : ""])
        color: root.ui.c(row.hasFailed ? "red" : "dark_foreground")
        x: row.live ? gauge.width + root.ui.px(12) : 0
        horizontalAlignment: row.live ? Text.AlignRight : Text.AlignLeft
        y: root.ui.px(19); width: root.width - x; height: root.ui.px(18)
      }
    }
  }
}
