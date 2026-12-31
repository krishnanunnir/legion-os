# Lenovo Legion Tab Gen 2 (`TB320FC` / `asphalt`) — Slot B Bring-Up & Safety Runbook

This runbook documents the verified safety rules, dual-boot hazards, and bring-up steps for running **Legion OS (Arch Linux ARM + Omarchy/Omamobile + Mainline Linux 7.3)** on **Slot B** while keeping stock Android untouched on **Slot A**.

---

## 1. Hard Safety Rules (Read Before Touching `fastboot`)

1. **Back up `persist` FIRST**
   - From Mac/Linux via rooted ADB: `./device/asphalt/backup-persist.sh --from-adb`
   - Or directly on-device as root: `sudo ./device/asphalt/backup-persist.sh`
   - `persist` stores your tablet's factory dual-speaker impedance calibration (`tas2562`/ADSP). It is unique to your physical unit and **cannot** be restored from another tablet.
   - Store verified backups under `device/asphalt/backups/` (gitignored and excluded from `deploy-tablet.sh --delete`) PLUS an off-device copy.
2. **Android OTA on Slot A will overwrite Slot B**
   - Android uses A/B seamless updates: applying any Android system OTA on Slot A writes the new Android build directly into Slot B, wiping your Linux kernel/DTB/boot image.
   - **Rule:** Disable automatic Android system updates in Developer Options on Slot A, or re-flash all three images (`boot_b.img`, `vendor_boot_b.img`, and zeroed `dtbo_b.img`) after any Android OTA.
3. **UFS `userdata` / GPT Partitioning Warning**
   - Creating a dedicated Linux rootfs partition shrinks Android `userdata` (which wipes Android data if resized destructively). Back up your GPT table (`sgdisk --backup`) and preserve exact start sectors before editing UFS partitions.
   - Match the kernel command line `root=PARTLABEL=<label>` (upstream defaults to `PARTLABEL=ubuntu`, or your chosen Arch rootfs label).
4. **Never run raw `sudo pacman -Syu` on the tablet**
   - Omarchy ships `00-omarchy-update-guard` (`AbortOnFail`) and battery/boot-package safety checks. Always update via **`omarchy-update`** (or the **Updates** app in Legion OS).
   - Pin your hand-built kernel via `IgnorePkg` in `/etc/pacman.conf` (configured automatically by `device/asphalt/install-system.sh`).

---

## 2. Arch Linux ARM Rootfs vs Upstream Ubuntu Docs (`mkinitcpio` Bridge)

Upstream [`Lik-Msj/y700-2023-mainline-linux`](https://github.com/Lik-Msj/y700-2023-mainline-linux) documents Ubuntu + `initramfs-tools`. On **Arch Linux ARM**, build your initramfs for your custom kernel release `<KREL>` (e.g. `7.3.11-asphalt`) with **`mkinitcpio`**:

1. Place custom hooks in `/etc/mkinitcpio.conf.d/90-legion-asphalt.conf` (sorted **after** Omarchy's `00-omarchy-hooks.conf` so it isn't overwritten):
   ```text
   MODULES=(phy_qcom_qmp_ufs)
   HOOKS=(base systemd autodetect microcode modconf kms keyboard sd-vconsole block filesystems fsck)
   ```
   *(Built-in `=y` drivers like `ufs_qcom`/`ext4` do not need to be in `MODULES`. Add `sd-encrypt` before `filesystems` when using LUKS2 encryption.)*
2. Generate the initramfs for your exact hand-built `<KREL>` (do **not** rely on `mkinitcpio -P`, which targets stock `linux-aarch64`):
   ```bash
   sudo mkinitcpio -k <KREL> -g /boot/initramfs-asphalt.img
   ```
3. Before flashing Slot B, verify bootloader state & Header v4 image layout:
   ```bash
   fastboot getvar current-slot
   fastboot getvar unlocked
   unpack_bootimg --boot_img boot_b.img   # verify <= 48.9 MiB & sm8475-lenovo-asphalt.dtb
   ```
   Flash all three images (`fastboot flash boot_b boot_b.img`, `fastboot flash vendor_boot_b vendor_boot_b.img`, `fastboot flash dtbo_b dtbo_b.img`), and run `fastboot set_active b` **only after all three return `OKAY`**.

---

## 3. First-Boot Provisioning on Slot B

Once booted into Arch Linux ARM on Slot B (with Wi-Fi or USB gadget Ethernet):

```bash
# 1. System provisioning (packages, UTF-8 locale, logind/s2idle, ufw, SSH hardening, Hyprland Lua config, autorotate)
sudo ./device/asphalt/install-system.sh

# 2. User layer (plugins, android-glass theme, icons, debloat, privacy/media configs)
./scripts/apply.sh

# 3. Set your own PIN & account password (NEVER keep sandbox defaults!)
omamobile-set-pin

# 4. Run the Slot B hardware verification gate (exits non-zero on FAIL)
sudo ./device/asphalt/slot-b-verify.sh
```

---

## 4. Recovery & Switching Back to Android (Slot A)

- **USB Gadget Recovery SSH** (if Wi-Fi breaks): run `sudo ./device/asphalt/usb-gadget-ssh.sh start` (and `stop` to tear down). Connect USB-C to Mac/PC, assign `172.16.42.2/24` on the host USB Ethernet interface, and `ssh <user>@172.16.42.1`.
- **Switch back to Android (Slot A)**: hold Volume-Down + Power during boot to enter `fastboot`, then:
  ```bash
  fastboot set_active a
  fastboot reboot
  ```

---

## 5. Hardware Helpers Included in `device/asphalt/`

| Script | Purpose |
|---|---|
| `backup-persist.sh` | Binary-safe (`adb exec-out` / `dd`) dump & device-vs-local SHA-256 verification of factory `persist` partition |
| `slot-b-verify.sh` | Checks locale, Turnip, DSI modes, `qcom-battmgr`, `s2idle` + PON IRQ, thermals, ALSA UCM2, `persist` backup, sensors, V4L2, `binderfs`, `ufw`/`sshd`/`oomd` |
| `install-system.sh` | Installs packages, locale, `s2idle`/`logind`, `ufw.service`, `sshd` key-only hardening, per-SSID MAC randomization, `pacman` hook/`IgnorePkg`, `hypr-asphalt.lua`, and enabled `legion-autorotate.service` |
| `asphalt-refresh.sh` | Switch internal display DFPS refresh rate (`60`, `90`, `120`, `144` Hz) via Hyprland Lua `eval` or Niri |
| `asphalt-charge.sh` | Probe/set battery charge limit (`55..100%`) and bypass charging with read-back verification |
| `asphalt-usb-mux.sh` | Toggle side USB-C `GPIO 88` mux and GameSir G8 (`SC2150`) VCONN helper (`libgpiod` v2) |
| `asphalt-autorotate.sh` | `iio-sensor-proxy` accelerometer → Hyprland Lua / Niri rotation daemon honoring `rotation-lock` |
| `usb-gadget-ssh.sh` | Idempotent `start`/`stop`/`status` for `configfs` USB NCM Ethernet (`172.16.42.1`) |
| `setup-waydroid.sh` | Installs `omamobile-waydroid`, initializes Android image safely, and scopes `ufw` rules to `waydroid0` |
