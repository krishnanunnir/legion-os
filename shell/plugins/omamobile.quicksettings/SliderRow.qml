// SPDX-License-Identifier: MIT
import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: root
  property string icon: "󰃠"
  property real value: 0.72
  property bool available: true
  property string unavailableText: ""
  property color foreground: Commons.Color.popups.text
  signal moved(real value)
  signal released(real value)
  signal iconClicked()
  property real displayValue: available ? Math.max(0.08, Math.min(1.0, value)) : 0.72
  implicitHeight: 44

  Rectangle {
    id: track
    anchors.fill: parent
    radius: height / 2
    color: Qt.rgba(1, 1, 1, 0.11)
    clip: true

    Rectangle {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: Math.max(parent.height, Math.round(parent.width * root.displayValue))
      radius: height / 2
      color: Commons.Color.accent

      Text {
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.icon
        color: "#09162b"
        font.family: Style.font.family
        font.pixelSize: 18
      }
      Rectangle {
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        width: 3
        height: 16
        radius: 1.5
        color: Qt.rgba(0.04, 0.09, 0.17, 0.45)
      }
    }

    Text {
      anchors.right: parent.right
      anchors.rightMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: Math.round(root.displayValue * 100) + "%"
      color: root.displayValue > 0.86 ? "#09162b" : Qt.rgba(1, 1, 1, 0.72)
      font.family: Style.uiFont
      font.pixelSize: 12
      font.weight: Font.Medium
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      function updateFromX(mx) {
        var v = Math.max(0.08, Math.min(1.0, mx / Math.max(1, track.width)))
        root.displayValue = v
        if (root.available) root.moved(v)
      }
      onPressed: function(mouse) { updateFromX(mouse.x) }
      onPositionChanged: function(mouse) { if (pressed) updateFromX(mouse.x) }
      onReleased: function(mouse) { if (root.available) root.released(root.displayValue) }
    }
  }
}
