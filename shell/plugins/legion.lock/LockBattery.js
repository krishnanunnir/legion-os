// The lock's battery reading, from the kernel's power supplies
// (/sys/class/power_supply). The first battery that is present and whose
// scope is not Device gives the percentage: a paired keyboard, mouse or
// game controller is a Battery supply too (hid-…-battery,
// ps-controller-battery-…), present, with scope Device, and sorts before
// the phone's gauge (max170xx_battery); the gauges set no scope, so it
// reads as empty and they count. Charging is any charger supply (Mains,
// USB, USB_C, USB_PD, Wireless) online, or that same battery, no other,
// saying Charging or Full. The charger's online flag is the truthful
// signal: a fuel gauge reports Discharging whenever the net current is
// negative, even with the charger plugged in. TCPM's tcpm-source-psy-* is
// skipped: it says a USB-C source is attached, not that anything charges
// (online on a kernel with no charger driver while the battery drains);
// where a charger driver runs, its own supply is online beside it.

// One line per supply: type, present, capacity, status, online, scope,
// tab-separated. Type and scope are read first, and a Device-scope battery
// is skipped before its capacity is read (a read that can wake a HID device).
var COMMAND = "shopt -s nullglob; for d in \"$1\"/*/; do t= sc= p= c= s= o=; " +
  "case $d in */tcpm-source-psy-*/) continue ;; esac; " +
  "read -r t 2>/dev/null < \"$d/type\"; read -r sc 2>/dev/null < \"$d/scope\"; " +
  "[ \"$t\" = Battery ] && [ \"$sc\" = Device ] && continue; " +
  "read -r p 2>/dev/null < \"$d/present\"; read -r c 2>/dev/null < \"$d/capacity\"; " +
  "read -r s 2>/dev/null < \"$d/status\"; read -r o 2>/dev/null < \"$d/online\"; " +
  "printf '%s\\t%s\\t%s\\t%s\\t%s\\t%s\\n' \"$t\" \"$p\" \"$c\" \"$s\" \"$o\" \"$sc\"; done"

var CHARGERS = ["Mains", "USB", "USB_C", "USB_PD", "Wireless"]

function parse(text) {
  var out = { present: false, percent: -1, charging: false, full: false }
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var f = lines[i].split("\t")
    if (f.length < 5) continue
    var type = f[0], present = f[1], capacity = f[2], status = f[3], online = f[4], scope = f[5] || ""
    if (type === "Battery" && present !== "0" && scope !== "Device") {
      // The first such battery is the one; its status alone says Charging or
      // Full, a peripheral's never does.
      if (!out.present && /^[0-9]+$/.test(capacity)) {
        out.present = true
        out.percent = Math.max(0, Math.min(100, parseInt(capacity, 10)))
        if (status === "Charging" || status === "Full") out.charging = true
        if (status === "Full") out.full = true
      }
    } else if (CHARGERS.indexOf(type) >= 0 && online === "1") {
      out.charging = true
    }
  }
  return out
}

// The status bar's glyphs (omamobile.bar StatusModel.batteryIcon): a battery
// at the level, with a bolt while charging, a plug when full.
function icon(percent, charging, full) {
  if (percent < 0) return ""
  if (full) return "󰂅"
  var chargingIcons = ["󰢜", "󰂆", "󰂇", "󰂈", "󰢝", "󰂉", "󰢞", "󰂊", "󰂋", "󰂅"]
  var defaultIcons = ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
  var index = Math.max(0, Math.min(9, Math.floor(percent / 10)))
  return charging ? chargingIcons[index] : defaultIcons[index]
}

if (typeof module !== "undefined") {
  module.exports = { COMMAND: COMMAND, parse: parse, icon: icon }
}
