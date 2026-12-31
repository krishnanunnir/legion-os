import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "LockBattery.js" as Battery

// The battery on the lock, as the status bar shows it: the bar's battery
// glyph (which carries the bolt while charging, the plug when full) and the
// percentage. Read from the kernel's power supplies (LockBattery.js; a
// peripheral's Device-scope battery never counts) every 15 s while the
// display is lit, and at each wake. Nothing at all without a battery.
Item {
  id: battery

  // Polled while lit; a bump of wakeSerial reads at once.
  property bool lit: true
  property int wakeSerial: 0

  property bool present: false
  property int percent: -1
  property bool charging: false
  property bool full: false
  readonly property bool low: present && percent <= 10 && !charging

  visible: present
  implicitWidth: row.implicitWidth
  implicitHeight: row.implicitHeight

  function refresh() {
    if (supplies.running) return
    supplies.running = true
    stale.restart()
  }

  function clear() {
    present = false
    percent = -1
    charging = false
    full = false
  }

  onLitChanged: {
    if (lit) {
      refresh()
    } else {
      // Dark: the charger may go while nobody looks. Keep the level, drop
      // the bolt, so the next wake never paints a stale one; the wake's
      // reading puts it back if the charger is still there.
      charging = false
      full = false
    }
  }
  onWakeSerialChanged: refresh()
  Component.onCompleted: if (lit) refresh()

  Timer {
    interval: 15000
    repeat: true
    running: battery.lit
    onTriggered: battery.refresh()
  }

  // A reading that never comes back (a sysfs read that hangs) must not hold
  // the last state up: after the deadline the process is stopped and the
  // state cleared; the next tick or wake reads again.
  Timer {
    id: stale
    interval: 4000
    onTriggered: {
      if (!supplies.running) return
      supplies.running = false
      battery.clear()
    }
  }

  Process {
    id: supplies
    // timeout(1) ends a bash stuck on a sysfs read before the stale timer
    // would; a failed or killed run clears the state as an empty one does.
    command: ["timeout", "-k", "1", "3", "bash", "-c", Battery.COMMAND, "--", "/sys/class/power_supply"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        stale.stop()
        var s = Battery.parse(String(text || ""))
        battery.present = s.present
        battery.percent = s.percent
        battery.charging = s.charging
        battery.full = s.full
      }
    }
    onExited: function(exitCode, exitStatus) {
      stale.stop()
      if (exitCode !== 0) battery.clear()
    }
  }

  Row {
    id: row
    spacing: Style.space(6)

    Text {
      objectName: "lockBatteryIcon"
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: Battery.icon(battery.percent, battery.charging, battery.full)
      color: battery.low ? Commons.Color.lock.textError : Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Math.round(Style.font.title * 1.2)
    }

    Text {
      objectName: "lockBatteryPercent"
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: battery.percent + "%"
      color: battery.low ? Commons.Color.lock.textError : "#ffffff"
      font.family: Style.uiFont ? Style.uiFont : "Adwaita Sans"
      font.weight: Font.Medium
      font.pixelSize: 13
    }
  }
}
