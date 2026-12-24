import QtQuick

// Machine readings: bars where there is a maximum, figures for the rest.
Item {
  id: root
  property var ui
  readonly property var bars: ui.machineBars
  readonly property var figures: ui.machineFigures
  readonly property bool wide: width >= ui.px(620)
  readonly property int barCols: wide ? 2 : 1
  readonly property int barRows: Math.ceil(bars.length / barCols)
  readonly property int figCols: wide ? Math.max(1, figures.length) : 3
  // On a narrow column the long readings (fans, load) take half the width.
  readonly property bool tight: width < ui.px(400)
  readonly property var places: {
    var out = [], x = 0, row = 0
    for (var i = 0; i < figures.length; i++) {
      var w = tight && figures[i].wide ? 1 / 2 : 1 / figCols
      if (x + w > 1.001) { x = 0; row++ }
      out.push({ x: x, row: row, w: w })
      x += w
    }
    return out
  }
  readonly property int figRows: places.length ? places[places.length - 1].row + 1 : 0
  readonly property real naturalHeight: barRows * ui.px(27) + (figRows ? ui.px(6) + figRows * ui.px(46) : 0)
  readonly property real k: Math.max(1, Math.min(1.35, height / Math.max(1, naturalHeight)))
  readonly property real barH: Math.floor(ui.px(27) * k)
  readonly property real figH: Math.floor(ui.px(46) * k)
  readonly property real colGap: ui.px(28)
  readonly property real barW: Math.floor((width - (barCols - 1) * colGap) / barCols)
  readonly property real gap: ui.px(9)

  Repeater {
    model: root.bars.length
    Item {
      id: bar
      required property int index
      readonly property var reading: root.ui.at(root.bars, index)
      x: (index % root.barCols) * (root.barW + root.colGap)
      y: Math.floor(index / root.barCols) * root.barH
      width: root.barW; height: root.barH
      Label {
        id: name
        ui: root.ui
        size: 14.5
        text: bar.reading ? bar.reading.label : ""
        width: root.ui.px(56); height: parent.height
      }
      Gauge {
        ui: root.ui
        x: name.width + root.gap
        width: value.x - x - root.ui.px(2)
        height: root.ui.px(11)
        y: Math.round((parent.height - height) / 2)
        fraction: bar.reading ? bar.reading.pct / 100 : 0
        color: root.ui.c(bar.reading && bar.reading.warn ? "yellow" : "cyan")
      }
      Label {
        id: value
        ui: root.ui
        size: 17
        text: bar.reading ? Math.round(bar.reading.pct) + (bar.reading.warn ? "%!" : "%") : ""
        color: root.ui.c(bar.reading && bar.reading.warn ? "yellow" : "light_foreground")
        horizontalAlignment: Text.AlignRight
        width: root.ui.px(48); x: detail.x - root.gap - width; height: parent.height
      }
      Prose {
        id: detail
        ui: root.ui
        size: 14
        text: bar.reading ? bar.reading.detail : ""
        color: root.ui.c("dark_foreground")
        horizontalAlignment: Text.AlignRight
        width: root.ui.px(88); x: parent.width - width; height: parent.height
      }
    }
  }
  Repeater {
    model: root.figures.length
    Item {
      id: fig
      required property int index
      readonly property var reading: root.ui.at(root.figures, index)
      readonly property var place: root.ui.at(root.places, index) || { x: 0, row: 0, w: 0 }
      x: Math.round(place.x * root.width)
      y: root.barRows * root.barH + root.ui.px(6) + place.row * root.figH
      width: Math.max(0, Math.floor(place.w * root.width) - root.gap); height: root.figH
      Label {
        id: big
        ui: root.ui
        size: 23
        text: fig.reading ? fig.reading.value : ""
        color: root.ui.c("light_foreground")
        width: Math.min(Math.ceil(implicitWidth), parent.width - (unit.text ? unit.implicitWidth + root.ui.px(5) : 0))
        height: root.ui.px(27)
      }
      Prose {
        id: unit
        ui: root.ui
        size: 14
        text: fig.reading ? fig.reading.unit : ""
        color: root.ui.c("dark_foreground")
        x: big.width + root.ui.px(5); width: Math.max(0, parent.width - x); height: root.ui.px(28)
      }
      Label {
        ui: root.ui
        size: 12.5
        text: fig.reading ? fig.reading.label : ""
        color: root.ui.c("dark_foreground")
        y: big.height; width: parent.width; height: root.ui.px(15)
      }
    }
  }
  Prose {
    ui: root.ui
    visible: root.bars.length === 0 && root.figures.length === 0 && !!root.ui.snapshot
    size: 18
    text: "Machine data not found"
    color: root.ui.c("dark_foreground")
    width: root.width; height: root.ui.px(28)
  }
}
