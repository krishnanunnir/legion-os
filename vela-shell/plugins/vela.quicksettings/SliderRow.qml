// SPDX-License-Identifier: MIT
import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: root
  property string icon: "󰃠"
  property real value: 0.0
  property real minValue: 0.0
  property bool available: true
  property bool muted: false
  property string unavailableText: ""
  property color foreground: Commons.Color.popups.text
  signal moved(real value)
  signal released(real value)
  signal iconClicked()

  readonly property string uiFont: Style.uiFont ? Style.uiFont : "Adwaita Sans"
  property bool dragging: false
  property real dragValue: 0.0
  readonly property real clampedValue: Math.max(minValue, Math.min(1.0, value))
  readonly property real displayValue: !available ? 0.0 : (dragging ? dragValue : (muted ? 0.0 : clampedValue))
  readonly property color activeInk: (Commons.Color.accent.r * 0.299 + Commons.Color.accent.g * 0.587 + Commons.Color.accent.b * 0.114) > 0.58 ? "#09162b" : "#ffffff"
  implicitHeight: 46

  Rectangle {
    id: track
    anchors.fill: parent
    radius: height / 2
    color: Util.alpha(root.foreground, root.available ? 0.11 : 0.06)
    clip: true

    Rectangle {
      visible: root.available && root.displayValue > 0.001
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: Math.max(parent.height, Math.round(parent.width * root.displayValue))
      radius: height / 2
      color: root.muted ? Qt.rgba(1, 1, 1, 0.22) : Commons.Color.accent

      Rectangle {
        visible: !root.muted
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        width: 3
        height: 16
        radius: 1.5
        color: Qt.rgba(0.04, 0.09, 0.17, 0.45)
      }
    }

    // Dedicated 46x46 left icon touch button (mutes volume without seeking slider!)
    Item {
      id: iconButton
      z: 2
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: parent.height

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.icon
        color: (root.available && root.displayValue > 0.001 && !root.muted) ? root.activeInk : Util.alpha(root.foreground, root.available ? 0.85 : 0.45)
        font.family: Style.font.family
        font.pixelSize: 18
      }

      MouseArea {
        anchors.fill: parent
        enabled: root.available
        cursorShape: Qt.PointingHandCursor
        onClicked: root.iconClicked()
      }
    }

    Text {
      anchors.left: iconButton.right
      anchors.leftMargin: 6
      anchors.verticalCenter: parent.verticalCenter
      visible: !root.available
      textFormat: Text.PlainText
      text: root.unavailableText || "Unavailable"
      color: Util.alpha(root.foreground, 0.52)
      font.family: root.uiFont
      font.pixelSize: 12
      font.weight: Font.Medium
    }

    Text {
      visible: root.available
      anchors.right: parent.right
      anchors.rightMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.muted ? "Muted" : Math.round(root.displayValue * 100) + "%"
      color: (!root.muted && root.displayValue > 0.84) ? root.activeInk : Util.alpha(root.foreground, 0.78)
      font.family: root.uiFont
      font.pixelSize: 12
      font.weight: Font.Medium
    }

    MouseArea {
      z: 1
      anchors.left: iconButton.right
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      enabled: root.available
      cursorShape: Qt.PointingHandCursor
      function updateFromX(mx) {
        // Map track drag across full usable range from minValue..1.0
        var ratio = Math.max(0.0, Math.min(1.0, mx / Math.max(1, width)))
        var v = root.minValue + ratio * (1.0 - root.minValue)
        root.dragValue = v
        root.moved(v)
      }
      onPressed: function(mouse) {
        root.dragging = true
        updateFromX(mouse.x)
      }
      onPositionChanged: function(mouse) {
        if (pressed) updateFromX(mouse.x)
      }
      onReleased: function(mouse) {
        var finalV = root.dragValue
        root.dragging = false
        root.released(finalV)
      }
      onCanceled: root.dragging = false
    }
  }
}
