import QtQuick
import qs.Commons

// Usage limits per provider. Whole providers are shown or counted, never cut.
Item {
  id: root
  property var ui
  readonly property var providers: ui.usage

  readonly property real headU: ui.px(27)
  readonly property real rowU: ui.px(23)
  readonly property real gapU: ui.px(12)
  readonly property real moreH: ui.px(24)

  // Unit offset of provider i, and of the end of the list at i = length.
  function offset(i) {
    var y = 0
    for (var n = 0; n < i && n < providers.length; n++) y += headU + ui.limitsOf(providers[n]).length * rowU + gapU
    return y
  }
  readonly property int shown: {
    var n = providers.length
    if (offset(n) - gapU <= height) return n
    while (n > 0 && offset(n) - gapU > height - moreH) n--
    return n
  }
  readonly property bool all: shown === providers.length
  readonly property real unit: shown > 0 ? Math.max(1, Math.min(1.62, (all ? height : height - moreH) / Math.max(1, offset(shown) - gapU))) : 1
  // Type grows with the height to spare, but not past what the width holds.
  readonly property real k: Math.max(1, Math.min(1.3, unit, width / ui.px(380)))

  readonly property real labelW: Math.round(ui.px(104) * k)
  readonly property real pctW: Math.round(ui.px(48) * k)
  readonly property real resetW: Math.round(ui.px(88) * k)
  readonly property real gap: ui.px(9)

  Repeater {
    model: root.shown
    Item {
      id: block
      required property int index
      readonly property var provider: root.ui.at(root.providers, index)
      readonly property var limits: root.ui.limitsOf(provider)
      readonly property bool stale: !!provider && provider.stale === true
      y: Math.round(root.offset(index) * root.unit)
      width: root.width
      height: Math.round((root.headU + limits.length * root.rowU) * root.unit)

      Label {
        id: name
        ui: root.ui
        size: 19 * root.k
        text: block.provider ? String(block.provider.name || block.provider.id).toUpperCase() : ""
        color: root.ui.providerColor(block.provider ? block.provider.id : "")
        width: Math.min(Math.ceil(implicitWidth), Math.round(root.width * 0.42))
        height: Math.round(root.headU * root.unit)
      }
      Prose {
        id: tier
        ui: root.ui
        size: 14 * root.k
        text: block.provider ? root.ui.join([block.stale ? "stale" : "", block.provider.tier]) : ""
        color: root.ui.c(block.stale ? "light_foreground" : "dark_foreground")
        x: name.width + root.gap
        width: Math.max(0, tokens.x - x - root.gap)
        height: name.height
      }
      Prose {
        id: tokens
        ui: root.ui
        size: 14 * root.k
        text: block.provider && block.provider.today_tokens > 0 ? root.ui.compact(block.provider.today_tokens) + " tokens today" : ""
        color: root.ui.c("foreground")
        width: Math.min(Math.ceil(implicitWidth), Math.round(root.width * 0.45))
        x: root.width - width
        height: name.height
      }
      Repeater {
        model: block.limits.length
        Item {
          id: line
          required property int index
          readonly property var limit: root.ui.at(block.limits, index)
          readonly property real pct: limit ? Number(limit.pct) || 0 : 0
          readonly property bool full: pct >= 90
          y: Math.round((root.headU + index * root.rowU) * root.unit)
          width: root.width
          height: Math.round(root.rowU * root.unit)
          Label {
            ui: root.ui
            size: 13.5 * root.k
            text: line.limit ? root.ui.limitLabel(line.limit.label) : ""
            width: root.labelW; height: parent.height
          }
          Gauge {
            ui: root.ui
            opacity: block.stale ? 0.55 : 1
            x: root.labelW + root.gap
            width: pctText.x - x - root.ui.px(2)
            height: Math.round(root.ui.px(11) * root.k)
            y: Math.round((parent.height - height) / 2)
            fraction: line.pct / 100
            color: line.full ? root.ui.c("red") : root.ui.providerColor(block.provider ? block.provider.id : "")
          }
          Label {
            id: pctText
            ui: root.ui
            size: 17 * root.k
            text: Math.round(line.pct) + (line.full ? "%!" : "%")
            color: root.ui.c(line.full ? "red" : "light_foreground")
            horizontalAlignment: Text.AlignRight
            x: root.width - root.resetW - root.gap - width
            width: root.pctW; height: parent.height
          }
          Prose {
            ui: root.ui
            size: 14 * root.k
            text: line.limit ? root.ui.resets(line.limit.resets_ms) : ""
            color: root.ui.c("dark_foreground")
            horizontalAlignment: Text.AlignRight
            x: root.width - width; width: root.resetW; height: parent.height
          }
        }
      }
    }
  }
  Label {
    ui: root.ui
    visible: !root.all
    size: 16
    text: "+" + (root.providers.length - root.shown) + " MORE"
    color: root.ui.c("magenta")
    y: root.height - height; width: root.width; height: root.moreH
  }
  Prose {
    ui: root.ui
    visible: root.providers.length === 0 && !!root.ui.snapshot
    size: 18
    text: "No usage data"
    color: root.ui.c("dark_foreground")
    width: root.width; height: root.ui.px(28)
  }
}
