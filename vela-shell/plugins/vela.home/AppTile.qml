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
  readonly property string uiFont: Style.uiFont ? Style.uiFont : "Adwaita Sans"
  readonly property bool showLabels: !home || home.velaShowLabels !== false
  readonly property int cfgIconSize: home && home.velaIconSize > 0 ? home.velaIconSize : 54
  readonly property int iconSize: Math.max(40, Math.min(cfgIconSize, Math.floor(Math.min(width, height - (showLabels ? 20 : 6)) * 0.78)))

  opacity: missing ? 0.45 : 1

  Column {
    anchors.centerIn: parent
    spacing: 6

    Image {
      id: icon
      anchors.horizontalCenter: parent.horizontalCenter
      width: tile.iconSize
      height: tile.iconSize
      scale: tap.pressed ? 0.92 : 1.0
      Behavior on scale { NumberAnimation { duration: Style.duration(90) } }
      fillMode: Image.PreserveAspectFit
      smooth: true
      mipmap: true
      asynchronous: true
      sourceSize.width: Math.ceil(width * Screen.devicePixelRatio)
      sourceSize.height: Math.ceil(height * Screen.devicePixelRatio)
      source: tile.library ? tile.library.iconSource(tile.desktopEntry ? tile.desktopEntry.icon : "") : ""
    }

    Text {
      visible: tile.showLabels
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.max(68, tile.width - 6)
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: tile.missing ? (tile.entry ? tile.entry.app : "") : (tile.library ? tile.library.entryName(tile.desktopEntry) : tile.desktopEntry.name)
      readonly property bool lightLook: (Commons.Color.popups.background.r * 0.299 + Commons.Color.popups.background.g * 0.587 + Commons.Color.popups.background.b * 0.114) > 0.65
      color: lightLook ? "#2A2A28" : Qt.rgba(1, 1, 1, 0.94)
      style: lightLook ? Text.Normal : Text.Outline
      styleColor: Qt.rgba(0, 0, 0, 0.48)
      font.family: tile.uiFont
      font.pixelSize: Math.max(12, Style.font.caption)
      font.weight: Font.Medium
      elide: Text.ElideRight
      maximumLineCount: 1
    }
  }

  TapHandler {
    id: tap
    enabled: !tile.editing
    gesturePolicy: TapHandler.DragThreshold
    onTapped: {
      if (!tile.home) return
      if (tile.missing) tile.home.flash("Not installed: hold to edit")
      else tile.home.launch(tile.entry.app)
    }
  }
}
