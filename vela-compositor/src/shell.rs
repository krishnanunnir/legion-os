//! Unified Mobile Shell State Machine (Home, Live Apps, 1:1 Swipe-Home / Recents,
//! Quick Settings Shade, App Drawer) driven by damped spring physics.

use crate::apps::AppEntry;
use crate::spring::{RectF, Spring};
use crate::theme::LookId;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ShellMode {
    Home,
    App,
    Recents,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ActiveGesture {
    None,
    /// Dragging down from top status bar (1:1 Quick Settings shade)
    ShadePull,
    /// Dragging up from bottom gesture pill while inside an app (1:1 live app shrink/morph)
    HomePillUp,
    /// Dragging horizontally on bottom pill to scrub between live apps
    PillScrub,
    /// Dragging up on Home screen to pull up App Drawer
    DrawerPull,
    /// Dragging horizontally in Recents carousel
    RecentsScroll,
}

#[derive(Debug, Clone)]
pub struct AppWindowMeta {
    pub id: u64,
    pub app_id: String,
    pub title: String,
    /// Screen rectangle of the icon that launched this app (for icon <-> fullscreen spring morph!)
    pub launch_rect: RectF,
    /// 0.0 = morphed inside icon rect, 1.0 = fullscreen (or Recents target)
    pub open_spring: Spring,
}

#[derive(Debug, Clone, Copy)]
pub struct TileState {
    #[allow(dead_code)]
    pub id: &'static str,
    pub label: &'static str,
    pub sublabel: &'static str,
    pub active: bool,
}

#[derive(Debug, Clone, Copy)]
pub struct IconHitRect {
    pub app_index: usize,
    pub rect: RectF,
    pub in_dock: bool,
}

pub struct Shell {
    pub width: i32,
    pub height: i32,
    pub scale: i32,
    pub look: LookId,
    pub mode: ShellMode,
    pub active_app_id: Option<u64>,
    pub app_order: Vec<AppWindowMeta>,
    pub pending_launch_rect: Option<(String, RectF)>,

    // 1:1 finger-tracked spring layers (0.0 = closed, 1.0 = open)
    pub shade_spring: Spring,
    pub drawer_spring: Spring,
    pub recents_spring: Spring,
    pub recents_scroll: Spring,

    // Mid-gesture live app shrink/drag state (when dragging up from bottom pill)
    pub gesture_live_scale: f64,
    pub gesture_live_offset_x: f64,
    pub gesture_live_offset_y: f64,

    // Interactive Quick Settings states (only real/working controls — no dead "No sensor" clutter!)
    pub dnd_enabled: bool,
    pub wifi_enabled: bool,
    pub bluetooth_enabled: bool,
    pub brightness: f64, // 0.0..1.0
    #[allow(dead_code)]
    pub volume: f64,     // 0.0..1.0

    // Gesture tracking
    pub gesture: ActiveGesture,
    pub drag_start_x: f64,
    pub drag_start_y: f64,
    pub drag_last_x: f64,
    pub drag_last_y: f64,
    pub drag_vel_y: f64,
    pub pointer_x: f64,
    pub pointer_y: f64,
    pub pointer_down: bool,

    // Cached layout hit-rects for Home / Dock / Drawer
    pub home_hits: Vec<IconHitRect>,
    pub drawer_hits: Vec<IconHitRect>,

    pub next_window_id: u64,
    pub dirty_ui: bool,
}

impl Shell {
    pub fn new(width: i32, height: i32, apps: &[AppEntry]) -> Self {
        let mut s = Self {
            width,
            height,
            scale: 1,
            look: LookId::AndroidGlass,
            mode: ShellMode::Home,
            active_app_id: None,
            app_order: Vec::new(),
            pending_launch_rect: None,
            shade_spring: Spring::gentle(0.0),
            drawer_spring: Spring::gentle(0.0),
            recents_spring: Spring::expressive(0.0),
            recents_scroll: Spring::snappy(0.0),
            gesture_live_scale: 1.0,
            gesture_live_offset_x: 0.0,
            gesture_live_offset_y: 0.0,
            dnd_enabled: false,
            wifi_enabled: true,
            bluetooth_enabled: true,
            brightness: 0.78,
            volume: 0.62,
            gesture: ActiveGesture::None,
            drag_start_x: 0.0,
            drag_start_y: 0.0,
            drag_last_x: 0.0,
            drag_last_y: 0.0,
            drag_vel_y: 0.0,
            pointer_x: width as f64 / 2.0,
            pointer_y: height as f64 / 2.0,
            pointer_down: false,
            home_hits: Vec::new(),
            drawer_hits: Vec::new(),
            next_window_id: 1,
            dirty_ui: true,
        };
        s.rebuild_hit_rects(apps);
        s
    }

    pub fn resize(&mut self, width: i32, height: i32, apps: &[AppEntry]) {
        if self.width == width && self.height == height {
            return;
        }
        self.width = width.max(320);
        self.height = height.max(480);
        self.rebuild_hit_rects(apps);
        self.dirty_ui = true;
    }

    pub fn rebuild_hit_rects(&mut self, apps: &[AppEntry]) {
        self.home_hits.clear();
        self.drawer_hits.clear();

        let w = self.width as f64;
        let h = self.height as f64;

        // Dock: 5 circular icons near bottom (above gesture pill)
        let dock_apps: Vec<usize> = apps
            .iter()
            .enumerate()
            .filter(|(_, a)| a.in_dock)
            .map(|(i, _)| i)
            .take(5)
            .collect();
        let dock_icon_sz = 54.0;
        let dock_y = h - 76.0;
        if !dock_apps.is_empty() {
            let count = dock_apps.len() as f64;
            let gap = ((w - 48.0 - count * dock_icon_sz) / (count - 1.0).max(1.0)).clamp(16.0, 42.0);
            let total_w = count * dock_icon_sz + (count - 1.0) * gap;
            let start_x = (w - total_w) / 2.0;
            for (slot, &app_idx) in dock_apps.iter().enumerate() {
                let x = start_x + slot as f64 * (dock_icon_sz + gap);
                self.home_hits.push(IconHitRect {
                    app_index: app_idx,
                    rect: RectF::new(x, dock_y, dock_icon_sz, dock_icon_sz),
                    in_dock: true,
                });
            }
        }

        // Home grid: 4 columns × 2 rows cleanly positioned above search pill
        let home_apps: Vec<usize> = apps
            .iter()
            .enumerate()
            .filter(|(_, a)| a.on_home)
            .map(|(i, _)| i)
            .take(8)
            .collect();
        let cols = 4usize;
        let grid_margin = 28.0;
        let cell_w = (w - grid_margin * 2.0) / cols as f64;
        let icon_sz = 58.0;
        let row_h = 98.0;
        let rows = ((home_apps.len() + cols - 1) / cols).max(1);
        let grid_bottom = h - 152.0; // above search pill
        let grid_top = grid_bottom - rows as f64 * row_h;

        for (i, &app_idx) in home_apps.iter().enumerate() {
            let col = i % cols;
            let row = i / cols;
            let cx = grid_margin + col as f64 * cell_w + (cell_w - icon_sz) / 2.0;
            let cy = grid_top + row as f64 * row_h;
            self.home_hits.push(IconHitRect {
                app_index: app_idx,
                rect: RectF::new(cx, cy, icon_sz, icon_sz),
                in_dock: false,
            });
        }

        // Drawer grid: 4 columns × N rows
        let drawer_top = 128.0;
        for (i, _app) in apps.iter().enumerate() {
            let col = i % cols;
            let row = i / cols;
            let cx = grid_margin + col as f64 * cell_w + (cell_w - icon_sz) / 2.0;
            let cy = drawer_top + row as f64 * row_h;
            self.drawer_hits.push(IconHitRect {
                app_index: i,
                rect: RectF::new(cx, cy, icon_sz, icon_sz),
                in_dock: false,
            });
        }
    }

    pub fn step_springs(&mut self, dt: f64) -> bool {
        let mut animating = false;
        if self.gesture != ActiveGesture::ShadePull {
            animating |= self.shade_spring.step(dt);
        }
        if self.gesture != ActiveGesture::DrawerPull {
            animating |= self.drawer_spring.step(dt);
        }
        if self.gesture != ActiveGesture::HomePillUp {
            animating |= self.recents_spring.step(dt);
        }
        if self.gesture != ActiveGesture::RecentsScroll {
            animating |= self.recents_scroll.step(dt);
        }
        for app in &mut self.app_order {
            animating |= app.open_spring.step(dt);
        }
        animating
    }

    pub fn register_window(&mut self, app_id: String, title: String) -> u64 {
        let id = self.next_window_id;
        self.next_window_id += 1;

        // Match pending launch icon rect if any; otherwise default center-bottom spring origin
        let launch_rect = if let Some((_, rect)) = self.pending_launch_rect.take() {
            rect
        } else {
            RectF::new(
                self.width as f64 / 2.0 - 28.0,
                self.height as f64 - 84.0,
                56.0,
                56.0,
            )
        };

        let mut open_spring = Spring::expressive(0.0);
        open_spring.set_target(1.0);
        open_spring.impulse(2.5);

        self.app_order.push(AppWindowMeta {
            id,
            app_id,
            title,
            launch_rect,
            open_spring,
        });
        self.active_app_id = Some(id);
        self.mode = ShellMode::App;
        self.recents_spring.set_target(0.0);
        self.drawer_spring.set_target(0.0);
        self.shade_spring.set_target(0.0);
        self.gesture_live_scale = 1.0;
        self.gesture_live_offset_x = 0.0;
        self.gesture_live_offset_y = 0.0;
        self.dirty_ui = true;
        id
    }

    pub fn remove_window(&mut self, id: u64) {
        self.app_order.retain(|w| w.id != id);
        if self.active_app_id == Some(id) {
            self.active_app_id = self.app_order.last().map(|w| w.id);
            if self.active_app_id.is_none() {
                self.mode = ShellMode::Home;
                self.recents_spring.set_target(0.0);
            }
        }
        self.dirty_ui = true;
    }

    pub fn go_home(&mut self) {
        self.mode = ShellMode::Home;
        self.recents_spring.set_target(0.0);
        self.shade_spring.set_target(0.0);
        self.drawer_spring.set_target(0.0);
        self.gesture_live_scale = 1.0;
        self.gesture_live_offset_x = 0.0;
        self.gesture_live_offset_y = 0.0;
        for app in &mut self.app_order {
            app.open_spring.set_target(0.0);
        }
        self.dirty_ui = true;
    }

    pub fn open_recents(&mut self) {
        if self.app_order.is_empty() {
            self.go_home();
            return;
        }
        self.mode = ShellMode::Recents;
        self.shade_spring.set_target(0.0);
        self.drawer_spring.set_target(0.0);
        self.recents_spring.set_target(1.0);
        let focus_idx = self
            .active_app_id
            .and_then(|aid| self.app_order.iter().position(|w| w.id == aid))
            .unwrap_or(self.app_order.len().saturating_sub(1));
        self.recents_scroll.set_target(focus_idx as f64);
        for app in &mut self.app_order {
            app.open_spring.set_target(1.0);
        }
        self.gesture_live_scale = 1.0;
        self.gesture_live_offset_x = 0.0;
        self.gesture_live_offset_y = 0.0;
        self.dirty_ui = true;
    }

    pub fn focus_app(&mut self, id: u64) {
        if self.app_order.iter().any(|w| w.id == id) {
            self.active_app_id = Some(id);
            self.mode = ShellMode::App;
            self.recents_spring.set_target(0.0);
            self.shade_spring.set_target(0.0);
            self.drawer_spring.set_target(0.0);
            self.gesture_live_scale = 1.0;
            self.gesture_live_offset_x = 0.0;
            self.gesture_live_offset_y = 0.0;
            if let Some(app) = self.app_order.iter_mut().find(|w| w.id == id) {
                app.open_spring.set_target(1.0);
            }
            self.dirty_ui = true;
        }
    }

    pub fn set_look(&mut self, look: LookId) {
        if self.look != look {
            self.look = look;
            self.dirty_ui = true;
        }
    }

    /// Compute the live screen rectangle of an app window in Recents carousel
    /// matching the exact client aspect ratio `(w, h - 44)` with zero bottom gap.
    pub fn recents_card_rect(&self, index: usize) -> RectF {
        let w = self.width as f64;
        let h = self.height as f64;
        let card_scale = 0.62;
        let card_w = w * card_scale;
        let card_h = (h - 44.0).max(320.0) * card_scale;
        let stride = card_w + 26.0;
        let delta = index as f64 - self.recents_scroll.value;
        let cx = (w - card_w) / 2.0 + delta * stride;
        let cy = (h - card_h) / 2.0 + 4.0;
        RectF::new(cx, cy, card_w, card_h)
    }

    /// Compute the current live transform rectangle of a given app window,
    /// seamlessly blending between Icon Morph <-> Fullscreen <-> Mid-Gesture <-> Live Recents!
    pub fn current_app_rect(&self, idx: usize) -> Option<(RectF, f32)> {
        let meta = self.app_order.get(idx)?;
        let full = RectF::new(0.0, 0.0, self.width as f64, self.height as f64);
        let recents_t = self.recents_spring.value.clamp(0.0, 1.0);

        if recents_t > 0.01 {
            // Live Recents carousel — ALL open apps render side-by-side!
            let card = self.recents_card_rect(idx);
            let rect = RectF::lerp(full, card, recents_t);
            let alpha = if self.active_app_id == Some(meta.id) {
                1.0
            } else {
                recents_t as f32
            };
            return Some((rect, alpha));
        }

        if self.active_app_id != Some(meta.id) {
            return None;
        }

        let open_t = meta.open_spring.value.clamp(0.0, 1.05);
        if self.mode == ShellMode::Home && open_t < 0.02 {
            return None;
        }

        // Base morph from launch icon rect -> fullscreen
        let mut rect = RectF::lerp(meta.launch_rect, full, open_t);

        // Apply 1:1 finger-tracked swipe-up live shrink/translate when dragging home pill!
        if self.gesture == ActiveGesture::HomePillUp {
            let s = self.gesture_live_scale.clamp(0.38, 1.0);
            let nw = full.w * s;
            let nh = full.h * s;
            rect = RectF::new(
                (full.w - nw) / 2.0 + self.gesture_live_offset_x,
                (full.h - nh) / 2.0 + self.gesture_live_offset_y,
                nw,
                nh,
            );
        }

        let alpha = (open_t.clamp(0.0, 1.0) as f32).powf(0.5);
        Some((rect, alpha))
    }

    pub fn qs_tiles(&self) -> [TileState; 4] {
        [
            TileState {
                id: "wifi",
                label: "Wi-Fi",
                sublabel: if self.wifi_enabled { "Connected" } else { "Off" },
                active: self.wifi_enabled,
            },
            TileState {
                id: "bluetooth",
                label: "Bluetooth",
                sublabel: if self.bluetooth_enabled { "On" } else { "Off" },
                active: self.bluetooth_enabled,
            },
            TileState {
                id: "dnd",
                label: "Do Not Disturb",
                sublabel: if self.dnd_enabled { "Priority only" } else { "Off" },
                active: self.dnd_enabled,
            },
            TileState {
                id: "look",
                label: "Look",
                sublabel: self.look.label(),
                active: true,
            },
        ]
    }

    /// Returns true if the system shell owns this press (edge gesture, Home, Recents, Shade, Drawer).
    /// Returns false if the event should be forwarded directly to the focused Wayland app surface.
    pub fn handle_pointer_down(&mut self, x: f64, y: f64) -> bool {
        self.pointer_x = x;
        self.pointer_y = y;
        self.pointer_down = true;
        self.drag_start_x = x;
        self.drag_start_y = y;
        self.drag_last_x = x;
        self.drag_last_y = y;
        self.drag_vel_y = 0.0;

        let h = self.height as f64;

        // 1. Top status bar zone (y < 44px): always starts 1:1 Quick Settings pull-down
        if y < 44.0 && self.shade_spring.value < 0.5 {
            self.gesture = ActiveGesture::ShadePull;
            return true;
        }

        // 2. If Shade is open, shell owns touches
        if self.shade_spring.value > 0.15 {
            self.gesture = ActiveGesture::ShadePull;
            return true;
        }

        // 3. Bottom gesture pill zone (y > h - 38px) while in an app: 1:1 live swipe-home / recents / scrub!
        if self.mode == ShellMode::App && y > h - 38.0 {
            self.gesture = ActiveGesture::HomePillUp;
            return true;
        }

        // 4. Recents carousel
        if self.mode == ShellMode::Recents {
            self.gesture = ActiveGesture::RecentsScroll;
            return true;
        }

        // 5. Home / Drawer
        if self.mode == ShellMode::Home {
            self.gesture = ActiveGesture::DrawerPull;
            return true;
        }

        // Otherwise forward to the live Wayland app!
        self.gesture = ActiveGesture::None;
        false
    }

    /// Update 1:1 finger-tracked gesture progress during drag. Returns true if consumed by shell.
    pub fn handle_pointer_move(&mut self, x: f64, y: f64) -> bool {
        let dy_step = y - self.drag_last_y;
        self.drag_vel_y = self.drag_vel_y * 0.5 + dy_step * 0.5;
        self.drag_last_x = x;
        self.drag_last_y = y;
        self.pointer_x = x;
        self.pointer_y = y;

        if !self.pointer_down || self.gesture == ActiveGesture::None {
            return false;
        }

        let dx = x - self.drag_start_x;
        let dy = y - self.drag_start_y;
        let h = self.height as f64;
        let w = self.width as f64;

        match self.gesture {
            ActiveGesture::ShadePull => {
                let base = if self.drag_start_y < 44.0 { 0.0 } else { 1.0 };
                let progress = (base + dy / (h * 0.45)).clamp(0.0, 1.0);
                self.shade_spring.set_immediate(progress);
                self.dirty_ui = true;
                true
            }
            ActiveGesture::HomePillUp => {
                if dy.abs() < 16.0 && dx.abs() > 28.0 && self.app_order.len() > 1 {
                    self.gesture = ActiveGesture::PillScrub;
                    return true;
                }
                let lift = (-dy).clamp(0.0, h * 0.65);
                let progress = (lift / (h * 0.45)).clamp(0.0, 1.0);
                self.gesture_live_scale = 1.0 - progress * 0.42;
                self.gesture_live_offset_x = dx * 0.45;
                self.gesture_live_offset_y = -lift * 0.35;
                true
            }
            ActiveGesture::PillScrub => {
                self.gesture_live_offset_x = dx;
                true
            }
            ActiveGesture::DrawerPull => {
                let base = if self.drawer_spring.target > 0.5 { 1.0 } else { 0.0 };
                if dy.abs() > 12.0 {
                    let progress = (base - dy / (h * 0.50)).clamp(0.0, 1.0);
                    self.drawer_spring.set_immediate(progress);
                }
                true
            }
            ActiveGesture::RecentsScroll => {
                let stride = w * 0.62 + 26.0;
                let max_idx = self.app_order.len().saturating_sub(1) as f64;
                let next = (self.recents_scroll.value - (x - self.drag_last_x + dx * 0.0) / stride)
                    .clamp(-0.25, max_idx + 0.25);
                let _ = next;
                // Smooth scroll by incremental drag
                let step = (dx / stride).clamp(-2.0, 2.0);
                let base = self.recents_scroll.target;
                self.recents_scroll.set_immediate((base - step).clamp(-0.2, max_idx + 0.2));
                true
            }
            ActiveGesture::None => false,
        }
    }

    /// Resolve gesture on release -> spring settle or tap action!
    /// Returns an optional action (`ShellAction`) for the compositor main loop.
    pub fn handle_pointer_up(&mut self, x: f64, y: f64, apps: &[AppEntry]) -> ShellAction {
        self.pointer_down = false;
        let dx = x - self.drag_start_x;
        let dy = y - self.drag_start_y;
        let dist = (dx * dx + dy * dy).sqrt();
        let g = self.gesture;
        self.gesture = ActiveGesture::None;

        match g {
            ActiveGesture::ShadePull => {
                if dist < 14.0 && self.shade_spring.value > 0.5 {
                    return self.handle_shade_tap(x, y);
                }
                let open = self.shade_spring.value > 0.35 || self.drag_vel_y > 8.0;
                self.shade_spring.set_target(if open { 1.0 } else { 0.0 });
                self.dirty_ui = true;
                ShellAction::None
            }
            ActiveGesture::HomePillUp => {
                let lift = -dy;
                if lift > 90.0 && self.drag_vel_y < -6.0 {
                    // Fast flick up -> spring back into Home icon!
                    self.go_home();
                } else if lift > 110.0 {
                    // Drag & hold past threshold -> Live Recents carousel!
                    self.open_recents();
                } else {
                    // Snap back to live fullscreen app
                    self.gesture_live_scale = 1.0;
                    self.gesture_live_offset_x = 0.0;
                    self.gesture_live_offset_y = 0.0;
                }
                ShellAction::None
            }
            ActiveGesture::PillScrub => {
                self.gesture_live_offset_x = 0.0;
                if self.app_order.len() > 1 && dx.abs() > 40.0 {
                    let cur = self
                        .active_app_id
                        .and_then(|aid| self.app_order.iter().position(|w| w.id == aid))
                        .unwrap_or(0);
                    let next_idx = if dx < 0.0 {
                        (cur + 1) % self.app_order.len()
                    } else {
                        (cur + self.app_order.len() - 1) % self.app_order.len()
                    };
                    let target_id = self.app_order[next_idx].id;
                    self.focus_app(target_id);
                }
                ShellAction::None
            }
            ActiveGesture::DrawerPull => {
                if dist < 14.0 {
                    // Tap on Home or Drawer icon!
                    let list = if self.drawer_spring.value > 0.5 {
                        &self.drawer_hits
                    } else {
                        &self.home_hits
                    };
                    for hit in list {
                        if hit.rect.contains(x, y) {
                            if let Some(app) = apps.get(hit.app_index) {
                                self.pending_launch_rect = Some((app.id.clone(), hit.rect));
                                return ShellAction::LaunchApp(hit.app_index);
                            }
                        }
                    }
                    // Tap search pill opens drawer
                    let pill_rect = RectF::new(18.0, self.height as f64 - 134.0, self.width as f64 - 36.0, 44.0);
                    if self.drawer_spring.value < 0.2 && pill_rect.contains(x, y) {
                        self.drawer_spring.set_target(1.0);
                    }
                    return ShellAction::None;
                }
                let open = self.drawer_spring.value > 0.35 || self.drag_vel_y < -8.0;
                self.drawer_spring.set_target(if open { 1.0 } else { 0.0 });
                ShellAction::None
            }
            ActiveGesture::RecentsScroll => {
                if dist < 14.0 {
                    // Check "Clear all" pill near bottom
                    let clear_rect = RectF::new(
                        self.width as f64 / 2.0 - 66.0,
                        self.height as f64 - 84.0,
                        132.0,
                        40.0,
                    );
                    if clear_rect.contains(x, y) {
                        return ShellAction::CloseAllApps;
                    }
                    // Tap a live Recents card to spring it fullscreen!
                    for (idx, meta) in self.app_order.iter().enumerate() {
                        let card = self.recents_card_rect(idx);
                        if card.contains(x, y) {
                            let id = meta.id;
                            self.focus_app(id);
                            return ShellAction::None;
                        }
                    }
                    // Tap outside returns Home
                    self.go_home();
                    return ShellAction::None;
                }
                // Snap Recents scroll to nearest live app card
                let max_idx = self.app_order.len().saturating_sub(1) as f64;
                let snapped = self.recents_scroll.value.round().clamp(0.0, max_idx);
                self.recents_scroll.set_target(snapped);
                ShellAction::None
            }
            ActiveGesture::None => ShellAction::None,
        }
    }

    fn handle_shade_tap(&mut self, x: f64, y: f64) -> ShellAction {
        let w = self.width as f64;
        // 2x2 tile grid inside QS panel
        let panel_x = 16.0;
        let panel_w = w - 32.0;
        let tile_gap = 12.0;
        let tile_w = (panel_w - 32.0 - tile_gap) / 2.0;
        let tile_h = 68.0;
        let grid_y = 194.0;

        for i in 0..4 {
            let col = (i % 2) as f64;
            let row = (i / 2) as f64;
            let tx = panel_x + 16.0 + col * (tile_w + tile_gap);
            let ty = grid_y + row * (tile_h + tile_gap);
            if RectF::new(tx, ty, tile_w, tile_h).contains(x, y) {
                match i {
                    0 => self.wifi_enabled = !self.wifi_enabled,
                    1 => self.bluetooth_enabled = !self.bluetooth_enabled,
                    2 => self.dnd_enabled = !self.dnd_enabled,
                    3 => self.look = self.look.next(),
                    _ => {}
                }
                self.dirty_ui = true;
                return ShellAction::None;
            }
        }

        // Brightness slider tap
        let slider_rect = RectF::new(panel_x + 16.0, 126.0, panel_w - 32.0, 48.0);
        if slider_rect.contains(x, y) {
            self.brightness = ((x - slider_rect.x) / slider_rect.w).clamp(0.08, 1.0);
            self.dirty_ui = true;
            return ShellAction::None;
        }

        // Tap outside shade closes it smoothly
        if y > 446.0 {
            self.shade_spring.set_target(0.0);
            self.dirty_ui = true;
        }
        ShellAction::None
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ShellAction {
    None,
    LaunchApp(usize),
    CloseAllApps,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn swipe_up_pill_flick_returns_home_and_hold_opens_recents() {
        let mut sh = Shell::new(540, 864, &[]);
        sh.register_window("foot".into(), "Terminal".into());
        assert_eq!(sh.mode, ShellMode::App);

        // Slow drag up > 110px -> opens Live Recents
        assert!(sh.handle_pointer_down(270.0, 850.0));
        sh.handle_pointer_move(270.0, 710.0);
        sh.drag_vel_y = -1.0;
        sh.handle_pointer_up(270.0, 710.0, &[]);
        assert_eq!(sh.mode, ShellMode::Recents);
        assert_eq!(sh.recents_spring.target, 1.0);

        // Refocus then fast flick up -> springs Home
        let id = sh.app_order[0].id;
        sh.focus_app(id);
        assert!(sh.handle_pointer_down(270.0, 850.0));
        sh.handle_pointer_move(270.0, 740.0);
        sh.drag_vel_y = -18.0;
        sh.handle_pointer_up(270.0, 740.0, &[]);
        assert_eq!(sh.mode, ShellMode::Home);
    }
}
