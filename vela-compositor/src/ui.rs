//! Crisp HiDPI 2D vector & typography renderer for Vela Compositor's unified shell
//! layers (Status Bar, Home, Dock, Quick Settings Shade, App Drawer, Live Recents Chrome).
//!
//! Renders cleanly at native physical pixel scale (`shell.scale`, e.g. 2x / 3x) with
//! `tiny-skia` anti-aliased paths, `ab_glyph` using system `AdwaitaSans-Regular.ttf`,
//! smooth multi-step elevation shadows, and exact area-averaged icon downsampling.

use ab_glyph::{Font, FontVec, PxScale, ScaleFont};
use chrono::Local;
use tiny_skia::{Color, FillRule, Paint, Path, PathBuilder, Pixmap, Stroke, Transform};

use crate::apps::AppEntry;
use crate::shell::Shell;
use crate::spring::RectF;
use crate::theme::{palette, Palette};

pub struct UiRenderer {
    font: Option<FontVec>,
}

impl UiRenderer {
    pub fn new() -> Self {
        let candidates = [
            "/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf",
            "/usr/share/fonts/TTF/JetBrainsMonoNerdFont-Regular.ttf",
            "/usr/share/fonts/noto/NotoSans-Regular.ttf",
            "/usr/share/fonts/gsfonts/NimbusSans-Regular.otf",
        ];
        let mut font = None;
        for path in candidates {
            if let Ok(bytes) = std::fs::read(path) {
                if let Ok(f) = FontVec::try_from_vec(bytes) {
                    font = Some(f);
                    break;
                }
            }
        }
        Self { font }
    }

    /// Render the Home Screen overlay (transparent background so wallpaper shows through).
    pub fn render_home(&self, shell: &Shell, apps: &[AppEntry]) -> Pixmap {
        let w = shell.width as f32;
        let h = shell.height as f32;
        let sc = shell.scale.max(1) as u32;
        let s = sc as f32;
        let mut pm = Pixmap::new((shell.width as u32) * sc, (shell.height as u32) * sc).unwrap();
        let pal = palette(shell.look);

        let now = Local::now();
        let time_str = now.format("%H:%M").to_string();
        let date_str = now.format("%A, %d %B").to_string().to_uppercase();

        // 1. Expressive Android-16 Clock + Date (tighter, balanced vertical rhythm)
        self.draw_text(&mut pm, s, &time_str, 30.0, 128.0, 82.0, pal.ink, !pal.is_light);
        self.draw_text(&mut pm, s, &date_str, 34.0, 162.0, 14.5, pal.ink_muted, !pal.is_light);

        // 2. Clean Consumer At-a-Glance Glass / Matte Pill (compact, purposeful — no huge dead void!)
        let card_x = 24.0;
        let card_y = 194.0;
        let card_w = w - 48.0;
        let card_h = 84.0;
        draw_shadow_rrect(&mut pm, s, card_x, card_y + 4.0, card_w, card_h, 24.0, pal.card_shadow);
        fill_rrect(&mut pm, s, card_x, card_y, card_w, card_h, 24.0, pal.surface);
        stroke_rrect(&mut pm, s, card_x, card_y, card_w, card_h, 24.0, 1.0, pal.surface_border);

        // Accent live indicator dot + compositor status
        fill_circle(&mut pm, s, card_x + 22.0, card_y + 26.0, 4.5, pal.accent);
        let status_hdr = format!("VELA COMPOSITOR  •  {}", shell.look.label().to_uppercase());
        self.draw_text(&mut pm, s, &status_hdr, card_x + 36.0, card_y + 31.0, 12.0, pal.ink_muted, false);

        let open_count = shell.app_order.len();
        let live_line = if open_count == 0 {
            "Unified Wayland Shell  •  144 Hz Spring Engine".to_string()
        } else if open_count == 1 {
            "1 live app running  •  Swipe up from pill for Recents".to_string()
        } else {
            format!("{open_count} live apps running  •  Swipe up from pill for Recents")
        };
        self.draw_text(&mut pm, s, &live_line, card_x + 20.0, card_y + 60.0, 14.5, pal.ink, false);

        // 3. Home & Dock Adaptive Icons (supersampled area-box downscaling at native HiDPI)
        for hit in &shell.home_hits {
            if let Some(app) = apps.get(hit.app_index) {
                let r = hit.rect;
                // Soft ambient shadow beneath each circular icon
                fill_circle(
                    &mut pm,
                    s,
                    (r.x + r.w / 2.0) as f32,
                    (r.y + r.h / 2.0 + 3.0) as f32,
                    (r.w / 2.0 - 0.5) as f32,
                    Color::from_rgba8(0, 0, 0, if pal.is_light { 24 } else { 58 }),
                );
                if let Some(ref badge) = app.icon_badge {
                    blit_pixmap_scaled(
                        badge,
                        &mut pm,
                        (r.x as f32 * s).round() as i32,
                        (r.y as f32 * s).round() as i32,
                        (r.w as f32 * s).round().max(1.0) as u32,
                        (r.h as f32 * s).round().max(1.0) as u32,
                    );
                }
                if !hit.in_dock {
                    let label_w = self.measure_text(&app.name, 13.0);
                    let lx = (r.x + r.w / 2.0) as f32 - label_w / 2.0;
                    let ly = (r.y + r.h + 18.0) as f32;
                    self.draw_text(&mut pm, s, &app.name, lx, ly, 13.0, pal.ink, !pal.is_light);
                }
            }
        }

        // 4. Floating Search Pill (Look-adaptive: dark glass on dark, matte warm white on Daylight!)
        let pill_x = 18.0;
        let pill_y = h - 134.0;
        let pill_w = w - 36.0;
        let pill_h = 44.0;
        fill_rrect(&mut pm, s, pill_x, pill_y, pill_w, pill_h, 22.0, pal.pill_bg);
        stroke_rrect(&mut pm, s, pill_x, pill_y, pill_w, pill_h, 22.0, 1.0, pal.pill_border);
        // Magnifier ring
        stroke_circle(&mut pm, s, pill_x + 24.0, pill_y + 21.0, 6.5, 1.8, pal.ink_muted);
        self.draw_text(&mut pm, s, "Search apps & commands", pill_x + 42.0, pill_y + 27.0, 14.5, pal.ink_muted, false);

        // 5. Gesture pill at bottom
        self.draw_gesture_pill(&mut pm, s, w, h, pal);
        pm
    }

