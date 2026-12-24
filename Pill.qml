import QtQuick
import qs.Commons

Rectangle {
  id: root
  property var ui
  property string text: ""
  property real size: 15

  radius: height / 2
  Behavior on color { ColorAnimation { duration: Style.duration(180) } }

  Label {
    ui: root.ui
    size: root.size
    text: root.text
    color: root.ui.c("background")
    font.weight: Font.DemiBold
    horizontalAlignment: Text.AlignHCenter
    anchors { fill: parent; leftMargin: parent.height * 0.3; rightMargin: parent.height * 0.3 }
  }
}
