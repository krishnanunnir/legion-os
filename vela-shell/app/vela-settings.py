#!/usr/bin/env python3
"""Vela — Native GTK4 + Libadwaita touch-first full-UI customizer for Omamobile.
Zero network access. Controls Looks, Home grid, Dock, Drawer, offline Cards,
Status Bar, Lockscreen, Backup/Restore, and 1-tap Shell Switching."""

import json
import os
import pathlib
import shutil
import subprocess
import sys

import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gdk, Gio, GLib, Gtk

HOME = pathlib.Path(os.environ.get("HOME", "/home/oma"))
VELA_CFG = HOME / ".config/vela/vela.json"
VELA_CARDS_DIR = HOME / ".config/vela/cards"
HOME_JSON = HOME / ".config/omamobile/home.json"
SHELL_JSON = HOME / ".config/omarchy/shell.json"

DEFAULT_CONFIG = {
    "version": 1,
    "look": "android-glass",
    "home": {
        "columns": 4,
        "rows": 6,
        "showLabels": True,
        "iconSize": 54,
        "dockEnabled": True,
        "dockSearchPill": True,
    },
    "drawer": {
        "showLabels": True,
    },
    "bar": {
        "clockFormat": "HH:mm",
        "showBatteryPercent": True,
        "showCell": False,
    },
    "lock": {
        "hideNotifications": True,
    },
}

LOOKS = [
    ("android-glass", "Android Glass", "Misty alpine dark glass with sky-blue accents", ["#141E2C", "#1E344D", "#A8C7FA", "#F1F5FB"]),
    ("vela-daylight", "Vela Daylight", "Warm-grey appliance housing & signal orange", ["#E9E7E2", "#F3F2EE", "#E8721C", "#2A2A28"]),
    ("vela-night", "Vela Night", "Warm charcoal appliance dark & signal orange", ["#2A2A28", "#363632", "#E8721C", "#E9E7E2"]),
]

APPLIANCE_CSS = """
window, .background {
  background-color: #E9E7E2;
  color: #2A2A28;
}
headerbar {
  background-color: #E9E7E2;
  color: #2A2A28;
  box-shadow: none;
  border-bottom: 1px solid #C9C6BF;
}
.vela-nameplate {
  background-color: #F3F2EE;
  border: 1px solid #C9C6BF;
  border-radius: 22px;
  padding: 18px;
}
.vela-title {
  font-size: 26px;
  font-weight: 300;
  color: #2A2A28;
}
.vela-subtitle {
  font-size: 13px;
  color: #595752;
}
.vela-badge-on {
  background-color: #4E8F3A;
  color: #F3F2EE;
  border-radius: 999px;
  padding: 4px 12px;
  font-size: 11px;
  font-weight: 700;
}
.vela-badge-off {
  background-color: #D1CEC7;
  color: #2A2A28;
  border-radius: 999px;
  padding: 4px 12px;
  font-size: 11px;
  font-weight: 700;
}
.vela-look-card {
  background-color: #F3F2EE;
  border: 2px solid #C9C6BF;
  border-radius: 18px;
  padding: 14px;
}
.vela-look-card.active {
  border-color: #E8721C;
  background-color: #FFFFFF;
}
.vela-btn-primary {
  background-color: #E8721C;
  color: #FFFFFF;
  border-radius: 999px;
  padding: 10px 18px;
  font-weight: 600;
}
.vela-btn-secondary {
  background-color: #DEDBD5;
  color: #2A2A28;
  border-radius: 999px;
  padding: 10px 18px;
  font-weight: 600;
}
list.boxed-list {
  background-color: #F3F2EE;
  border: 1px solid #C9C6BF;
  border-radius: 18px;
}
switch:checked {
  background-color: #4E8F3A;
}
"""


def deep_merge(base, over):
    out = dict(base)
    for k, v in (over or {}).items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = deep_merge(out[k], v)
        else:
            out[k] = v
    return out


def load_config():
    if VELA_CFG.exists():
        try:
            return deep_merge(DEFAULT_CONFIG, json.loads(VELA_CFG.read_text()))
        except Exception:
            pass
    return deep_merge(DEFAULT_CONFIG, {})


def save_config(cfg):
    VELA_CFG.parent.mkdir(parents=True, exist_ok=True)
    tmp = VELA_CFG.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(cfg, indent=2) + "\n")
    os.replace(tmp, VELA_CFG)


def vela_is_active():
    if not SHELL_JSON.exists():
        return False
    try:
        data = json.loads(SHELL_JSON.read_text())
        return data.get("bar", {}).get("id") == "vela.bar"
    except Exception:
        return False


def find_vela_bin():
    for cand in [
        shutil.which("vela"),
        str(HOME / ".local/bin/vela"),
        "/usr/local/bin/vela",
        "/usr/bin/vela",
        str(pathlib.Path(__file__).resolve().parent.parent / "bin/vela"),
    ]:
        if cand and os.path.exists(cand):
            return cand
    return "vela"