    /// Render the Top Status Bar (always on top, transparent background, Look-adaptive ink).
    pub fn render_status_bar(&self, shell: &Shell) -> Pixmap {
        let w = shell.width as f32;
        let sc = shell.scale.max(1) as u32;
        let s = sc as f32;
        let phys_w = (shell.width as u32) * sc;
        let phys_h = 44u32 * sc;
        let mut pm = Pixmap::new(phys_w, phys_h).unwrap();
        let pal = palette(shell.look);

        // Subtle dark top gradient ONLY on dark/photo Looks
        if !pal.is_light && shell.mode == crate::shell::ShellMode::Home {
            let data = pm.data_mut();
            for y in 0..phys_h {
                let a = ((1.0 - y as f32 / phys_h as f32) * 85.0) as u8;
                for x in 0..phys_w {
                    let i = ((y * phys_w + x) * 4) as usize;
                    data[i + 3] = a;
                }
            }
        }

        let now = Local::now();
        let time_str = now.format("%H:%M").to_string();
        self.draw_text(&mut pm, s, &time_str, 20.0, 27.0, 15.0, pal.ink, !pal.is_light);

        // Right cluster: crisp vector Wi-Fi arcs + clean battery capsule
        let rx = w - 22.0;
        // Battery capsule
        stroke_rrect(&mut pm, s, rx - 24.0, 15.0, 22.0, 12.0, 3.0, 1.6, pal.ink);
        fill_rrect(&mut pm, s, rx - 21.5, 17.5, 15.0, 7.0, 1.5, pal.accent);
        fill_rrect(&mut pm, s, rx - 1.0, 18.5, 2.5, 5.0, 1.0, pal.ink);

        // Wi-Fi dot + 2 signal arcs
        let wx = rx - 44.0;
        let wifi_col = if shell.wifi_enabled { pal.ink } else { pal.ink_muted };
        fill_circle(&mut pm, s, wx, 25.0, 2.2, wifi_col);
        stroke_arc_top(&mut pm, s, wx, 25.0, 6.5, 1.7, wifi_col);
        stroke_arc_top(&mut pm, s, wx, 25.0, 11.0, 1.7, wifi_col);

        pm
    }

