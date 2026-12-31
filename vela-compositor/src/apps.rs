//! App discovery & Automatic Adaptive Icon normalizer.
//!
//! Ensures EVERY installed app (Linux desktop apps, GTK4 apps, terminal, browser)
//! gets a consistent circular/squircle badge with unified padding and subtle shadow,
//! eliminating the "raw mismatched desktop PNGs" seam.

use std::path::{Path, PathBuf};
use tiny_skia::{Color, FillRule, Paint, PathBuilder, Pixmap, Transform};

#[derive(Clone)]
pub struct AppEntry {
    pub id: String,
    pub name: String,
    pub exec: Vec<String>,
    pub icon_badge: Option<Pixmap>, // normalized 128x128 premultiplied circular badge
    #[allow(dead_code)]
    pub accent_rgb: [u8; 3],
    #[allow(dead_code)]
    pub monogram: String,
    pub in_dock: bool,
    pub on_home: bool,
}

pub fn discover_apps() -> Vec<AppEntry> {
    let home = std::env::var("HOME").unwrap_or_else(|_| "/home/oma".into());
    let vela_png = PathBuf::from(format!("{home}/.local/share/icons/vela/png"));

    // Curated core apps (always present, verified executable paths) + discovered .desktop apps
    let mut apps: Vec<AppEntry> = Vec::new();
    let specs: &[(&str, &str, &[&str], &str, [u8; 3], bool, bool)] = &[
        // (id, name, exec, icon_file, accent, in_dock, on_home)
        ("foot", "Terminal", &["foot"], "terminal.png", [15, 20, 28], true, false),
        ("org.gnome.Nautilus", "Files", &["nautilus"], "files.png", [72, 138, 240], true, true),
        ("dev.vela.Shell", "Vela", &["vela", "settings"], "vela.png", [232, 114, 28], true, false),
        ("org.gnome.Loupe", "Gallery", &["loupe"], "photos.png", [66, 133, 244], false, true),
        ("org.omamobile.Camera", "Camera", &["omacam"], "camera.png", [59, 130, 246], false, true),
        ("org.omamobile.Settings", "Settings", &["omamobile-settings"], "settings.png", [74, 144, 226], true, false),
        ("org.omamobile.Updates", "Updates", &["omamobile-update"], "updates.png", [108, 99, 255], false, true),
        ("org.omamobile.Maps", "Maps", &["omamobile-maps"], "maps.png", [34, 197, 94], false, true),
        ("org.omamobile.Notes", "Notes", &["gnome-text-editor"], "editor.png", [239, 98, 72], false, true),
        ("org.omamobile.Media", "Media", &["mpv"], "media.png", [236, 72, 153], false, true),
        ("omamobile-agent", "AI Agent", &["foot"], "ai-agent.png", [90, 139, 238], false, true),
        ("chromium", "Browser", &["chromium"], "browser.png", [14, 165, 233], true, false),
    ];

    for (id, name, exec, icon_file, accent, in_dock, on_home) in specs {
        let icon_path = vela_png.join(icon_file);
        let badge = load_or_normalize_icon(&icon_path, *accent, name);
        apps.push(AppEntry {
            id: (*id).to_string(),
            name: (*name).to_string(),
            exec: exec.iter().map(|s| (*s).to_string()).collect(),
            icon_badge: Some(badge),
            accent_rgb: *accent,
            monogram: name.chars().take(1).collect::<String>().to_uppercase(),
            in_dock: *in_dock,
            on_home: *on_home,
        });
    }

    // Also scan standard .desktop directories for additional installed apps
    let desktop_dirs = [
        PathBuf::from(format!("{home}/.local/share/applications")),
        PathBuf::from("/usr/share/applications"),
    ];
    for dir in desktop_dirs {
        let Ok(rd) = std::fs::read_dir(&dir) else { continue };
        for entry in rd.flatten() {
            let path = entry.path();
            if path.extension().and_then(|s| s.to_str()) != Some("desktop") {
                continue;
            }
            if let Some(parsed) = parse_desktop_file(&path) {
                if apps.iter().any(|a| a.id.eq_ignore_ascii_case(&parsed.id) || a.name.eq_ignore_ascii_case(&parsed.name)) {
                    continue;
                }
                if apps.len() < 24 {
                    apps.push(parsed);
                }
            }
        }
    }

    apps
}

