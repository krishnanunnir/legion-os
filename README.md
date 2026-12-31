# Legion OS (`TB320FC` / `asphalt`)

Personal, Android-16-inspired Linux tablet OS layer for the **Lenovo Legion Tab Gen 2 (`TB320FC` / Y700 2023)**, built on top of **Arch Linux ARM**, **Omarchy / Quickshell**, **Omamobile**, and **Mainline Linux 7.3**.

## Architecture (3 Clean Layers)

This repository **never forks Arch Linux, Omarchy, or the Linux kernel**. Upstream system packages update independently while this repo owns only your personal UI, icons, theme, debloat rules, and device scripts:

1. **Hardware / Kernel (upstream):** [Lik-Msj/y700-2023-mainline-linux](https://github.com/Lik-Msj/y700-2023-mainline-linux) (vanilla Linux `7.3.x` + DTS + 11 patches, pulled on demand via `./device/asphalt/sync-kernel.sh`).
2. **Base OS & Services (upstream):** Arch Linux ARM + `[omarchy]` + `[omamobile]` pacman repos (`sudo pacman -Syu`). Never overwrites `~/.config/` or `~/.local/`.
3. **Your Personal Layer (this repo):**
   - `shell/plugins/` — Custom QML plugins (`omamobile.bar`, `omamobile.home`, `omamobile.quicksettings`, `omamobile.launcher`) installed as official Omamobile user overrides in `~/.config/omarchy/plugins/`.
   - `shell/themes/android-glass/` — Misty alpine palette, `colors.toml`, `shell.toml`, crisp + pre-blurred alpine wallpapers.
   - `shell/icons/` — Pure circular flat/two-tone Material SVG icon generator (`build-icons.py`) + source SVGs.
   - `shell/configs/` — `shell.json`, `home.json`, `quicksettings.json`.
   - `apps/debloat.list` — Removes Omarchy webapp bloat (`Basecamp`, `HEY`, `Discord`, Google webapps, `Zoom`, `WhatsApp`, `X`, `YouTube`) and cellular-only apps (`Phone`, `Messages`, `Contacts`).
   - `emu/` — Native Apple Silicon ARM64 Docker + VNC sandbox (`540×864`, 16:10 portrait) with live bind-mount for 2-second UI iteration.

## How to Edit & Update Your Config

### 1. Live 2-Second Dev Loop on Mac (VNC Emulator)

Start the ARM64 sandbox with your repo bind-mounted live:

```bash
./emu/dev.sh
open vnc://:oma@127.0.0.1:5900   # password: oma
```

Then edit any file directly in this repo on your Mac:

| What you want to tweak | File to edit |
|---|---|
| **Home screen apps / grid layout** | `shell/configs/home.json` |
| **Quick Settings tiles order** | `shell/configs/quicksettings.json` |
| **Status bar clock / transparency / idle** | `shell/configs/shell.json` |
| **Theme colors / translucency / fonts** | `shell/themes/android-glass/colors.toml` & `shell.toml` |
| **Wallpaper** | Replace `shell/themes/android-glass/backgrounds/alpine.jpg` (blurred copy regenerates on apply) |
| **App icons & names** | `shell/icons/build-icons.py` (or `shell/icons/svg/*.svg`) |
| **Bloat / hidden apps** | `apps/debloat.list` |
| **Home / Bar / Drawer / Shade QML UI** | `shell/plugins/omamobile.*/` |

After saving any edit, push it live into the running VNC screen in ~2 seconds:

```bash
./emu/reload.sh
```

### 2. Save & Deploy to Your Real Tablet (`TB320FC` Slot B)

```bash
git add -A && git commit -m "Tweak home dock spacing"
git push
```

On the tablet over SSH (or from your Mac):

```bash
./scripts/deploy-tablet.sh oma@<tablet-ip>
```

Or directly on the tablet:

```bash
cd ~/legion-os && git pull && ./scripts/apply.sh
```

### 3. Pull Upstream System Updates (Without Losing Your Config)

- **Base OS / Mesa / Hyprland / Quickshell:** `sudo pacman -Syu`
- **Upstream `TB320FC` mainline kernel:** `./device/asphalt/sync-kernel.sh`
