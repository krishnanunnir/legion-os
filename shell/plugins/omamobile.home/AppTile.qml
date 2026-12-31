// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons

Item {
  id: tile

  property var home: null
  property var entry: null
  property bool editing: false

  readonly property var desktopEntry: home && entry ? home.entryFor(entry.app) : null
  readonly property bool missing: !desktopEntry
  readonly property var library: home ? home.appLibrary : null

  opacity: missing ? 0.45 : 1

  Column {
    anchors.centerIn: parent
    spacing: 6

    Image {
      id: icon
      anchors.horizontalCenter: parent.horizontalCenter
      width: 52
      height: 52
      scale: touch.pressed ? 0.92 : 1.0
      Behavior on scale { NumberAnimation { duration: 90 } }
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      sourceSize.width: width * Screen.devicePixelRatio
      sourceSize.height: height * Screen.devicePixelRatio
      source: tile.library ? tile.library.iconSource(tile.desktopEntry ? tile.desktopEntry.icon : "") : ""
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(72, tile.width - 4)
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: tile.missing ? (tile.entry ? tile.entry.app : "") : (tile.library ? tile.library.entryName(tile.desktopEntry) : tile.desktopEntry.name)
      color: Qt.rgba(1, 1, 1, 0.84)
      font.family: Style.uiFont
      font.pixelSize: 11
      font.weight: Font.Normal
      elide: Text.ElideRight
      maximumLineCount: 1
    }
  }

  MouseArea {
    id: touch
    anchors.fill: parent
    enabled: !tile.editing
    pressAndHoldInterval: 500
    onPressAndHold: function(mouse) { mouse.accepted = true }
    onClicked: {
      if (!tile.home) return
      if (tile.missing) tile.home.flash("Not installed: hold to edit")
      else tile.home.launch(tile.entry.app)
    }
  }
}