    /// Render the Bottom Gesture Pill overlay (shown cleanly over live apps too!).
    pub fn render_gesture_pill_overlay(&self, shell: &Shell) -> Pixmap {
        let w = shell.width as f32;
        let sc = shell.scale.max(1) as u32;
        let s = sc as f32;
        let mut pm = Pixmap::new((shell.width as u32) * sc, 28u32 * sc).unwrap();
        let pal = palette(shell.look);
        let pill_w = 128.0;
        let px = (w - pill_w) / 2.0;
        // Subtle dark halo + bright inner bar so pill reads over both light & dark apps
        fill_rrect(&mut pm, s, px - 1.5, 12.5, pill_w + 3.0, 7.0, 3.5, Color::from_rgba8(0, 0, 0, 65));
        fill_rrect(&mut pm, s, px, 14.0, pill_w, 4.5, 2.25, pal.gesture_bar);
        pm
    }

    /// Render the 1:1 Finger-Tracked Quick Settings Shade.
    /// Zero dead hardware tiles, zero giant empty Notifications box!
    pub fn render_shade(&self, shell: &Shell) -> Pixmap {
        let w = shell.width as f32;
        let h = shell.height as f32;
        let sc = shell.scale.max(1) as u32;
        let s = sc as f32;
        let mut pm = Pixmap::new((shell.width as u32) * sc, (shell.height as u32) * sc).unwrap();
        let pal = palette(shell.look);

        // Soft tinted veil
        fill_rrect(&mut pm, s, 0.0, 0.0, w, h, 0.0, pal.shade_scrim);

        let px = 16.0;
        let py = 46.0;
        let pw = w - 32.0;
        let ph = 326.0;

        // Main tactile Quick Settings card
        draw_shadow_rrect(&mut pm, s, px, py + 8.0, pw, ph, 28.0, pal.card_shadow);
        fill_rrect(&mut pm, s, px, py, pw, ph, 28.0, pal.surface);
        stroke_rrect(&mut pm, s, px, py, pw, ph, 28.0, 1.0, pal.surface_border);

        // Header: live clock + date
        let now = Local::now();
        self.draw_text(&mut pm, s, &now.format("%H:%M").to_string(), px + 22.0, py + 44.0, 30.0, pal.ink, false);
        self.draw_text(
            &mut pm,
            s,
            &now.format("%A, %d %B").to_string(),
            px + 22.0,
            py + 66.0,
            13.5,
            pal.ink_muted,
            false,
        );

        // Tactile Brightness Pill Slider (real interactive track!)
        let sx = px + 16.0;
        let sy = py + 80.0;
        let sw = pw - 32.0;
        let sh = 46.0;
        fill_rrect(&mut pm, s, sx, sy, sw, sh, 23.0, pal.surface_elevated);
        let fill_w = (sw * shell.brightness as f32).clamp(46.0, sw);
        fill_rrect(&mut pm, s, sx, sy, fill_w, sh, 23.0, pal.accent);
        let pct = format!("Brightness  {}%", (shell.brightness * 100.0).round() as i32);
        self.draw_text(&mut pm, s, &pct, sx + 18.0, sy + 28.5, 14.0, pal.accent_ink, false);

        // 2x2 Expressive Quick Tiles (ONLY real, working controls — no "No sensor" clutter!)
        let tiles = shell.qs_tiles();
        let gap = 12.0;
        let tw = (sw - gap) / 2.0;
        let th = 68.0;
        let ty0 = sy + sh + 16.0;

        for (i, tile) in tiles.iter().enumerate() {
            let col = (i % 2) as f32;
            let row = (i / 2) as f32;
            let x = sx + col * (tw + gap);
            let y = ty0 + row * (th + gap);

            let bg = if tile.active { pal.accent } else { pal.surface_elevated };
            let fg = if tile.active { pal.accent_ink } else { pal.ink };
            let sub = if tile.active {
                Color::from_rgba(fg.red(), fg.green(), fg.blue(), 0.78).unwrap_or(fg)
            } else {
                pal.ink_muted
            };

            fill_rrect(&mut pm, s, x, y, tw, th, 22.0, bg);
            fill_circle(&mut pm, s, x + 22.0, y + th / 2.0, 5.0, fg);
            self.draw_text(&mut pm, s, tile.label, x + 36.0, y + 31.0, 14.5, fg, false);
            self.draw_text(&mut pm, s, tile.sublabel, x + 36.0, y + 50.0, 12.5, sub, false);
        }

        // Handle pill inside QS card
        fill_rrect(&mut pm, s, (w - 44.0) / 2.0, py + ph - 12.0, 44.0, 4.0, 2.0, pal.ink_muted);

        // Compact collapsed Notifications pill (NOT a giant empty half-screen box!)
        let ny = py + ph + 14.0;
        let nh = 54.0;
        fill_rrect(&mut pm, s, px, ny, pw, nh, 22.0, pal.surface);
        stroke_rrect(&mut pm, s, px, ny, pw, nh, 22.0, 1.0, pal.surface_border);
        fill_circle(&mut pm, s, px + 26.0, ny + nh / 2.0, 4.5, pal.accent);
        self.draw_text(&mut pm, s, "All caught up  •  No notifications", px + 42.0, ny + 32.0, 14.0, pal.ink_muted, false);

        pm
    }