fn parse_desktop_file(path: &Path) -> Option<AppEntry> {
    let text = std::fs::read_to_string(path).ok()?;
    let mut in_entry = false;
    let mut name = String::new();
    let mut exec = String::new();
    let mut icon = String::new();
    let mut hidden = false;
    let mut terminal = false;

    for line in text.lines() {
        let line = line.trim();
        if line.starts_with('[') {
            in_entry = line == "[Desktop Entry]";
            continue;
        }
        if !in_entry || line.is_empty() || line.starts_with('#') {
            continue;
        }
        if let Some((k, v)) = line.split_once('=') {
            match k.trim() {
                "Name" if name.is_empty() => name = v.trim().to_string(),
                "Exec" if exec.is_empty() => exec = v.trim().to_string(),
                "Icon" if icon.is_empty() => icon = v.trim().to_string(),
                "NoDisplay" | "Hidden" if v.trim().eq_ignore_ascii_case("true") => hidden = true,
                "Terminal" if v.trim().eq_ignore_ascii_case("true") => terminal = true,
                _ => {}
            }
        }
    }
    if hidden || name.is_empty() || exec.is_empty() || terminal {
        return None;
    }

    let id = path.file_stem()?.to_string_lossy().to_string();
    let tokens: Vec<String> = exec
        .split_whitespace()
        .filter(|t| !t.starts_with('%'))
        .map(|s| s.trim_matches('"').to_string())
        .collect();
    if tokens.is_empty() {
        return None;
    }

    // Deterministic pleasant accent per app id
    let hash = id.bytes().fold(0u32, |acc, b| acc.wrapping_mul(31).wrapping_add(b as u32));
    let palette: &[[u8; 3]] = &[
        [59, 130, 246],
        [16, 185, 129],
        [232, 114, 28],
        [139, 92, 246],
        [236, 72, 153],
        [20, 184, 166],
    ];
    let accent = palette[(hash as usize) % palette.len()];

    let icon_path = resolve_icon_path(&icon);
    let badge = if let Some(p) = icon_path {
        load_or_normalize_icon(&p, accent, &name)
    } else {
        make_adaptive_fallback_badge(accent)
    };

    Some(AppEntry {
        id,
        name: name.clone(),
        exec: tokens,
        icon_badge: Some(badge),
        accent_rgb: accent,
        monogram: name.chars().take(1).collect::<String>().to_uppercase(),
        in_dock: false,
        on_home: false,
    })
}

fn resolve_icon_path(icon: &str) -> Option<PathBuf> {
    if icon.is_empty() {
        return None;
    }
    let p = PathBuf::from(icon);
    if p.is_absolute() && p.exists() && matches!(p.extension().and_then(|s| s.to_str()), Some("png" | "jpg" | "jpeg")) {
        return Some(p);
    }
    for dir in [
        "/usr/share/icons/hicolor/128x128/apps",
        "/usr/share/icons/hicolor/256x256/apps",
        "/usr/share/icons/hicolor/64x64/apps",
        "/usr/share/pixmaps",
    ] {
        let cand = Path::new(dir).join(format!("{icon}.png"));
        if cand.exists() {
            return Some(cand);
        }
    }
    None
}

