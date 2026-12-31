# Legion OS (`TB320FC` / `asphalt`)

Personal, Android-16-inspired Linux tablet OS layer for the **Lenovo Legion Tab Gen 2 (`TB320FC` / Y700 2023)**, **built on top of [Omamobile](https://omamobile.org/)** ([`omamobile/omamobile`](https://github.com/omamobile/omamobile)), **Arch Linux ARM**, **Omarchy / Quickshell**, and **Mainline Linux 7.3**.

> **Built on Omamobile:** Everything in this repository layers cleanly on top of upstream **[Omamobile](https://omamobile.org/)** (and its `[omamobile]` / `[omarchy]` pacman repos, mobile services, OSK, sleep daemon, and Quickshell shell framework) without forking the base OS, Omarchy, or Omamobile.

## Current View (Android Glass)

### Vela Shell & Lockscreen (on Omamobile)

| Home | App Drawer | Quick Settings |
| :---: | :---: | :---: |
| ![Home - Vela Shell](docs/screenshots/vela-shell-home-glass.png) | ![App Drawer - Vela Shell](docs/screenshots/vela-shell-drawer-glass.png) | ![Quick Settings - Vela Shell](docs/screenshots/vela-shell-qs-glass.png) |

| Lockscreen · Glance | Lockscreen · PIN Pad |
| :---: | :---: |
| ![Lockscreen Glance](docs/screenshots/vela-lock-glance.png) | ![Lockscreen PIN Keypad](docs/screenshots/vela-lock-pin.png) |

### Vela Compositor (`vela-compositor` v0.1)

| Home | Quick Settings Shade |
| :---: | :---: |
| ![Home - Vela Compositor](docs/screenshots/vela-compositor-home-glass.png) | ![Quick Settings - Vela Compositor](docs/screenshots/vela-compositor-shade-glass.png) |

## Architecture (3 Clean Layers)

This repository **never forks Arch Linux, Omarchy, Omamobile, or the Linux kernel**. Upstream system packages update independently while this repo owns only your personal UI, icons, theme, debloat rules, and TB320FC hardware scripts:

1. **Hardware / Kernel (upstream):** [Lik-Msj/y700-2023-mainline-linux](https://github.com/Lik-Msj/y700-2023-mainline-linux) (vanilla Linux `7.3.x` + DTS + 11 patches, pulled on demand via `./device/asphalt/sync-kernel.sh`).
2. **Base OS & Mobile Foundation (upstream):** Arch Linux ARM + `[omarchy]` + **[Omamobile](https://omamobile.org/)** (`[omamobile]`) pacman repos. Never overwrites `~/.config/` or `~/.local/`.
3. **Your Personal Layer (this repo):**
   - `vela-compositor/` — Unified Rust + Smithay mobile Wayland compositor with 144 Hz spring physics, live gesture shrinking, live Recents, and server-side decorations ([README](vela-compositor/README.md)).
   - `vela-shell/` — Installable offline full-UI `vela.*` Quickshell plugin suite, Looks (`Android Glass`, `Vela Daylight`, `Vela Night`), offline `vela-card-1` Cards, and native GTK4/Libadwaita customizer app for Omamobile ([README](vela-shell/README.md)).
   - `shell/plugins/` — Custom QML plugins (`omamobile.bar`, `omamobile.home`, `omamobile.quicksettings`, `omamobile.launcher`, `legion.polkit`, `legion.lock`) installed as official user overrides in `~/.config/omarchy/plugins/`.
   - `shell/themes/android-glass/` — Misty alpine palette, `colors.toml`, `shell.toml`, crisp + portrait/landscape-safe blurred alpine wallpapers.
   - `shell/icons/` — Pure circular flat/two-tone Material SVG/PNG icon generator (`build-icons.py`) + source SVGs.
   - `shell/configs/` — `shell.json`, `home.json`, `quicksettings.json` (Wi-Fi-only tablet defaults; preserved across upgrades unless `--reset-configs` is passed).
   - `apps/` — `packages.list` (daily tablet apps, Turnip Vulkan, fonts, sensors, firewall) and `debloat.list` (removes Omarchy webapps, cellular-only apps, and dev clutter).
   - `device/asphalt/` — Slot B bring-up runbook (`RUNBOOK.md`), `persist` speaker calibration backup (`backup-persist.sh`), hardware verifier (`slot-b-verify.sh`), system provisioner (`install-system.sh`), 144 Hz DFPS switcher, charge-limit/bypass helper, dual USB-C/GameSir G8 mux helper, `iio-sensor-proxy` auto-rotation daemon, USB gadget recovery SSH, and Waydroid setup.
   - `emu/` — Native Apple Silicon ARM64 Docker + VNC sandbox (`540×864` portrait / `864×540` landscape) with live bind-mount for 2-second UI iteration.

## How to Edit & Update Your Config

### 1. Live 2-Second Dev Loop on Mac (VNC Emulator)

Start the ARM64 sandbox with your repo bind-mounted live:

```bash
./emu/dev.sh                  # Portrait (540x864)
./emu/dev.sh --landscape      # Landscape (864x540)
open vnc://:oma@127.0.0.1:5900   # Sandbox-only VNC password: oma
```

After saving any edit, push it live into the running VNC screen in ~2 seconds:

```bash
./emu/reload.sh --reset-configs
```

### 2. Provision & Deploy to Your Real Tablet (`TB320FC` Slot B)

Read [`device/asphalt/RUNBOOK.md`](device/asphalt/RUNBOOK.md) **before flashing Slot B** (especially `backup-persist.sh`!).

On first boot on Slot B:

```bash
sudo ./device/asphalt/install-system.sh
./scripts/apply.sh
omamobile-set-pin
./device/asphalt/slot-b-verify.sh
```

For ongoing config pushes from your Mac (preserves your customized layout/notes & safely reloads Quickshell):

```bash
./scripts/deploy-tablet.sh <user>@<tablet-ip>
```

### 3. Pull Upstream System Updates Safely

- **Base OS / Mesa / Hyprland / Quickshell:** Use **`omarchy-update`** (or the **Updates** app) — do **not** run raw `sudo pacman -Syu`, which is blocked by `00-omarchy-update-guard` and bypasses battery/kernel safety checks.
- **Upstream `TB320FC` mainline kernel:** `./device/asphalt/sync-kernel.sh`
