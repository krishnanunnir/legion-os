# Vela Shell (`vela-shell`)

**Vela** is an offline, installable full-UI shell suite and touch-first customizer app for **Omamobile** (Arch Linux ARM + Quickshell). It works on any Omamobile phone or tablet without forking Omarchy or Omamobile, and lets you switch cleanly between **Vela** and **Stock Omamobile** anytime.

## What's Included

- **Full-UI `vela.*` Quickshell Plugin Suite** (zero collision with stock `omamobile.*` or `omarchy.*`):
  - `vela.bar` — Status bar with live clock format, cutout insets, and wallpaper readability scrim.
  - `vela.home` — Home grid, live label/icon sizing, and **offline declarative `vela-card-1` Cards** (`CardWidget.qml`).
  - `vela.launcher` — App drawer, compact responsive dock, search pill toggle, and dynamic Look backdrops.
  - `vela.quicksettings` — Look-aware Control Center & Notification shade (adapts cleanly to both Daylight and Dark Looks).
  - `vela.lock` — Android-16 glass lockscreen with circular frosted PIN keypad.
  - `vela.polkit` — Touch-first Cancel/Unlock Polkit auth modal.
- **Native `Vela` GUI App (`dev.vela.Shell`)** — Built with GTK4 + Libadwaita (already preinstalled on Omamobile, zero extra deps):
  - 1-tap **Looks** switcher: **Android Glass**, **Vela Daylight** (warm-grey appliance housing + signal orange), and **Vela Night** (warm charcoal + signal orange).
  - Live toggles for Home labels, Dock, Dock search pill, Drawer labels, Grid columns, Icon size, 24h clock, Battery %, Lockscreen privacy.
  - Offline **System Telemetry Card** (`vela-card-1`) placement.
  - Single-file offline **Backup & Restore** (`~/vela-backup.json`) and 1-tap **Switch to Stock Omamobile**.

## Install on Any Omamobile Device

### Zero-root User Install
```bash
./install.sh --enable
```

### Arch Linux ARM Package (`PKGBUILD`)
```bash
makepkg -si
vela enable
```

## CLI Quick Reference

```bash
vela enable                    # Activate Vela full UI (backs up stock shell.json)
vela disable                   # Restore stock Omamobile cleanly
vela settings                  # Launch Vela GUI customizer app
vela look android-glass        # Misty alpine dark glass Look
vela look vela-daylight        # Warm-grey daylight appliance Look
vela look vela-night           # Warm charcoal night appliance Look
vela backup ~/vela-backup.json # Export complete Vela setup
vela restore ~/vela-backup.json
vela status
```
