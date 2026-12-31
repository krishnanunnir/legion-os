# Lenovo Legion Tab Gen 2 (`TB320FC` / `asphalt`) — Slot B Bring-Up

This directory connects your personal OS layer to the upstream mainline Linux kernel for `TB320FC` (Snapdragon 8+ Gen 1 / SM8475):

- **Upstream Kernel & DTS:** [Lik-Msj/y700-2023-mainline-linux](https://github.com/Lik-Msj/y700-2023-mainline-linux) (Linux `7.3.11`, 11 patches, 144 Hz DFPS, Adreno 730, UFS 3.1, Iris VPU20 encode/decode, Wi-Fi 6E, BT 5.3, dual speakers, deep sleep, dual USB-C).
- **Dual-boot safety:** Android stays untouched on **Slot A**; Legion OS boots on **Slot B** using Header v4 three-image layout (`boot_b.img`, `vendor_boot_b.img`, zeroed 4 KiB `dtbo_b.img`).

## Rules before ever flashing hardware

1. **Back up your `persist` partition first** — it holds your specific unit's factory dual-speaker impedance calibration and cannot be restored from another tablet.
2. **Never commit proprietary vendor blobs** (`vendor`, `modem`, `persist`) to Git — keep extracted blobs in `device/asphalt/blobs/` (gitignored).
3. Clone or fetch updates for the upstream kernel tree anytime with:
   ```bash
   ./device/asphalt/sync-kernel.sh
   ```
   Then follow `device/asphalt/upstream-kernel/docs/MANUAL-INSTALL.md` (and `device/asphalt/RUNBOOK.md` §2 for Arch `mkinitcpio`) to build `Image` + `sm8475-lenovo-asphalt.dtb` and flash Slot B.
