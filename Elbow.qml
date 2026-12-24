import QtQuick
import QtQuick.Shapes

// A sidebar leg sweeping into a bar, drawn as one path. The leg is always on
// the left. `flipped` puts the bar at the bottom. With outer 0 it is the tee
// where a column's spur meets the bar.
Shape {
  id: root
  property color color
  property real leg: 100
  property real bar: 24
  property real outer: height
  property real inner: 24
  property bool flipped: false

  readonly property real barEdge: flipped ? height - bar : bar
  readonly property real far: flipped ? 0 : height
  readonly property real near: flipped ? height : 0
  readonly property real dir: flipped ? -1 : 1

  ShapePath {
    fillColor: root.color
    strokeColor: "transparent"
    strokeWidth: -1
    startX: 0; startY: root.far
    PathLine { x: 0; y: root.near + root.dir * root.outer }
    PathArc {
      x: root.outer; y: root.near
      radiusX: Math.max(0.01, root.outer); radiusY: Math.max(0.01, root.outer)
      direction: root.flipped ? PathArc.Counterclockwise : PathArc.Clockwise
    }
    PathLine { x: root.width; y: root.near }
    PathLine { x: root.width; y: root.barEdge }
    PathLine { x: root.leg + root.inner; y: root.barEdge }
    PathArc {
      x: root.leg; y: root.barEdge + root.dir * root.inner
      radiusX: root.inner; radiusY: root.inner
      direction: root.flipped ? PathArc.Clockwise : PathArc.Counterclockwise
    }
    PathLine { x: root.leg; y: root.far }
    PathLine { x: 0; y: root.far }
  }
}