class VelaWindow(Adw.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Vela")
        self.set_default_size(500, 820)
        self.cfg = load_config()
        self.look_buttons = {}

        self.toast_overlay = Adw.ToastOverlay()
        self.set_content(self.toast_overlay)

        toolbar_view = Adw.ToolbarView()
        self.toast_overlay.set_child(toolbar_view)

        header = Adw.HeaderBar()
        header.set_title_widget(Gtk.Label(label="Vela"))
        toolbar_view.add_top_bar(header)

        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        toolbar_view.set_content(scroll)

        clamp = Adw.Clamp(maximum_size=620, margin_top=14, margin_bottom=28, margin_start=14, margin_end=14)
        scroll.set_child(clamp)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18)
        clamp.set_child(root)

        # 1. Nameplate + Shell Active Switcher
        nameplate = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        nameplate.add_css_class("vela-nameplate")
        top_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)

        icon_path = HOME / ".local/share/icons/vela/png/vela.png"
        if icon_path.exists():
            img = Gtk.Picture.new_for_filename(str(icon_path))
            img.set_size_request(52, 52)
            top_row.append(img)

        titles = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        titles.set_hexpand(True)
        t_lbl = Gtk.Label(label="Vela Shell", xalign=0)
        t_lbl.add_css_class("vela-title")
        s_lbl = Gtk.Label(label="Offline full-UI shell for Omamobile", xalign=0)
        s_lbl.add_css_class("vela-subtitle")
        titles.append(t_lbl)
        titles.append(s_lbl)
        top_row.append(titles)

        self.status_badge = Gtk.Label()
        self.status_badge.set_valign(Gtk.Align.CENTER)
        top_row.append(self.status_badge)
        nameplate.append(top_row)

        btn_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        self.toggle_shell_btn = Gtk.Button()
        self.toggle_shell_btn.set_hexpand(True)
        self.toggle_shell_btn.add_css_class("vela-btn-primary")
        self.toggle_shell_btn.connect("clicked", self.on_toggle_shell)
        btn_row.append(self.toggle_shell_btn)

        preview_lock_btn = Gtk.Button(label="Preview Lockscreen")
        preview_lock_btn.add_css_class("vela-btn-secondary")
        preview_lock_btn.connect("clicked", self.on_preview_lock)
        btn_row.append(preview_lock_btn)
        nameplate.append(btn_row)
        root.append(nameplate)
        self._refresh_shell_badge()

        # 2. Looks Gallery (1-tap full-UI Look switch)
        looks_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        looks_hdr = Gtk.Label(label="LOOKS", xalign=0)
        looks_hdr.add_css_class("heading")
        looks_box.append(looks_hdr)

        for look_id, title, desc, swatches in LOOKS:
            btn = Gtk.Button()
            btn.add_css_class("vela-look-card")
            if self.cfg.get("look") == look_id:
                btn.add_css_class("active")

            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
            swatch_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=4)
            swatch_box.set_valign(Gtk.Align.CENTER)
            for hex_c in swatches:
                dot = Gtk.Box()
                dot.set_size_request(18, 18)
                css = Gtk.CssProvider()
                css.load_from_data(f"box {{ background-color: {hex_c}; border-radius: 9px; border: 1px solid rgba(0,0,0,0.2); }}".encode())
                dot.get_style_context().add_provider(css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
                swatch_box.append(dot)
            row.append(swatch_box)

            txt_col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            txt_col.set_hexpand(True)
            l1 = Gtk.Label(label=title, xalign=0)
            l1.add_css_class("title-4")
            l2 = Gtk.Label(label=desc, xalign=0)
            l2.add_css_class("vela-subtitle")
            txt_col.append(l1)
            txt_col.append(l2)
            row.append(txt_col)

            btn.set_child(row)
            btn.connect("clicked", self.on_select_look, look_id)
            self.look_buttons[look_id] = btn
            looks_box.append(btn)
        root.append(looks_box)

        # 3. Home & Dock
        home_group = Adw.PreferencesGroup(title="Home &amp; Dock", description="Updates live on your home screen")

        self.sw_home_labels = Adw.SwitchRow(title="Show home app labels", active=self.cfg["home"]["showLabels"])
        self.sw_home_labels.connect("notify::active", self.on_setting_changed)
        home_group.add(self.sw_home_labels)

        self.sw_dock = Adw.SwitchRow(title="Show bottom dock", active=self.cfg["home"]["dockEnabled"])
        self.sw_dock.connect("notify::active", self.on_setting_changed)
        home_group.add(self.sw_dock)

        self.sw_dock_search = Adw.SwitchRow(title="Show search pill above dock", active=self.cfg["home"]["dockSearchPill"])
        self.sw_dock_search.connect("notify::active", self.on_setting_changed)
        home_group.add(self.sw_dock_search)

        self.sw_drawer_labels = Adw.SwitchRow(title="Show app drawer labels", active=self.cfg["drawer"]["showLabels"])
        self.sw_drawer_labels.connect("notify::active", self.on_setting_changed)
        home_group.add(self.sw_drawer_labels)

        self.spin_cols = Adw.SpinRow.new_with_range(3, 6, 1)
        self.spin_cols.set_title("Home grid columns")
        self.spin_cols.set_value(self.cfg["home"]["columns"])
        self.spin_cols.connect("notify::value", self.on_grid_changed)
        home_group.add(self.spin_cols)

        self.spin_icon = Adw.SpinRow.new_with_range(44, 64, 2)
        self.spin_icon.set_title("Home icon size (px)")
        self.spin_icon.set_value(self.cfg["home"]["iconSize"])
        self.spin_icon.connect("notify::value", self.on_setting_changed)
        home_group.add(self.spin_icon)
        root.append(home_group)

        # 4. Offline Cards (vela-card-1)
        cards_group = Adw.PreferencesGroup(title="Offline Cards (vela-card-1)", description="Zero-network declarative cards placed on Home")
        add_card_row = Adw.ActionRow(title="System Telemetry Card", subtitle="Live offline Memory, Storage &amp; Uptime meter")
        add_card_btn = Gtk.Button(label="Add to Home", valign=Gtk.Align.CENTER)
        add_card_btn.add_css_class("vela-btn-secondary")
        add_card_btn.connect("clicked", self.on_add_system_card)
        add_card_row.add_suffix(add_card_btn)
        cards_group.add(add_card_row)
        root.append(cards_group)

        # 5. Status Bar & Lockscreen
        bar_group = Adw.PreferencesGroup(title="Status Bar &amp; Lockscreen")

        self.sw_24h = Adw.SwitchRow(title="24-hour clock", active=("AP" not in self.cfg["bar"]["clockFormat"]))
        self.sw_24h.connect("notify::active", self.on_bar_changed)
        bar_group.add(self.sw_24h)

        self.sw_bat_pct = Adw.SwitchRow(title="Show battery percentage", active=self.cfg["bar"]["showBatteryPercent"])
        self.sw_bat_pct.connect("notify::active", self.on_bar_changed)
        bar_group.add(self.sw_bat_pct)

        self.sw_lock_priv = Adw.SwitchRow(title="Hide notification text on lockscreen", active=self.cfg["lock"]["hideNotifications"])
        self.sw_lock_priv.connect("notify::active", self.on_lock_changed)
        bar_group.add(self.sw_lock_priv)
        root.append(bar_group)

        # 6. Backup & Restore
        backup_group = Adw.PreferencesGroup(title="Backup &amp; Restore", description="Single offline JSON file (~/.config/vela + layout)")
        b_row = Adw.ActionRow(title="Export or Restore Vela Setup", subtitle=str(HOME / "vela-backup.json"))
        b_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8, valign=Gtk.Align.CENTER)
        exp_btn = Gtk.Button(label="Backup")
        exp_btn.add_css_class("vela-btn-secondary")
        exp_btn.connect("clicked", self.on_backup)
        res_btn = Gtk.Button(label="Restore")
        res_btn.add_css_class("vela-btn-secondary")
        res_btn.connect("clicked", self.on_restore)
        b_box.append(exp_btn)
        b_box.append(res_btn)
        b_row.add_suffix(b_box)
        backup_group.add(b_row)
        root.append(backup_group)

    def toast(self, msg):
        self.toast_overlay.add_toast(Adw.Toast(title=msg, timeout=2))

    def _run_vela(self, *args):
        subprocess.Popen([find_vela_bin(), *args], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def _refresh_shell_badge(self):
        active = vela_is_active()
        self.status_badge.set_label("ACTIVE" if active else "STOCK")
        self.status_badge.remove_css_class("vela-badge-on")
        self.status_badge.remove_css_class("vela-badge-off")
        self.status_badge.add_css_class("vela-badge-on" if active else "vela-badge-off")
        self.toggle_shell_btn.set_label("Switch to Stock Omamobile" if active else "Enable Vela Shell")

    def on_toggle_shell(self, _btn):
        cmd = "disable" if vela_is_active() else "enable"
        subprocess.run([find_vela_bin(), cmd], check=False)
        self._refresh_shell_badge()
        self.toast("Switched to Stock Omamobile" if cmd == "disable" else "Vela Shell enabled!")

    def on_preview_lock(self, _btn):
        subprocess.Popen(["qs", "ipc", "-n", "-p", "/usr/share/omarchy/shell", "call", "lock", "preview"],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def on_select_look(self, _btn, look_id):
        self.cfg["look"] = look_id
        save_config(self.cfg)
        for lid, b in self.look_buttons.items():
            if lid == look_id:
                b.add_css_class("active")
            else:
                b.remove_css_class("active")
        self._run_vela("look", look_id)
        self.toast(f"Applied Look: {look_id}")

    def on_setting_changed(self, *_args):
        self.cfg["home"]["showLabels"] = self.sw_home_labels.get_active()
        self.cfg["home"]["dockEnabled"] = self.sw_dock.get_active()
        self.cfg["home"]["dockSearchPill"] = self.sw_dock_search.get_active()
        self.cfg["home"]["iconSize"] = int(self.spin_icon.get_value())
        self.cfg["drawer"]["showLabels"] = self.sw_drawer_labels.get_active()
        save_config(self.cfg)

    def on_grid_changed(self, *_args):
        cols = int(self.spin_cols.get_value())
        self.cfg["home"]["columns"] = cols
        save_config(self.cfg)
        if HOME_JSON.exists():
            try:
                hj = json.loads(HOME_JSON.read_text())
                hj.setdefault("grid", {})["columns"] = cols
                HOME_JSON.write_text(json.dumps(hj, indent=2) + "\n")
            except Exception:
                pass
        self.toast(f"Home grid set to {cols} columns")

    def on_add_system_card(self, _btn):
        if not HOME_JSON.exists():
            self.toast("No home.json found")
            return
        try:
            hj = json.loads(HOME_JSON.read_text())
            items = hj.setdefault("pages", [{"items": []}])[0].setdefault("items", [])
            if any(it.get("type") == "card" and it.get("config", {}).get("card") == "system-stats" for it in items):
                self.toast("System Card is already on Home")
                return
            items.append({
                "id": f"c{hj.get('nextId', 20)}",
                "kind": "widget",
                "type": "card",
                "x": 0,
                "y": 3,
                "w": min(4, hj.get("grid", {}).get("columns", 4)),
                "h": 1,
                "config": {"card": "system-stats"},
            })
            hj["nextId"] = hj.get("nextId", 20) + 1
            HOME_JSON.write_text(json.dumps(hj, indent=2) + "\n")
            self.toast("Added System Telemetry Card to Home!")
        except Exception as e:
            self.toast(f"Failed: {e}")

    def on_bar_changed(self, *_args):
        fmt = "HH:mm" if self.sw_24h.get_active() else "h:mm AP"
        self.cfg["bar"]["clockFormat"] = fmt
        self.cfg["bar"]["showBatteryPercent"] = self.sw_bat_pct.get_active()
        save_config(self.cfg)
        if SHELL_JSON.exists():
            try:
                sj = json.loads(SHELL_JSON.read_text())
                sj.setdefault("bar", {})["clockFormat"] = fmt
                sj["bar"]["showBatteryPercent"] = self.cfg["bar"]["showBatteryPercent"]
                SHELL_JSON.write_text(json.dumps(sj, indent=2) + "\n")
            except Exception:
                pass
        self._run_vela("reload")
        self.toast("Updated status bar")

    def on_lock_changed(self, *_args):
        hide = self.sw_lock_priv.get_active()
        self.cfg["lock"]["hideNotifications"] = hide
        save_config(self.cfg)
        for d in [HOME / ".local/state/omarchy/toggles", HOME / ".local/state/omamobile/toggles"]:
            d.mkdir(parents=True, exist_ok=True)
            p = d / "lock-hide-notification-text"
            if hide:
                p.touch()
            elif p.exists():
                p.unlink()
        self.toast("Lockscreen privacy updated")

    def on_backup(self, _btn):
        res = subprocess.run([find_vela_bin(), "backup", str(HOME / "vela-backup.json")], capture_output=True, text=True)
        self.toast("Backed up to ~/vela-backup.json" if res.returncode == 0 else "Backup failed")

    def on_restore(self, _btn):
        path = HOME / "vela-backup.json"
        if not path.exists():
            self.toast("No ~/vela-backup.json found")
            return
        res = subprocess.run([find_vela_bin(), "restore", str(path)], capture_output=True, text=True)
        self.cfg = load_config()
        self.toast("Restored ~/vela-backup.json!" if res.returncode == 0 else "Restore failed")


class VelaApp(Adw.Application):
    def __init__(self):
        super().__init__(application_id="dev.vela.Shell", flags=Gio.ApplicationFlags.NON_UNIQUE)

    def do_activate(self):
        sm = Adw.StyleManager.get_default()
        sm.set_color_scheme(Adw.ColorScheme.FORCE_LIGHT)
        css = Gtk.CssProvider()
        css.load_from_data(APPLIANCE_CSS.encode())
        Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        win = self.props.active_window or VelaWindow(self)
        win.present()


if __name__ == "__main__":
    sys.exit(VelaApp().run(sys.argv))
