# Vela Compositor (`vela-compositor`) — v0.1

**The proper architecture for Linux Mobile**: a unified **Rust + Smithay** Wayland compositor where the Wayland server, 144 Hz damped spring-physics engine, 1:1 finger-tracked gestures, live window-to-icon morphing, live Recents carousel, automatic Adaptive Icons, and optical blurred Quick Settings live in **one single process** — eliminating the Hyprland/Niri + Quickshell + desktop-CSD seams.

## Why This Exists
Traditional Linux mobile shells (`wlr-layer-shell` on Hyprland/Niri/Phoc) cannot touch live app window textures or drive compositor-level transitions:
- Apps pop in/out with no window-to-icon morphing.
- Swiping up from the bottom pill can't shrink and drag the *real live app window* under your finger.
- Recents can't fan out live running app surfaces side-by-side.
- Desktop apps leak `-` / `□` / `×` CSD titlebars and mismatched square desktop PNG icons.

`vela-compositor` solves all four at the compositor layer:
1. **Modern Wayland Server (`smithay 0.7`)**: `wl_compositor`, `wl_shm`, `wl_seat`, `wl_data_device_manager`, `xdg_shell`, and **`XdgDecorationManagerV1` enforcing `ServerSideDecoration`** so GTK4, Qt6, and Chromium apps drop desktop titlebars natively.
2. **Unified Scene Graph**: Live `WaylandSurfaceRenderElement` app trees composite in the exact same GLES pass as Wallpaper, Home, Quick Settings, App Drawer, and Recents.
3. **Analytical Damped Spring Engine (`src/spring.rs`)**: 1 ms sub-stepped springs that preserve momentum when retargeted mid-flight.
4. **Automatic Adaptive Icon Normalizer (`src/apps.rs`)**: Wraps every installed `.desktop` app into a uniform circular badge with subtle elevation shadows.
5. **Clean Look System (`android-glass`, `vela-daylight`, `vela-night`)**: Real Gaussian-blurred backdrop glass, auto-hidden dead hardware tiles, and collapsed empty notifications.

## Build & Run (ARM64 Linux / Emulator)
```bash
cd vela-compositor
cargo test
cargo build --release

# Run nested inside an existing Wayland/X11 session or omamobile-legion-emu:
./target/release/vela-compositor --width 540 --height 864 --socket vela-0

# Control live via vela-ctl:
./target/release/vela-ctl status
./target/release/vela-ctl launch foot
./target/release/vela-ctl launch vela settings
./target/release/vela-ctl recents
./target/release/vela-ctl shade 1
./target/release/vela-ctl look daylight
./target/release/vela-ctl home
```

## Roadmap to Bare-Metal Legion Tab Gen 2 (Phase 2)
- `backend/drm.rs`: Direct DRM/KMS + `libseat` + `libinput` backend on Qualcomm Adreno 730 (Turnip) at native 144 Hz vblank + `linux-dmabuf-v1`.
- `text-input-v3` + integrated virtual keyboard overlay & `ext-session-lock-v1` glass lockscreen inside the same scene graph.
- Hardware Waydroid bridge (`KEYCODE_BACK` routing + unified Adaptive Icons + notifications).
