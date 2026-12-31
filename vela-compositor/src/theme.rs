//! Switchable Look palettes (`android-glass`, `vela-daylight`, `vela-night`)
//! plus crisp wallpaper & multi-pass blurred backdrop generation.

use std::path::PathBuf;
use tiny_skia::{Color, Pixmap};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LookId {
    AndroidGlass,
    VelaDaylight,
    VelaNight,
}

impl LookId {
    pub fn parse(s: &str) -> Option<Self> {
        match s.trim().to_ascii_lowercase().as_str() {
            "glass" | "android-glass" => Some(Self::AndroidGlass),
            "daylight" | "vela-daylight" | "light" => Some(Self::VelaDaylight),
            "night" | "vela-night" | "dark" => Some(Self::VelaNight),
            _ => None,
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            Self::AndroidGlass => "android-glass",
            Self::VelaDaylight => "vela-daylight",
            Self::VelaNight => "vela-night",
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::AndroidGlass => "Android Glass",
            Self::VelaDaylight => "Vela Daylight",
            Self::VelaNight => "Vela Night",
        }
    }

    pub fn next(self) -> Self {
        match self {
            Self::AndroidGlass => Self::VelaDaylight,
            Self::VelaDaylight => Self::VelaNight,
            Self::VelaNight => Self::AndroidGlass,
        }
    }
}

#[derive(Debug, Clone, Copy)]
pub struct Palette {
    pub is_light: bool,
    pub bg_top: [u8; 4],
    pub bg_bottom: [u8; 4],
    pub ink: Color,
    pub ink_muted: Color,
    pub accent: Color,
    pub accent_ink: Color,
    pub surface: Color,
    pub surface_elevated: Color,
    pub surface_border: Color,
    pub pill_bg: Color,
    pub pill_border: Color,
    pub gesture_bar: Color,
    pub shade_scrim: Color,
    pub card_shadow: Color,
}

pub fn palette(look: LookId) -> Palette {
    match look {
        LookId::AndroidGlass => Palette {
            is_light: false,
            bg_top: [18, 34, 54, 255],
            bg_bottom: [10, 16, 26, 255],
            ink: Color::from_rgba8(244, 247, 252, 255),
            ink_muted: Color::from_rgba8(186, 200, 222, 220),
            accent: Color::from_rgba8(168, 199, 250, 255),
            accent_ink: Color::from_rgba8(16, 28, 48, 255),
            surface: Color::from_rgba8(20, 28, 40, 212),
            surface_elevated: Color::from_rgba8(32, 44, 62, 228),
            surface_border: Color::from_rgba8(255, 255, 255, 26),
            pill_bg: Color::from_rgba8(14, 20, 30, 165),
            pill_border: Color::from_rgba8(255, 255, 255, 32),
            gesture_bar: Color::from_rgba8(255, 255, 255, 195),
            shade_scrim: Color::from_rgba8(6, 10, 18, 160),
            card_shadow: Color::from_rgba8(0, 0, 0, 115),
        },
        LookId::VelaDaylight => Palette {
            is_light: true,
            bg_top: [236, 234, 228, 255],
            bg_bottom: [216, 212, 203, 255],
            ink: Color::from_rgba8(42, 42, 40, 255),
            ink_muted: Color::from_rgba8(98, 95, 89, 235),
            accent: Color::from_rgba8(232, 114, 28, 255),
            accent_ink: Color::from_rgba8(255, 255, 255, 255),
            surface: Color::from_rgba8(243, 242, 238, 244),
            surface_elevated: Color::from_rgba8(230, 228, 222, 248),
            surface_border: Color::from_rgba8(42, 42, 40, 24),
            pill_bg: Color::from_rgba8(245, 244, 240, 238),
            pill_border: Color::from_rgba8(42, 42, 40, 30),
            gesture_bar: Color::from_rgba8(42, 42, 40, 105),
            shade_scrim: Color::from_rgba8(215, 212, 205, 165),
            card_shadow: Color::from_rgba8(28, 26, 22, 42),
        },
        LookId::VelaNight => Palette {
            is_light: false,
            bg_top: [44, 44, 41, 255],
            bg_bottom: [24, 24, 22, 255],
            ink: Color::from_rgba8(236, 234, 228, 255),
            ink_muted: Color::from_rgba8(170, 168, 160, 225),
            accent: Color::from_rgba8(232, 114, 28, 255),
            accent_ink: Color::from_rgba8(255, 255, 255, 255),
            surface: Color::from_rgba8(38, 38, 35, 236),
            surface_elevated: Color::from_rgba8(54, 54, 50, 244),
            surface_border: Color::from_rgba8(255, 255, 255, 22),
            pill_bg: Color::from_rgba8(48, 48, 44, 220),
            pill_border: Color::from_rgba8(255, 255, 255, 26),
            gesture_bar: Color::from_rgba8(236, 234, 228, 165),
            shade_scrim: Color::from_rgba8(10, 10, 9, 175),
            card_shadow: Color::from_rgba8(0, 0, 0, 130),
        },
    }
}