    /// Render the 1:1 Finger-Tracked App Drawer with normalized Adaptive Icons.
    pub fn render_drawer(&self, shell: &Shell, apps: &[AppEntry]) -> Pixmap {
        let w = shell.width as f32;
        let h = shell.height as f32;
        let sc = shell.scale.max(1) as u32;
        let s = sc as f32;
        let mut pm = Pixmap::new((shell.width as u32) * sc, (shell.height as u32) * sc).unwrap();
        let pal = palette(shell.look);

        fill_rrect(&mut pm, s, 0.0, 0.0, w, h, 0.0, pal.surface);

        // Drag handle + title
        fill_rrect(&mut pm, s, (w - 48.0) / 2.0, 56.0, 48.0, 4.5, 2.25, pal.ink_muted);
        self.draw_text(&mut pm, s, "All Apps", 28.0, 96.0, 22.0, pal.ink, false);

        for hit in &shell.drawer_hits {
            if let Some(app) = apps.get(hit.app_index) {
                let r = hit.rect;
                if r.y + r.h > shell.height as f64 - 24.0 {
                    continue;
                }
                if let Some(ref badge) = app.icon_badge {
                    blit_pixmap_scaled(
                        badge,
                        &mut pm,
                        (r.x as f32 * s).round() as i32,
                        (r.y as f32 * s).round() as i32,
                        (r.w as f32 * s).round().max(1.0) as u32,
                        (r.h as f32 * s).round().max(1.0) as u32,
                    );
                }
                let label_w = self.measure_text(&app.name, 12.5);
                let lx = (r.x + r.w / 2.0) as f32 - label_w / 2.0;
                let ly = (r.y + r.h + 18.0) as f32;
                self.draw_text(&mut pm, s, &app.name, lx, ly, 12.5, pal.ink, false);
            }
        }
        pm
    }

