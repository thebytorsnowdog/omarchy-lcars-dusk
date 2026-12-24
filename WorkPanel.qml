import QtQuick

// Threads at work, as many whole rows as fit, then one line for the rest.
Item {
  id: root
  property var ui
  readonly property var threads: ui.active
  readonly property int count: threads.length

  readonly property real rowMin: ui.px(75)
  readonly property real moreH: ui.px(26)
  readonly property bool all: count * rowMin <= height
  readonly property int shown: all ? count : Math.max(1, Math.floor((height - moreH) / rowMin))
  readonly property real rowH: shown > 0 ? Math.min(ui.px(150), Math.floor((all ? height : height - moreH) / shown)) : 0
  readonly property real k: Math.max(1, Math.min(1.55, rowH / rowMin * 0.94, (width - ui.px(16)) / ui.px(690)))
  readonly property int noteLines: rowH >= ui.px(98) * k ? 2 : 1

  Repeater {
    model: root.shown
    ThreadRow {
      required property int index
      ui: root.ui
      thread: root.ui.at(root.threads, index)
      k: root.k
      noteLines: root.noteLines
      y: index * root.rowH
      width: root.width
      height: root.rowH - root.ui.px(4)
      onClicked: if (thread) root.ui.openThread(String(thread.id))
    }
  }
  Label {
    ui: root.ui
    visible: !root.all
    size: 18
    text: "+" + (root.count - root.shown) + " MORE"
    color: root.ui.c("accent")
    y: root.height - height; width: root.width; height: root.moreH
  }

  // Nothing at work.
  readonly property var last: ui.t3 ? ui.at(ui.recent, 0) : null
  Prose {
    id: idle
    ui: root.ui
    visible: root.count === 0
    size: 30
    text: root.ui.t3 ? "No active threads" : root.ui.snapshot ? "T3 Code data not found" : "Waiting for the first reading"
    color: root.ui.c(root.ui.t3 ? "foreground" : "dark_foreground")
    y: -root.ui.px(4); width: root.width; height: root.ui.px(42)
  }
  HitRow {
    ui: root.ui
    visible: root.count === 0 && !!root.last
    accessibleName: root.last ? "Open last thread " + lastTitle.text : ""
    accessibleDescription: root.last ? root.ui.join([root.last.provider, lastMeta.text, lastPill.text]) : ""
    y: idle.y + idle.height + root.ui.px(10)
    width: root.width; height: root.ui.px(56)
    onClicked: if (root.last) root.ui.openThread(String(root.last.id))
    Pill {
      id: lastPill
      ui: root.ui
      y: root.ui.px(3); width: root.ui.px(96); height: root.ui.px(25)
      size: 14.5
      color: root.ui.providerColor(root.last ? root.last.provider : "")
      text: root.last ? root.ui.span(root.ui.now - root.last.completed_ms) + " AGO" : ""
    }
    Prose {
      id: lastTitle
      ui: root.ui
      size: 20
      text: root.last ? root.last.title || "Untitled thread" : ""
      font.weight: Font.Medium
      x: lastPill.width + root.ui.px(16); width: parent.width - x; height: root.ui.px(30)
    }
    Prose {
      id: lastMeta
      ui: root.ui
      size: 15
      text: root.last ? root.ui.join([root.last.project, root.ui.modelName(root.last.model), root.ui.outcome(root.last.status) + " after " + root.ui.span(root.last.duration_s * 1000).toLowerCase()]) : ""
      color: root.ui.c("dark_foreground")
      x: lastTitle.x; y: lastTitle.height; width: parent.width - x; height: root.ui.px(22)
    }
  }
}
