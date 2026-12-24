import QtQuick
import qs.Commons

// One thread at work: a pill with its time, the title, where and what, and the
// latest note. `k` scales the row when there is space to spare.
HitRow {
  id: root
  property var thread: null
  property real k: 1
  property int noteLines: 1

  readonly property bool waiting: !!thread && thread.waiting === true
  readonly property string state_: thread ? String(thread.status || "") : ""
  readonly property bool settling: !waiting && state_ !== "" && state_ !== "running"
  readonly property string elapsed: thread ? ui.span(ui.now - thread.started_ms) : ""
  readonly property real pillW: Math.round(ui.px(88) * k)
  readonly property real textX: pillW + ui.px(16)
  readonly property real lineH: Math.round(ui.px(20) * k)

  accessibleName: thread ? "Open thread " + title.text : ""
  accessibleDescription: thread ? ui.join([thread.provider, project.text,
    waiting ? "Needs you" : state_, elapsed, ui.threadMeta(thread), thread.note]) : ""

  Pill {
    id: pill
    ui: root.ui
    y: Math.round((title.height - height) / 2) + title.y
    width: root.pillW
    height: Math.round(root.ui.px(25) * root.k)
    size: 14.5 * root.k
    color: root.waiting ? root.ui.c("red") : root.ui.providerColor(root.thread ? root.thread.provider : "")
    text: root.waiting ? "NEEDS YOU" : root.settling ? root.state_.toUpperCase() : root.elapsed
  }
  // The pill is taken by the state, so the time goes under it.
  Label {
    ui: root.ui
    visible: root.waiting || root.settling
    size: 14 * root.k
    text: root.elapsed
    color: root.ui.c(root.waiting ? "red" : "dark_foreground")
    horizontalAlignment: Text.AlignHCenter
    y: meta.y; width: root.pillW; height: root.lineH
  }

  Prose {
    id: title
    ui: root.ui
    size: 22 * root.k
    text: root.thread ? root.thread.title || "Untitled thread" : ""
    font.weight: root.waiting ? Font.DemiBold : Font.Medium
    // A long title gives up a little size before it gives up words.
    fontSizeMode: Text.HorizontalFit
    minimumPixelSize: Math.round(font.pixelSize * 0.86)
    color: root.ui.c(root.waiting ? "bright_foreground" : "foreground")
    x: root.textX; y: root.ui.px(2)
    width: root.width - x
    height: Math.round(root.ui.px(29) * root.k)
  }
  Item {
    id: meta
    x: root.textX; y: title.y + title.height
    width: root.width - x
    height: root.lineH
    Prose {
      id: project
      ui: root.ui
      size: 14.5 * root.k
      text: root.thread ? root.thread.project || "" : ""
      color: root.ui.c("accent")
      width: Math.min(Math.ceil(implicitWidth), Math.round(parent.width * 0.42))
      height: parent.height
    }
    Prose {
      ui: root.ui
      size: 14.5 * root.k
      text: root.ui.threadMeta(root.thread)
      color: root.ui.c("dark_foreground")
      x: project.width > 0 ? project.width + root.ui.px(14) : 0
      width: parent.width - x
      height: parent.height
    }
  }
  Prose {
    ui: root.ui
    size: 14.5 * root.k
    text: root.thread ? root.thread.note || "" : ""
    visible: text !== ""
    color: root.ui.c(root.waiting ? "light_foreground" : "foreground")
    maximumLineCount: root.noteLines
    wrapMode: root.noteLines > 1 ? Text.Wrap : Text.NoWrap
    verticalAlignment: Text.AlignTop
    x: root.textX; y: meta.y + meta.height
    width: root.width - x
    height: root.lineH * root.noteLines
  }
}