    /// Render the Live Recents Carousel backdrop, card shadows, app title headers, and "Clear all" pill.
    /// The actual LIVE running Wayland app surfaces composite right inside each card rectangle!
    pub fn render_recents_chrome(&self, shell: &Shell, apps: &[AppEntry]) -> Pixmap {
        let w = shell.width as f32;
        let h = shell.height as f32;
        let sc = shell.scale.max(1) as u32;
        let s = sc as f32;
        let mut pm = Pixmap::new((shell.width as u32) * sc, (shell.height as u32) * sc).unwrap();
        let pal = palette(shell.look);

        // Subtle atmospheric dim behind live app cards
        fill_rrect(&mut pm, s, 0.0, 0.0, w, h, 0.0, pal.shade_scrim);

        for (idx, meta) in shell.app_order.iter().enumerate() {
            let card: RectF = shell.recents_card_rect(idx);
            let x = card.x as f32;
            let y = card.y as f32;
            let cw = card.w as f32;
            let ch = card.h as f32;

            // Ambient elevation shadow & framed card backplate behind live surface
            draw_shadow_rrect(&mut pm, s, x - 4.0, y + 8.0, cw + 8.0, ch + 8.0, 22.0, pal.card_shadow);
            fill_rrect(&mut pm, s, x - 2.0, y - 2.0, cw + 4.0, ch + 4.0, 20.0, pal.surface_border);

            // Floating App Icon + Title header right above the live window card
            let header_y = y - 38.0;
            let badge = apps
                .iter()
                .find(|a| a.id.eq_ignore_ascii_case(&meta.app_id) || a.name.eq_ignore_ascii_case(&meta.title))
                .and_then(|a| a.icon_badge.as_ref());
            if let Some(b) = badge {
                blit_pixmap_scaled(
                    b,
                    &mut pm,
                    ((x + 4.0) * s).round() as i32,
                    (header_y * s).round() as i32,
                    (28.0 * s).round() as u32,
                    (28.0 * s).round() as u32,
                );
            } else {
                fill_circle(&mut pm, s, x + 18.0, header_y + 14.0, 12.0, pal.accent);
            }
            let display_title = if !meta.title.is_empty() {
                &meta.title
            } else if !meta.app_id.is_empty() {
                &meta.app_id
            } else {
                "Application"
            };
            self.draw_text(&mut pm, s, display_title, x + 40.0, header_y + 20.0, 15.0, pal.ink, !pal.is_light);
        }

        // Bottom "Clear all" tactile pill
        let bw = 132.0;
        let bh = 40.0;
        let bx = (w - bw) / 2.0;
        let by = h - 84.0;
        fill_rrect(&mut pm, s, bx, by, bw, bh, 20.0, pal.surface);
        stroke_rrect(&mut pm, s, bx, by, bw, bh, 20.0, 1.0, pal.surface_border);
        let tw = self.measure_text("Clear all", 14.0);
        self.draw_text(&mut pm, s, "Clear all", bx + (bw - tw) / 2.0, by + 25.0, 14.0, pal.ink, false);

        pm
    }

    fn draw_gesture_pill(&self, pm: &mut Pixmap, s: f32, w: f32, h: f32, pal: Palette) {
        let pw = 128.0;
        fill_rrect(pm, s, (w - pw) / 2.0, h - 12.0, pw, 4.5, 2.25, pal.gesture_bar);
    }

    fn measure_text(&self, text: &str, px: f32) -> f32 {
        let Some(ref font) = self.font else {
            return text.len() as f32 * px * 0.55;
        };
        let scaled = font.as_scaled(PxScale::from(px));
        let mut x = 0.0f32;
        let mut prev = None;
        for ch in text.chars() {
            let gid = scaled.glyph_id(ch);
            if let Some(p) = prev {
                x += scaled.kern(p, gid);
            }
            x += scaled.h_advance(gid);
            prev = Some(gid);
        }
        x
    }

    fn draw_text(
        &self,
        pm: &mut Pixmap,
        s: f32,
        text: &str,
        x: f32,
        baseline_y: f32,
        px: f32,
        color: Color,
        shadow: bool,
    ) {
        let sx = x * s;
        let sy = baseline_y * s;
        let spx = px * s;
        if shadow {
            let sh = Color::from_rgba8(0, 0, 0, 90);
            self.draw_text_raw(pm, text, sx, sy + 1.5 * s, spx, sh);
        }
        self.draw_text_raw(pm, text, sx, sy, spx, color);
    }

