// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import "HomeModel.js" as HomeModel

// Home clock widget: honors shell.json bar.clockFormat and widget.config,
// and shows real UPower battery status only when a real battery is present.
Item {
  id: widget

  property var home: null
  property var entry: null
  property bool editing: false
  property bool shown: true
  readonly property var config: entry && entry.config ? entry.config : ({})
  readonly property string uiFont: Style.uiFont ? Style.uiFont : "Adwaita Sans"
  property string barFormat: ""

  FileView {
    path: Quickshell.env("HOME") + "/.config/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var shell = JSON.parse(text() || "{}")
        widget.barFormat = shell.bar && shell.bar.clockFormat ? String(shell.bar.clockFormat) : ""
      } catch (e) { widget.barFormat = "" }
    }
  }

  readonly property string timeFormat: widget.config.timeFormat || HomeModel.systemTimeFormat(widget.barFormat)

  readonly property var battery: UPower.displayDevice
  readonly property bool hasBattery: !!battery && battery.isPresent === true
  readonly property int batteryPercent: hasBattery ? Math.round(battery.percentage * 100) : -1
  readonly property string batteryText: {
    if (!hasBattery || batteryPercent < 0) return ""
    var prefix = battery.state === UPowerDeviceState.Charging ? "CHARGING · "
      : battery.state === UPowerDeviceState.FullyCharged ? "CHARGED · " : ""
    return "  ·  " + prefix + batteryPercent + "%"
  }

  SystemClock {
    id: clock
    enabled: widget.shown
    precision: SystemClock.Minutes
  }

  Column {
    anchors.left: parent.left
    anchors.leftMargin: 18
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width - 28
    spacing: 10

    Text {
      width: parent.width
      horizontalAlignment: Text.AlignLeft
      textFormat: Text.PlainText
      text: Qt.formatDateTime(clock.date, widget.timeFormat)
      color: "#ffffff"
      style: Text.Outline
      styleColor: Qt.rgba(0, 0, 0, 0.28)
      font.family: widget.uiFont
      font.pixelSize: Math.max(48, Math.min(88, Math.round(widget.height * 0.44)))
      font.weight: Font.Light
      font.letterSpacing: -2.0
      fontSizeMode: Text.HorizontalFit
      minimumPixelSize: 36
    }

    Row {
      width: parent.width
      visible: widget.height >= 72
      spacing: 0

      Text {
        textFormat: Text.PlainText
        text: Qt.formatDateTime(clock.date, widget.config.dateFormat || "ddd, MMM d").toUpperCase()
        color: Qt.rgba(1, 1, 1, 0.92)
        style: Text.Outline
        styleColor: Qt.rgba(0, 0, 0, 0.35)
        font.family: widget.uiFont
        font.pixelSize: Math.max(12, Style.font.caption)
        font.weight: Font.Medium
        font.letterSpacing: 1.4
        elide: Text.ElideRight
        width: Math.min(implicitWidth, Math.max(0, parent.width - batteryLabel.implicitWidth))
      }

      Text {
        id: batteryLabel
        visible: widget.batteryText !== ""
        textFormat: Text.PlainText
        text: widget.batteryText
        color: Qt.rgba(1, 1, 1, 0.92)
        style: Text.Outline
        styleColor: Qt.rgba(0, 0, 0, 0.35)
        font.family: widget.uiFont
        font.pixelSize: Math.max(12, Style.font.caption)
        font.weight: Font.Medium
        font.letterSpacing: 1.2
      }
    }
  }
}
