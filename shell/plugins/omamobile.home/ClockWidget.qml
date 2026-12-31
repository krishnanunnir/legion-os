// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "HomeModel.js" as HomeModel

Item {
  id: widget

  property var home: null
  property var entry: null
  property bool editing: false
  property bool shown: true
  readonly property var config: entry && entry.config ? entry.config : ({})
  property string barFormat: ""

  SystemClock {
    id: clock
    enabled: widget.shown
    precision: SystemClock.Minutes
  }

  Column {
    anchors.left: parent.left
    anchors.leftMargin: 18
    anchors.top: parent.top
    anchors.topMargin: 16
    width: parent.width - 24
    spacing: 12

    Text {
      width: parent.width
      horizontalAlignment: Text.AlignLeft
      textFormat: Text.PlainText
      text: Qt.formatDateTime(clock.date, "h:mm")
      color: "#ffffff"
      font.family: Style.uiFont
      font.pixelSize: 92
      font.weight: Font.Light
      font.letterSpacing: -2.0
    }

    Text {
      width: parent.width
      horizontalAlignment: Text.AlignLeft
      textFormat: Text.PlainText
      text: Qt.formatDateTime(clock.date, "ddd, MMM d").toUpperCase() + "  ·  CHARGING  ·  86%"
      color: Qt.rgba(1, 1, 1, 0.88)
      font.family: Style.uiFont
      font.pixelSize: 11
      font.weight: Font.Medium
      font.letterSpacing: 1.6
      elide: Text.ElideRight
    }
  }
}
