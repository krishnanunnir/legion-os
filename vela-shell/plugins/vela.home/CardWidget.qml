// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons

// Offline declarative vela-card-1 / vulcan-card-1 JSON Card renderer for Vela Home.
// Zero network access: renders declarative JSON cards stored in ~/.config/vela/cards/<id>.json
// with live local system bindings (time, date, battery, memory, storage, uptime).
Item {
  id: widget

  property var home: null
  property var entry: null
  property bool editing: false
  property bool shown: true
  readonly property var config: entry && entry.config ? entry.config : ({})
  readonly property string cardId: config.card || "system-stats"
  readonly property string uiFont: Style.uiFont ? Style.uiFont : "Adwaita Sans"
  readonly property color fg: Commons.Color.popups.text
  readonly property color dim: Util.alpha(Commons.Color.popups.text, 0.65)
  readonly property color accent: Commons.Color.accent

  property var cardDoc: ({
    schema: "vela-card-1",
    title: "SYSTEM",
    subtitle: "Offline telemetry",
    items: [
      { kind: "metric", label: "MEMORY", bind: "memory" },
      { kind: "metric", label: "STORAGE", bind: "storage" },
      { kind: "metric", label: "UPTIME", bind: "uptime" }
    ]
  })

  property string memText: "—"
  property string storageText: "—"
  property string uptimeText: "—"
  property real memPct: 0.0
  property real storagePct: 0.0

  readonly property var battery: UPower.displayDevice
  readonly property string batteryText: (battery && battery.isPresent)
    ? Math.round(battery.percentage * 100) + "%" + (battery.state === UPowerDeviceState.Charging ? " ⚡" : "")
    : "AC"

  FileView {
    id: cardFile
    path: Quickshell.env("HOME") + "/.config/vela/cards/" + widget.cardId + ".json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var parsed = JSON.parse(text() || "{}")
        if (parsed && typeof parsed === "object") widget.cardDoc = parsed
      } catch (e) {}
    }
  }

  Process {
    id: statsProc
    command: ["sh", "-c", "awk '/MemTotal/{t=$2}/MemAvailable/{a=$2}END{if(t>0)printf \"%.1f/%.1fG|%d\\n\",(t-a)/1048576,t/1048576,int(((t-a)*100)/t)}' /proc/meminfo; df -BG / | awk 'NR==2{gsub(/G|%/,\"\"); printf \"%s/%sG|%s\\n\",$3,$2,$5}'; awk '{m=int($1/60); h=int(m/60); d=int(h/24); if(d>0)printf \"%dd %dh\\n\",d,h%24; else if(h>0)printf \"%dh %dm\\n\",h,m%60; else printf \"%dm\\n\",m}' /proc/uptime"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").trim().split("\n")
        if (lines[0]) {
          var mp = lines[0].split("|")
          widget.memText = mp[0] || "—"
          widget.memPct = Math.max(0, Math.min(1, (parseInt(mp[1], 10) || 0) / 100))
        }
        if (lines[1]) {
          var sp = lines[1].split("|")
          widget.storageText = sp[0] || "—"
          widget.storagePct = Math.max(0, Math.min(1, (parseInt(sp[1], 10) || 0) / 100))
        }
        if (lines[2]) widget.uptimeText = lines[2].trim()
      }
    }
  }

  Timer {
    interval: 30000
    repeat: true
    running: widget.shown
    triggeredOnStart: true
    onTriggered: if (!statsProc.running) statsProc.running = true
  }

  function resolveBind(key) {
    if (key === "memory") return widget.memText
    if (key === "storage") return widget.storageText
    if (key === "uptime") return widget.uptimeText
    if (key === "battery") return widget.batteryText
    if (key === "date") return Qt.formatDate(new Date(), "ddd, MMM d")
    if (key === "time") return Qt.formatTime(new Date(), "HH:mm")
    return String(key || "")
  }

  function resolvePct(key) {
    if (key === "memory") return widget.memPct
    if (key === "storage") return widget.storagePct
    if (key === "battery" && battery && battery.isPresent) return Math.max(0, Math.min(1, battery.percentage))
    return -1
  }

  Column {
    anchors.fill: parent
    anchors.margins: 14
    spacing: 8

    Row {
      width: parent.width
      spacing: 8

      Rectangle {
        width: 8; height: 8; radius: 4
        anchors.verticalCenter: parent.verticalCenter
        color: widget.accent
      }

      Text {
        textFormat: Text.PlainText
        text: String(widget.cardDoc.title || "CARD").toUpperCase()
        color: widget.fg
        font.family: widget.uiFont
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.letterSpacing: 1.4
      }

      Text {
        visible: !!widget.cardDoc.subtitle
        textFormat: Text.PlainText
        text: "·  " + String(widget.cardDoc.subtitle || "")
        color: widget.dim
        font.family: widget.uiFont
        font.pixelSize: 11
        elide: Text.ElideRight
      }
    }

    Row {
      width: parent.width
      spacing: 10
      readonly property var items: Array.isArray(widget.cardDoc.items) ? widget.cardDoc.items : []

      Repeater {
        model: parent.items
        delegate: Column {
          required property var modelData
          width: Math.max(48, (parent.width - parent.spacing * Math.max(0, parent.items.length - 1)) / Math.max(1, parent.items.length))
          spacing: 3

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: String(modelData.label || "").toUpperCase()
            color: widget.dim
            font.family: widget.uiFont
            font.pixelSize: 10
            font.weight: Font.Medium
            font.letterSpacing: 1.0
            elide: Text.ElideRight
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: modelData.value !== undefined ? String(modelData.value) : widget.resolveBind(modelData.bind)
            color: widget.fg
            font.family: widget.uiFont
            font.pixelSize: 14
            font.weight: Font.DemiBold
            elide: Text.ElideRight
          }

          Rectangle {
            readonly property real pct: modelData.bind ? widget.resolvePct(modelData.bind) : -1
            visible: pct >= 0
            width: parent.width
            height: 4
            radius: 2
            color: Util.alpha(widget.fg, 0.14)
            Rectangle {
              width: Math.max(4, Math.round(parent.width * Math.max(0, parent.pct)))
              height: parent.height
              radius: 2
              color: widget.accent
            }
          }
        }
      }
    }
  }
}
