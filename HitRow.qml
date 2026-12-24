import QtQuick
import qs.Commons

// A desk action shared by mouse, keyboard and assistive technology.
Item {
  id: root
  property var ui
  property string accessibleName: ""
  property string accessibleDescription: ""
  signal clicked()

  activeFocusOnTab: !!ui && ui.raised && visible && enabled
  Keys.enabled: root.activeFocusOnTab
  Keys.onReturnPressed: function(event) { root.clicked(); event.accepted = true }
  Keys.onEnterPressed: function(event) { root.clicked(); event.accepted = true }
  Keys.onSpacePressed: function(event) { root.clicked(); event.accepted = true }

  Accessible.role: Accessible.Button
  Accessible.name: root.accessibleName
  Accessible.description: root.accessibleDescription
  Accessible.onPressAction: root.clicked()

  Rectangle {
    anchors { fill: parent; leftMargin: -root.ui.px(6); rightMargin: -root.ui.px(6) }
    radius: root.ui.px(6)
    color: root.ui.c("lighter_background")
    opacity: root.activeFocus || mouse.containsMouse ? 1 : 0
    visible: mouse.containsMouse || root.activeFocus
    border.width: root.activeFocus ? 2 : (mouse.containsMouse ? 1 : 0)
    border.color: root.activeFocus ? root.ui.c("accent") : root.ui.c("muted")
    Behavior on opacity {
      enabled: !root.activeFocus
      NumberAnimation { duration: Style.duration(180) }
    }
  }
  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
