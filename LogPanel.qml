import QtQuick

// Recently finished threads.
Item {
  id: root
  property var ui
  readonly property var recent: ui.recent
  readonly property bool wide: width >= ui.px(620)
  readonly property real rowMin: ui.px(wide ? 26 : 38)
  readonly property int shown: Math.min(recent.length, Math.max(0, Math.floor((height + 1) / rowMin)))
  readonly property real rowH: shown > 0 ? Math.min(ui.px(wide ? 40 : 50), Math.floor(height / shown)) : 0
  readonly property real agoW: ui.px(32)
  readonly property real gap: ui.px(10)
  readonly property real durW: ui.px(56)

  Repeater {
    model: root.shown
    HitRow {
      id: row
      required property int index
      readonly property var run: root.ui.at(root.recent, index)
      readonly property string providerLabel: run && run.provider ? String(run.provider).toUpperCase() : ""
      readonly property string status: run ? String(run.status || "") : ""
      readonly property bool odd: status !== "" && status !== "completed"
      readonly property color markColor: root.ui.c(status === "interrupted" || status === "cancelled" ? "yellow" : "red")
      ui: root.ui
      accessibleName: run ? "Open finished thread " + title.text : ""
      accessibleDescription: run ? root.ui.join([context.text, root.ui.outcome(status),
        duration.text ? "Duration " + duration.text : "", ago.text ? "Finished " + ago.text + " ago" : ""]) : ""
      y: index * root.rowH
      width: root.width
      height: root.rowH
      onClicked: if (run) root.ui.openThread(String(run.id))

      Label {
        id: ago
        ui: root.ui
        size: 16
        text: row.run ? root.ui.shortSpan(root.ui.now - row.run.completed_ms) : ""
        color: root.ui.providerColor(row.run ? row.run.provider : "")
        width: root.agoW; height: title.height; y: title.y
      }
      Prose {
        id: title
        ui: root.ui
        size: 16
        text: row.run ? row.run.title || "Untitled thread" : ""
        font.weight: Font.Medium
        x: root.agoW + root.gap
        y: root.wide ? 0 : Math.round((parent.height - root.ui.px(38)) / 2)
        width: root.wide ? Math.round((duration.x - x) * 0.6) : duration.x - x - root.gap
        height: root.wide ? parent.height : root.ui.px(21)
      }
      Label {
        id: duration
        ui: root.ui
        size: 15.5
        text: row.run ? root.ui.span(row.run.duration_s * 1000) : ""
        color: root.ui.c("dark_foreground")
        horizontalAlignment: Text.AlignRight
        x: root.width - width; y: title.y
        width: root.durW; height: title.height
      }
      Label {
        id: mark
        ui: root.ui
        size: 13
        visible: row.odd
        text: row.odd ? row.status.toUpperCase() : ""
        color: row.markColor
        x: root.wide ? title.x + title.width + root.gap : title.x
        y: root.wide ? 0 : title.y + title.height
        width: row.odd ? Math.min(Math.ceil(implicitWidth), root.ui.px(96)) : 0
        height: root.wide ? parent.height : root.ui.px(17)
      }
      Prose {
        id: context
        ui: root.ui
        size: 13.5
        text: row.run ? root.ui.join([row.providerLabel, row.run.project]) : ""
        color: root.ui.c("dark_foreground")
        x: mark.x + (row.odd ? mark.width + root.ui.px(8) : 0); y: mark.y
        width: (root.wide ? duration.x - root.gap : root.width) - x
        height: mark.height
      }
    }
  }
  Prose {
    ui: root.ui
    visible: root.recent.length === 0 && !!root.ui.snapshot
    size: 18
    text: root.ui.t3 ? "Nothing finished yet" : "No thread history"
    color: root.ui.c("dark_foreground")
    width: root.width; height: root.ui.px(28)
  }
}
