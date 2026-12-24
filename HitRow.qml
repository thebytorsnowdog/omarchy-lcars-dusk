import QtQuick
import qs.Commons

// A clickable row: pointing hand and a slight fill on hover, nothing else.
Item {
  id: root
  property var ui
  signal clicked()

  Rectangle {
    anchors { fill: parent; leftMargin: -root.ui.px(6); rightMargin: -root.ui.px(6) }
    radius: root.ui.px(6)
    color: root.ui.c("lighter_background")
    opacity: mouse.containsMouse ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
  }
  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