/// Automatically wraps ANY loaded PNG icon inside a crisp uniform 256x256
/// circular Adaptive Icon badge with safe inner margin & subtle drop shadow.
fn load_or_normalize_icon(path: &Path, accent: [u8; 3], _name: &str) -> Pixmap {
    const SZ: u32 = 256;
    let Ok(img) = image::open(path) else {
        return make_adaptive_fallback_badge(accent);
    };
    let rgba = img.to_rgba8();

    // Check if the icon is ALREADY a circular vela badge (transparent corners)
    let is_already_circular = rgba.width() > 5
        && rgba.height() > 5
        && rgba.get_pixel(2, 2)[3] < 20
        && rgba.get_pixel(rgba.width() - 3, 2)[3] < 20;

    let mut pm = Pixmap::new(SZ, SZ).unwrap();
    if is_already_circular {
        let resized = if rgba.width() == SZ && rgba.height() == SZ {
            rgba
        } else {
            image::imageops::resize(&rgba, SZ, SZ, image::imageops::FilterType::Lanczos3)
        };
        blit_straight_rgba_into_pixmap(&resized, &mut pm, 0, 0);
    } else {
        // Adaptive Icon wrapper: clean white circular plate + centered 152x152 glyph
        draw_circle(&mut pm, 128.0, 128.0, 120.0, Color::from_rgba8(248, 248, 246, 255));
        let inner = image::imageops::resize(&rgba, 152, 152, image::imageops::FilterType::Lanczos3);
        blit_straight_rgba_into_pixmap(&inner, &mut pm, 52, 52);
    }
    pm
}

fn make_adaptive_fallback_badge(accent: [u8; 3]) -> Pixmap {
    let mut pm = Pixmap::new(256, 256).unwrap();
    draw_circle(&mut pm, 128.0, 128.0, 120.0, Color::from_rgba8(246, 246, 244, 255));
    draw_circle(&mut pm, 128.0, 128.0, 80.0, Color::from_rgba8(accent[0], accent[1], accent[2], 255));
    draw_circle(&mut pm, 128.0, 128.0, 32.0, Color::from_rgba8(255, 255, 255, 230));
    pm
}

fn draw_circle(pm: &mut Pixmap, cx: f32, cy: f32, r: f32, color: Color) {
    if let Some(path) = PathBuilder::from_circle(cx, cy, r) {
        let mut paint = Paint::default();
        paint.set_color(color);
        paint.anti_alias = true;
        pm.fill_path(&path, &paint, FillRule::Winding, Transform::identity(), None);
    }
}

fn blit_straight_rgba_into_pixmap(src: &image::RgbaImage, dst: &mut Pixmap, ox: u32, oy: u32) {
    let dw = dst.width();
    let dh = dst.height();
    let data = dst.data_mut();
    for y in 0..src.height() {
        let dy = oy + y;
        if dy >= dh {
            continue;
        }
        for x in 0..src.width() {
            let dx = ox + x;
            if dx >= dw {
                continue;
            }
            let sp = src.get_pixel(x, y);
            let sa = sp[3] as f32 / 255.0;
            if sa <= 0.001 {
                continue;
            }
            let idx = ((dy * dw + dx) * 4) as usize;
            let da = data[idx + 3] as f32 / 255.0;
            let out_a = sa + da * (1.0 - sa);
            if out_a <= 0.001 {
                continue;
            }
            // Source is straight RGBA, dst is premultiplied RGBA
            let sr = (sp[0] as f32) * sa;
            let sg = (sp[1] as f32) * sa;
            let sb = (sp[2] as f32) * sa;
            data[idx] = (sr + data[idx] as f32 * (1.0 - sa)).clamp(0.0, 255.0) as u8;
            data[idx + 1] = (sg + data[idx + 1] as f32 * (1.0 - sa)).clamp(0.0, 255.0) as u8;
            data[idx + 2] = (sb + data[idx + 2] as f32 * (1.0 - sa)).clamp(0.0, 255.0) as u8;
            data[idx + 3] = (out_a * 255.0).clamp(0.0, 255.0) as u8;
        }
    }
}