    fn draw_text_raw(&self, pm: &mut Pixmap, text: &str, start_x: f32, baseline_y: f32, px: f32, color: Color) {
        let Some(ref font) = self.font else {
            return;
        };
        let scaled = font.as_scaled(PxScale::from(px));
        let mut pen_x = start_x;
        let mut prev = None;

        let cr = (color.red() * 255.0) as f32;
        let cg = (color.green() * 255.0) as f32;
        let cb = (color.blue() * 255.0) as f32;
        let ca = color.alpha();

        let pw = pm.width() as i32;
        let ph = pm.height() as i32;
        let data = pm.data_mut();

        for ch in text.chars() {
            let gid = scaled.glyph_id(ch);
            if let Some(p) = prev {
                pen_x += scaled.kern(p, gid);
            }
            let glyph = gid.with_scale_and_position(PxScale::from(px), ab_glyph::point(pen_x, baseline_y));
            if let Some(outlined) = font.outline_glyph(glyph) {
                let bounds = outlined.px_bounds();
                outlined.draw(|gx, gy, cov| {
                    let a = cov * ca;
                    if a <= 0.004 {
                        return;
                    }
                    let dx = bounds.min.x as i32 + gx as i32;
                    let dy = bounds.min.y as i32 + gy as i32;
                    if dx < 0 || dy < 0 || dx >= pw || dy >= ph {
                        return;
                    }
                    let idx = ((dy * pw + dx) * 4) as usize;
                    let inv = 1.0 - a;
                    data[idx] = (cr * a + data[idx] as f32 * inv).clamp(0.0, 255.0) as u8;
                    data[idx + 1] = (cg * a + data[idx + 1] as f32 * inv).clamp(0.0, 255.0) as u8;
                    data[idx + 2] = (cb * a + data[idx + 2] as f32 * inv).clamp(0.0, 255.0) as u8;
                    let da = data[idx + 3] as f32 / 255.0;
                    let out_a = a + da * inv;
                    data[idx + 3] = (out_a * 255.0).clamp(0.0, 255.0) as u8;
                });
            }
            pen_x += scaled.h_advance(gid);
            prev = Some(gid);
        }
    }
}

fn rounded_rect_path(x: f32, y: f32, w: f32, h: f32, r: f32) -> Option<Path> {
    let r = r.min(w / 2.0).min(h / 2.0).max(0.0);
    let mut pb = PathBuilder::new();
    if r <= 0.1 {
        pb.push_rect(tiny_skia::Rect::from_xywh(x, y, w, h)?);
        return pb.finish();
    }
    let k = r * 0.5522848;
    pb.move_to(x + r, y);
    pb.line_to(x + w - r, y);
    pb.cubic_to(x + w - r + k, y, x + w, y + r - k, x + w, y + r);
    pb.line_to(x + w, y + h - r);
    pb.cubic_to(x + w, y + h - r + k, x + w - r + k, y + h, x + w - r, y + h);
    pb.line_to(x + r, y + h);
    pb.cubic_to(x + r - k, y + h, x, y + h - r + k, x, y + h - r);
    pb.line_to(x, y + r);
    pb.cubic_to(x, y + r - k, x + r - k, y, x + r, y);
    pb.close();
    pb.finish()
}

fn fill_rrect(pm: &mut Pixmap, s: f32, x: f32, y: f32, w: f32, h: f32, r: f32, color: Color) {
    if let Some(path) = rounded_rect_path(x, y, w, h, r) {
        let mut paint = Paint::default();
        paint.set_color(color);
        paint.anti_alias = true;
        pm.fill_path(&path, &paint, FillRule::Winding, Transform::from_scale(s, s), None);
    }
}

fn stroke_rrect(pm: &mut Pixmap, s: f32, x: f32, y: f32, w: f32, h: f32, r: f32, width: f32, color: Color) {
    if let Some(path) = rounded_rect_path(x, y, w, h, r) {
        let mut paint = Paint::default();
        paint.set_color(color);
        paint.anti_alias = true;
        let stroke = Stroke { width, ..Stroke::default() };
        pm.stroke_path(&path, &paint, &stroke, Transform::from_scale(s, s), None);
    }
}