/// Build crisp wallpaper RGBA (unpremultiplied) and a real Gaussian-blurred
/// backdrop for 1:1 finger-tracked Quick Settings / Drawer glass.
pub fn build_backdrops(look: LookId, width: u32, height: u32) -> (Vec<u8>, Vec<u8>) {
    if look == LookId::AndroidGlass {
        if let Some(wp_img) = load_glass_wallpaper(width, height) {
            let sharp = wp_img.to_rgba8();
            // Downsample 4x -> Gaussian blur -> upsample smoothly for real optical frosted glass
            let small_w = (width / 4).max(1);
            let small_h = (height / 4).max(1);
            let small = image::imageops::resize(
                &sharp,
                small_w,
                small_h,
                image::imageops::FilterType::Triangle,
            );
            let blurred_small = image::imageops::blur(&small, 5.5);
            let blurred = image::imageops::resize(
                &blurred_small,
                width,
                height,
                image::imageops::FilterType::Triangle,
            );
            return (sharp.into_raw(), blurred.into_raw());
        }
    }

    // Procedural warm matte gradient for Daylight / Night (or fallback)
    let pal = palette(look);
    let mut sharp = vec![0u8; (width * height * 4) as usize];
    for y in 0..height {
        let t = y as f32 / (height.max(1) as f32);
        let r = lerp_u8(pal.bg_top[0], pal.bg_bottom[0], t);
        let g = lerp_u8(pal.bg_top[1], pal.bg_bottom[1], t);
        let b = lerp_u8(pal.bg_top[2], pal.bg_bottom[2], t);
        for x in 0..width {
            let idx = ((y * width + x) * 4) as usize;
            sharp[idx] = r;
            sharp[idx + 1] = g;
            sharp[idx + 2] = b;
            sharp[idx + 3] = 255;
        }
    }
    // Slightly deeper frosted backdrop for shade
    let mut blurred = sharp.clone();
    for px in blurred.chunks_exact_mut(4) {
        if pal.is_light {
            px[0] = ((px[0] as u16 * 92) / 100) as u8;
            px[1] = ((px[1] as u16 * 92) / 100) as u8;
            px[2] = ((px[2] as u16 * 91) / 100) as u8;
        } else {
            px[0] = ((px[0] as u16 * 72) / 100) as u8;
            px[1] = ((px[1] as u16 * 72) / 100) as u8;
            px[2] = ((px[2] as u16 * 72) / 100) as u8;
        }
    }
    (sharp, blurred)
}

fn load_glass_wallpaper(width: u32, height: u32) -> Option<image::DynamicImage> {
    let home = std::env::var("HOME").unwrap_or_else(|_| "/home/oma".into());
    let candidates = [
        PathBuf::from(format!("{home}/.local/share/vela-shell/looks/android-glass/backgrounds/wallpaper.jpg")),
        PathBuf::from("/workspace/vela-shell/looks/android-glass/backgrounds/wallpaper.jpg"),
        PathBuf::from("/workspace/shell/themes/android-glass/backgrounds/alpine.jpg"),
        PathBuf::from(format!("{home}/.local/state/omarchy/current/background")),
    ];
    for path in candidates {
        if let Ok(img) = image::open(&path) {
            let resized = img.resize_to_fill(width, height, image::imageops::FilterType::Lanczos3);
            return Some(resized);
        }
    }
    None
}

fn lerp_u8(a: u8, b: u8, t: f32) -> u8 {
    (a as f32 + (b as f32 - a as f32) * t).clamp(0.0, 255.0) as u8
}

/// Convert premultiplied `tiny_skia::Pixmap` RGBA to straight RGBA or keep as
/// premultiplied (Smithay GLES expects premultiplied ABGR8888, which matches
/// tiny-skia's native byte layout `[R, G, B, A]` on little-endian ARM64!).
pub fn pixmap_bytes(pm: &Pixmap) -> &[u8] {
    pm.data()
}
