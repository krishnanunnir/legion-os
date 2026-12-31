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
  property bool iconInteractive: true
  property string unavailableText: ""
  property color foreground: Commons.Color.popups.text
  signal moved(real value)
  signal released(real value)
  signal iconClicked()

  readonly property string uiFont: Style.uiFont ? Style.uiFont : "Adwaita Sans"
  property bool dragging: false
  property real dragValue: 0.0
  readonly property real clampedValue: Math.max(minValue, Math.min(1.0, isFinite(value) ? value : 0.0))
  readonly property real displayValue: !available ? 0.0 : (dragging ? dragValue : (muted ? 0.0 : clampedValue))
  readonly property real normalizedFill: {
    var span = Math.max(0.0001, 1.0 - minValue)
    return Math.max(0.0, Math.min(1.0, (displayValue - minValue) / span))
  }
  readonly property bool visuallyMuted: muted && !dragging
  implicitHeight: 48

  Rectangle {
    id: track
    anchors.fill: parent
    radius: height / 2
    color: Qt.rgba(1, 1, 1, root.available ? 0.11 : 0.06)
    clip: true

    // Fill width maps identically to the seek zone (iconButton.width .. track.width)
    // so the visual thumb always stays directly under the finger.
    readonly property int fillWidth: (!root.available || (root.displayValue <= 0.001 && !root.dragging))
      ? 0
      : Math.round(iconButton.width + Math.max(0, track.width - iconButton.width) * root.normalizedFill)

    Rectangle {
      visible: track.fillWidth > 0
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: track.fillWidth
      radius: height / 2
      color: root.visuallyMuted ? Qt.rgba(1, 1, 1, 0.22) : Commons.Color.accent

      Rectangle {
        visible: !root.visuallyMuted
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        width: 3
        height: 16
        radius: 1.5
        color: Qt.rgba(0.04, 0.09, 0.17, 0.45)
      }
    }

    // Dedicated 48x48 left icon touch button (mutes volume without seeking slider!)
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
        color: (track.fillWidth > 0 && !root.visuallyMuted) ? "#09162b" : Qt.rgba(1, 1, 1, root.available ? 0.85 : 0.42)
        font.family: Style.font.family
        font.pixelSize: 18
      }

      MouseArea {
        anchors.fill: parent
        enabled: root.available && root.iconInteractive
        cursorShape: root.iconInteractive ? Qt.PointingHandCursor : Qt.ArrowCursor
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
      color: Qt.rgba(1, 1, 1, 0.48)
      font.family: root.uiFont
      font.pixelSize: 12
      font.weight: Font.Medium
    }

    Text {
      id: pctLabel
      visible: root.available
      anchors.right: parent.right
      anchors.rightMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: root.visuallyMuted ? "Muted" : Math.round(root.displayValue * 100) + "%"
      // Only flip to dark ink once the accent fill actually covers the label's left edge
      readonly property bool coveredByFill: !root.visuallyMuted && track.fillWidth >= (pctLabel.x + pctLabel.width * 0.35)
      color: coveredByFill ? "#09162b" : Qt.rgba(1, 1, 1, 0.82)
      font.family: root.uiFont
      font.pixelSize: 12
      font.weight: Font.Medium
    }

    MouseArea {
      id: seekArea
      z: 1
      anchors.left: iconButton.right
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      enabled: root.available
      cursorShape: Qt.PointingHandCursor
      property real pressX: 0
      property real pressY: 0
      property bool movedPastSlop: false
      property bool rejectedVertical: false

      function valueForX(mx) {
        var ratio = Math.max(0.0, Math.min(1.0, mx / Math.max(1, width)))
        return root.minValue + ratio * (1.0 - root.minValue)
      }
      onPressed: function(mouse) {
        pressX = mouse.x
        pressY = mouse.y
        movedPastSlop = false
        rejectedVertical = false
      }
      onPositionChanged: function(mouse) {
        if (!pressed || rejectedVertical) return
        var dx = Math.abs(mouse.x - pressX)
        var dy = Math.abs(mouse.y - pressY)
        if (!movedPastSlop) {
          if (dy > 10 && dy > dx * 1.2) {
            rejectedVertical = true
            root.dragging = false
            mouse.accepted = false
            return
          }
          if (dx >= 8) {
            movedPastSlop = true
            root.dragging = true
            preventStealing = true
          }
        }
        if (movedPastSlop) {
          var v = valueForX(mouse.x)
          root.dragValue = v
          root.moved(v)
        }
      }
      onReleased: function(mouse) {
        preventStealing = false
        if (rejectedVertical) {
          root.dragging = false
          return
        }
        var finalV = movedPastSlop ? root.dragValue : valueForX(mouse.x)
        root.dragValue = finalV
        root.dragging = false
        if (!movedPastSlop) root.moved(finalV)
        root.released(finalV)
      }
      onCanceled: {
        preventStealing = false
        root.dragging = false
        movedPastSlop = false
        rejectedVertical = false
      }
    }
  }
}