/// Smooth 10-step quadratic-falloff ambient elevation shadow (eliminates coarse concentric banding).
fn draw_shadow_rrect(pm: &mut Pixmap, s: f32, x: f32, y: f32, w: f32, h: f32, r: f32, color: Color) {
    const STEPS: usize = 10;
    const MAX_EXPAND: f32 = 12.0;
    for step in (1..=STEPS).rev() {
        let t = step as f32 / STEPS as f32; // 1.0 outer -> 0.1 inner
        let expand = t * MAX_EXPAND;
        let falloff = (1.0 - t * 0.88).powi(2);
        let a = (color.alpha() * 0.14 * falloff).clamp(0.0, 0.35);
        if a <= 0.002 {
            continue;
        }
        if let Some(c) = Color::from_rgba(color.red(), color.green(), color.blue(), a) {
            fill_rrect(
                pm,
                s,
                x - expand,
                y - expand * 0.45,
                w + expand * 2.0,
                h + expand * 1.9,
                r + expand,
                c,
            );
        }
    }
}

fn fill_circle(pm: &mut Pixmap, s: f32, cx: f32, cy: f32, r: f32, color: Color) {
    if let Some(path) = PathBuilder::from_circle(cx, cy, r) {
        let mut paint = Paint::default();
        paint.set_color(color);
        paint.anti_alias = true;
        pm.fill_path(&path, &paint, FillRule::Winding, Transform::from_scale(s, s), None);
    }
}

fn stroke_circle(pm: &mut Pixmap, s: f32, cx: f32, cy: f32, r: f32, width: f32, color: Color) {
    if let Some(path) = PathBuilder::from_circle(cx, cy, r) {
        let mut paint = Paint::default();
        paint.set_color(color);
        paint.anti_alias = true;
        let stroke = Stroke { width, ..Stroke::default() };
        pm.stroke_path(&path, &paint, &stroke, Transform::from_scale(s, s), None);
    }
}

fn stroke_arc_top(pm: &mut Pixmap, s: f32, cx: f32, cy: f32, r: f32, width: f32, color: Color) {
    let mut pb = PathBuilder::new();
    let steps = 24;
    for i in 0..=steps {
        let ang = -std::f32::consts::FRAC_PI_4 * 3.0 + (i as f32 / steps as f32) * std::f32::consts::FRAC_PI_2;
        let px = cx + r * ang.cos();
        let py = cy + r * ang.sin();
        if i == 0 {
            pb.move_to(px, py);
        } else {
            pb.line_to(px, py);
        }
    }
    if let Some(path) = pb.finish() {
        let mut paint = Paint::default();
        paint.set_color(color);
        paint.anti_alias = true;
        let stroke = Stroke {
            width,
            line_cap: tiny_skia::LineCap::Round,
            ..Stroke::default()
        };
        pm.stroke_path(&path, &paint, &stroke, Transform::from_scale(s, s), None);
    }
}

