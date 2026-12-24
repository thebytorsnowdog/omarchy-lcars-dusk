import QtQuick

// Coding-agent processes. Rows take two lines when there is height for it.
Item {
  id: root
  property var ui
  readonly property var agents: ui.agents
  readonly property int count: agents.length

  readonly property real headH: ui.px(18)
  readonly property real rowMin: ui.px(wide ? 26 : 38)
  readonly property real moreH: ui.px(22)
  readonly property real room: height - headH
  readonly property bool all: count * rowMin <= room
  readonly property int shown: all ? count : Math.max(1, Math.floor((room - moreH) / rowMin))
  readonly property real rowH: shown > 0 ? Math.min(ui.px(56), Math.floor((all ? room : room - moreH) / shown)) : 0
  readonly property bool tall: !wide || rowH >= ui.px(41)
  readonly property bool wide: width >= ui.px(620)

  readonly property real pillW: ui.px(tall ? 82 : 78)
  readonly property real gap: ui.px(10)
  readonly property real memW: ui.px(56)
  readonly property real cpuW: ui.px(42)
  readonly property real upW: ui.px(58)
  readonly property real memX: width - memW
  readonly property real cpuX: memX - gap * (wide ? 2 : 1) - cpuW
  readonly property real upX: cpuX - gap * (wide ? 2 : 1) - upW
  readonly property real textX: pillW + gap * 1.2
  readonly property real textW: upX - gap - textX

  component Head: Label {
    ui: root.ui
    visible: root.count > 0
    size: 12.5
    color: root.ui.c("dark_foreground")
    horizontalAlignment: Text.AlignRight
    verticalAlignment: Text.AlignTop
    height: root.headH
  }
  component Figure: Label {
    ui: root.ui
    size: root.tall ? 17 : 15.5
    horizontalAlignment: Text.AlignRight
    height: parent.height
  }
  Head { text: "UPTIME"; x: root.upX; width: root.upW }
  Head { text: "CPU"; x: root.cpuX; width: root.cpuW }
  Head { text: "MEMORY"; x: root.memX; width: root.memW }

  Repeater {
    model: root.shown
    HitRow {
      id: row
      required property int index
      readonly property var agent: root.ui.at(root.agents, index)
      readonly property string title: agent ? root.ui.threadTitle(agent.thread) : ""
      ui: root.ui
      accessibleName: agent ? "Focus " + (agent.provider || "agent") + " process " + agent.pid : ""
      accessibleDescription: agent ? root.ui.join([project.text, host.text]) : ""
      y: root.headH + index * root.rowH
      width: root.width
      height: root.rowH
      onClicked: if (agent) root.ui.focusAgent(agent.pid)

      Pill {
        ui: root.ui
        width: root.pillW
        height: root.ui.px(root.tall ? 24 : 20)
        y: Math.round((parent.height - height) / 2)
        size: root.tall ? 14.5 : 13
        color: root.ui.providerColor(row.agent ? row.agent.provider : "")
        text: row.agent ? String(row.agent.provider).toUpperCase() : ""
      }
      Prose {
        id: project
        ui: root.ui
        size: root.tall ? 17 : 15.5
        text: row.agent ? row.title || row.agent.project || "No project" : ""
        font.weight: Font.Medium
        x: root.textX
        y: root.tall ? Math.round((parent.height - height - host.height) / 2) : 0
        width: root.tall ? root.textW : Math.round(root.textW * 0.64)
        height: root.tall ? root.ui.px(21) : parent.height
      }
      Prose {
        id: host
        ui: root.ui
        size: 14
        text: !row.agent ? "" : row.title ? root.ui.join([row.agent.project, row.agent.host]) : row.agent.host || ""
        color: root.ui.c("dark_foreground")
        x: root.tall ? root.textX : project.x + project.width + root.gap
        y: root.tall ? project.y + project.height : 0
        width: root.textX + root.textW - x
        height: root.tall ? root.ui.px(17) : parent.height
      }
      Figure { text: row.agent ? root.ui.span(row.agent.uptime_s * 1000) : ""; x: root.upX; width: root.upW; color: root.ui.c("dark_foreground") }
      Figure { text: row.agent ? Math.round(row.agent.cpu_pct) + "%" : ""; x: root.cpuX; width: root.cpuW }
      Figure { text: row.agent ? root.ui.bytes(row.agent.rss, 1024) : ""; x: root.memX; width: root.memW }
    }
  }
  Label {
    ui: root.ui
    visible: !root.all
    size: 15
    text: "+" + (root.count - root.shown) + " MORE"
    color: root.ui.c("magenta")
    y: root.height - height; width: root.width; height: root.moreH
  }
  Prose {
    ui: root.ui
    visible: root.count === 0 && !!root.ui.snapshot
    size: 18
    text: "No agents running"
    color: root.ui.c("dark_foreground")
    width: root.width; height: root.ui.px(28)
  }
}
