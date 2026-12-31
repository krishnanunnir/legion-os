# Lenovo Legion Tab Gen 2 (`TB320FC` / `asphalt`) — Slot B Bring-Up & Safety Runbook

This runbook documents the verified safety rules, dual-boot hazards, and bring-up steps for running **Legion OS (Arch Linux ARM + Omarchy/Omamobile + Mainline Linux 7.3)** on **Slot B** while keeping stock Android untouched on **Slot A**.

---

## 1. Hard Safety Rules (Read Before Touching `fastboot`)

1. **Back up `persist` FIRST (`./device/asphalt/backup-persist.sh`)**
   - `persist` stores your tablet's factory dual-speaker impedance calibration (`tas2562`/ADSP). It is unique to your physical unit and **cannot** be restored from another tablet.
   - Store verified backups under `device/asphalt/backups/` (gitignored and excluded from `deploy-tablet.sh --delete`) PLUS an off-device copy.
2. **Android OTA on Slot A will overwrite Slot B**
   - Android uses A/B seamless updates: applying any Android system OTA on Slot A writes the new Android build directly into Slot B, wiping your Linux kernel/DTB/boot image.
   - **Rule:** Disable automatic Android system updates in Developer Options on Slot A, or re-flash `boot_b.img` / `vendor_boot_b.img` after any Android OTA.
3. **UFS `userdata` / GPT Partitioning Warning**
   - Creating a dedicated Linux rootfs partition shrinks Android `userdata` (which wipes Android data if resized destructively). Back up your GPT table (`sgdisk --backup`) and preserve exact start sectors before editing UFS partitions.
4. **Never run raw `sudo pacman -Syu` on the tablet**
   - Omarchy ships `00-omarchy-update-guard` (`AbortOnFail`) and battery/boot-package safety checks. Always update via **`omarchy-update`** (or the **Updates** app in Legion OS).
   - Pin your hand-built kernel via `IgnorePkg` in `/etc/pacman.conf` (configured automatically by `device/asphalt/install-system.sh`).

---

## 2. Arch Linux ARM Rootfs vs Upstream Ubuntu Docs (`mkinitcpio` Bridge)

Upstream [`Lik-Msj/y700-2023-mainline-linux`](https://github.com/Lik-Msj/y700-2023-mainline-linux) documents Ubuntu + `initramfs-tools`. On **Arch Linux ARM**, build your initramfs with **`mkinitcpio`**:

1. Ensure `/etc/mkinitcpio.conf` includes the UFS + Qualcomm modules required before root mount:
   ```text
   MODULES=(ufshcd_core ufshcd_pltfrm ufs_qcom phy_qcom_qmp_ufs ext4)
   HOOKS=(base systemd autodetect microcode modconf kms keyboard sd-vconsole block filesystems fsck)
   ```
   *(Add `sd-encrypt` before `filesystems` when using LUKS2 userdata encryption — strongly recommended for daily use!)*
2. Regenerate initramfs: `sudo mkinitcpio -P`
3. Verify boot image Header v4 layout before flashing Slot B:
   - `boot_b.img` (≤ 48.9 MiB) + `vendor_boot_b.img` + zeroed 4 KiB `dtbo_b.img`.
   - Always inspect with `unpack_bootimg --boot_img boot_b.img` and confirm your unit's stock offsets & `sm8475-lenovo-asphalt.dtb` match before `fastboot flash boot_b`.

---

## 3. First-Boot Provisioning on Slot B

Once booted into Arch Linux ARM on Slot B (with Wi-Fi or USB gadget Ethernet):

```bash
# 1. System provisioning (packages, UTF-8 locale, logind/s2idle, ufw, SSH hardening, Hyprland asphalt.conf, autorotate)
sudo ./device/asphalt/install-system.sh

# 2. User layer (plugins, android-glass theme, icons, debloat, privacy/media configs)
./scripts/apply.sh

# 3. Set your own PIN & account password (NEVER keep sandbox defaults!)
omamobile-set-pin

# 4. Run the full Slot B hardware verification gate
./device/asphalt/slot-b-verify.sh
```

---

## 4. Recovery & Switching Back to Android (Slot A)

- **USB Gadget Recovery SSH** (if Wi-Fi breaks): run `sudo ./device/asphalt/usb-gadget-ssh.sh` (or enable `legion-usb-gadget.service`). Connect USB-C to Mac/PC, assign `172.16.42.2/24` on the host USB Ethernet interface, and `ssh <user>@172.16.42.1`.
- **Switch back to Android (Slot A)**: hold Volume-Down + Power during boot to enter `fastboot`, then:
  ```bash
  fastboot set_active a
  fastboot reboot
  ```

---

## 5. Hardware Helpers Included in `device/asphalt/`

| Script | Purpose |
|---|---|
| `backup-persist.sh` | Dumps & SHA-256 verifies factory `persist` speaker calibration partition |
| `slot-b-verify.sh` | Checks kernel/DTB, speakers/UCM, `s2idle` + PON IRQ, thermals, `qcom-battmgr`, Turnip, 144 Hz DFPS, `iio-sensor-proxy`, Waydroid, `ufw`/`sshd`/`oomd` |
| `install-system.sh` | Installs packages, locale, `s2idle`/`logind`, `ufw`, SSH hardening, per-SSID MAC randomization, `pacman` hook/`IgnorePkg`, `hypr-asphalt.conf`, and `legion-autorotate.service` |
| `asphalt-refresh.sh` | Switch display DFPS refresh rate (`60`, `90`, `120`, `144` Hz) |
| `asphalt-charge.sh` | Probe/set battery charge limit (e.g., `80%`) and bypass charging when supported by `qcom-battmgr` |
| `asphalt-usb-mux.sh` | Toggle side USB-C `GPIO 88` mux and GameSir G8 (`SC2150`) VCONN helper |
| `asphalt-autorotate.sh` | `iio-sensor-proxy` accelerometer → Hyprland/Niri rotation daemon honoring `rotation-lock` |
| `usb-gadget-ssh.sh` | Brings up `configfs` USB NCM Ethernet (`172.16.42.1`) for offline SSH recovery |
| `setup-waydroid.sh` | Configures ARM64 Waydroid + Turnip + shared storage + `ufw` forwarding |