/// High-quality premultiplied-alpha pixmap blit:
/// - Exact area-averaged (box) supersampling when downscaling (eliminates jagged icon rims!)
/// - Smooth bilinear filtering when upscaling or 1:1.
fn blit_pixmap_scaled(src: &Pixmap, dst: &mut Pixmap, ox: i32, oy: i32, tw: u32, th: u32) {
    if tw == 0 || th == 0 {
        return;
    }
    let sw = src.width();
    let sh = src.height();
    let dw = dst.width() as i32;
    let dh = dst.height() as i32;
    let sdata = src.data();
    let ddata = dst.data_mut();
    let scale_x = sw as f32 / tw as f32;
    let scale_y = sh as f32 / th as f32;
    let downscale = scale_x > 1.001 || scale_y > 1.001;

    for y in 0..th {
        let dy = oy + y as i32;
        if dy < 0 || dy >= dh {
            continue;
        }
        for x in 0..tw {
            let dx = ox + x as i32;
            if dx < 0 || dx >= dw {
                continue;
            }

            let (sr, sg, sb, sa_u8) = if downscale {
                let sx0 = (x as f32) * scale_x;
                let sx1 = ((x + 1) as f32) * scale_x;
                let sy0 = (y as f32) * scale_y;
                let sy1 = ((y + 1) as f32) * scale_y;

                let ix0 = (sx0.floor() as u32).min(sw - 1);
                let ix1 = ((sx1.ceil() as u32).saturating_sub(1)).min(sw - 1);
                let iy0 = (sy0.floor() as u32).min(sh - 1);
                let iy1 = ((sy1.ceil() as u32).saturating_sub(1)).min(sh - 1);

                let mut acc_r = 0.0f32;
                let mut acc_g = 0.0f32;
                let mut acc_b = 0.0f32;
                let mut acc_a = 0.0f32;
                let mut acc_w = 0.0f32;

                for iy in iy0..=iy1 {
                    let wy = ((iy as f32 + 1.0).min(sy1) - (iy as f32).max(sy0)).max(0.0);
                    if wy <= 0.0 {
                        continue;
                    }
                    for ix in ix0..=ix1 {
                        let wx = ((ix as f32 + 1.0).min(sx1) - (ix as f32).max(sx0)).max(0.0);
                        let w = wx * wy;
                        if w <= 0.0 {
                            continue;
                        }
                        let si = ((iy * sw + ix) * 4) as usize;
                        acc_r += sdata[si] as f32 * w;
                        acc_g += sdata[si + 1] as f32 * w;
                        acc_b += sdata[si + 2] as f32 * w;
                        acc_a += sdata[si + 3] as f32 * w;
                        acc_w += w;
                    }
                }
                if acc_w > 0.0 {
                    (acc_r / acc_w, acc_g / acc_w, acc_b / acc_w, acc_a / acc_w)
                } else {
                    (0.0, 0.0, 0.0, 0.0)
                }
            } else {
                // Bilinear sample for 1:1 or upscaling
                let fx = ((x as f32 + 0.5) * scale_x - 0.5).clamp(0.0, (sw - 1) as f32);
                let fy = ((y as f32 + 0.5) * scale_y - 0.5).clamp(0.0, (sh - 1) as f32);
                let x0 = fx.floor() as u32;
                let y0 = fy.floor() as u32;
                let x1 = (x0 + 1).min(sw - 1);
                let y1 = (y0 + 1).min(sh - 1);
                let tx = fx - x0 as f32;
                let ty = fy - y0 as f32;

                let sample = |px: u32, py: u32| -> [f32; 4] {
                    let i = ((py * sw + px) * 4) as usize;
                    [
                        sdata[i] as f32,
                        sdata[i + 1] as f32,
                        sdata[i + 2] as f32,
                        sdata[i + 3] as f32,
                    ]
                };
                let c00 = sample(x0, y0);
                let c10 = sample(x1, y0);
                let c01 = sample(x0, y1);
                let c11 = sample(x1, y1);
                let w00 = (1.0 - tx) * (1.0 - ty);
                let w10 = tx * (1.0 - ty);
                let w01 = (1.0 - tx) * ty;
                let w11 = tx * ty;
                (
                    c00[0] * w00 + c10[0] * w10 + c01[0] * w01 + c11[0] * w11,
                    c00[1] * w00 + c10[1] * w10 + c01[1] * w01 + c11[1] * w11,
                    c00[2] * w00 + c10[2] * w10 + c01[2] * w01 + c11[2] * w11,
                    c00[3] * w00 + c10[3] * w10 + c01[3] * w01 + c11[3] * w11,
                )
            };

            let sa = sa_u8 / 255.0;
            if sa <= 0.002 {
                continue;
            }
            let di = ((dy * dw + dx) * 4) as usize;
            let inv = 1.0 - sa;
            ddata[di] = (sr + ddata[di] as f32 * inv).clamp(0.0, 255.0) as u8;
            ddata[di + 1] = (sg + ddata[di + 1] as f32 * inv).clamp(0.0, 255.0) as u8;
            ddata[di + 2] = (sb + ddata[di + 2] as f32 * inv).clamp(0.0, 255.0) as u8;
            let da = ddata[di + 3] as f32 / 255.0;
            ddata[di + 3] = ((sa + da * inv) * 255.0).clamp(0.0, 255.0) as u8;
        }
    }
}
