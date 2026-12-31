//! Unified GLES Compositor Renderer.
//!
//! Renders Wallpaper, Home Screen, LIVE Scaled/Morphed Wayland App Windows,
//! LIVE Recents Carousel, 1:1 Finger-Tracked Blurred Quick Settings Shade,
//! App Drawer, Status Bar, and Gesture Pill inside ONE single GLES frame!

use smithay::{
    backend::{
        allocator::Fourcc,
        renderer::{
            element::{
                memory::{MemoryRenderBuffer, MemoryRenderBufferRenderElement},
                surface::{render_elements_from_surface_tree, WaylandSurfaceRenderElement},
                utils::{Relocate, RelocateRenderElement, RescaleRenderElement},
                Kind,
            },
            gles::GlesRenderer,
            utils::draw_render_elements,
            Color32F, Frame, Renderer,
        },
    },
    render_elements,
    utils::{Point, Rectangle, Scale, Size, Transform},
};

use crate::state::VelaState;
use crate::theme::{build_backdrops, pixmap_bytes, LookId};
use crate::ui::UiRenderer;

render_elements! {
    pub VelaRenderElement<=GlesRenderer>;
    Surface=WaylandSurfaceRenderElement<GlesRenderer>,
    ScaledSurface=RescaleRenderElement<WaylandSurfaceRenderElement<GlesRenderer>>,
    MovedScaledSurface=RelocateRenderElement<RescaleRenderElement<WaylandSurfaceRenderElement<GlesRenderer>>>,
    Ui=MemoryRenderBufferRenderElement<GlesRenderer>,
}

pub struct CompositorRenderer {
    ui: UiRenderer,
    cached_look: Option<LookId>,
    cached_size: (i32, i32),
    cached_scale: i32,
    wallpaper_buf: Option<MemoryRenderBuffer>,
    blurred_buf: Option<MemoryRenderBuffer>,
    home_buf: Option<MemoryRenderBuffer>,
    bar_buf: Option<MemoryRenderBuffer>,
    pill_buf: Option<MemoryRenderBuffer>,
    shade_buf: Option<MemoryRenderBuffer>,
    drawer_buf: Option<MemoryRenderBuffer>,
    last_minute: i64,
}

impl CompositorRenderer {
    pub fn new() -> Self {
        Self {
            ui: UiRenderer::new(),
            cached_look: None,
            cached_size: (0, 0),
            cached_scale: 0,
            wallpaper_buf: None,
            blurred_buf: None,
            home_buf: None,
            bar_buf: None,
            pill_buf: None,
            shade_buf: None,
            drawer_buf: None,
            last_minute: -1,
        }
    }

    fn ensure_caches(&mut self, state: &mut VelaState) {
        let w = state.shell.width;
        let h = state.shell.height;
        let s = state.shell.scale.max(1);
        let phys_w = w * s;
        let phys_h = h * s;
        let minute = chrono::Local::now().timestamp() / 60;
        let look_or_size_changed = self.cached_look != Some(state.shell.look)
            || self.cached_size != (w, h)
            || self.cached_scale != s;

        if look_or_size_changed {
            let (sharp, blurred) = build_backdrops(state.shell.look, phys_w as u32, phys_h as u32);
            let sz = Size::from((phys_w, phys_h));
            self.wallpaper_buf = Some(MemoryRenderBuffer::from_slice(&sharp, Fourcc::Abgr8888, sz, s, Transform::Normal, None));
            self.blurred_buf = Some(MemoryRenderBuffer::from_slice(&blurred, Fourcc::Abgr8888, sz, s, Transform::Normal, None));
            self.cached_look = Some(state.shell.look);
            self.cached_size = (w, h);
            self.cached_scale = s;
            state.shell.dirty_ui = true;
        }

        if state.shell.dirty_ui || self.last_minute != minute || self.home_buf.is_none() {
            let sz_full = Size::from((phys_w, phys_h));
            let home_pm = self.ui.render_home(&state.shell, &state.apps);
            self.home_buf = Some(MemoryRenderBuffer::from_slice(
                pixmap_bytes(&home_pm),
                Fourcc::Abgr8888,
                sz_full,
                s,
                Transform::Normal,
                None,
            ));

            let bar_pm = self.ui.render_status_bar(&state.shell);
            self.bar_buf = Some(MemoryRenderBuffer::from_slice(
                pixmap_bytes(&bar_pm),
                Fourcc::Abgr8888,
                Size::from((phys_w, 44 * s)),
                s,
                Transform::Normal,
                None,
            ));

            let pill_pm = self.ui.render_gesture_pill_overlay(&state.shell);
            self.pill_buf = Some(MemoryRenderBuffer::from_slice(
                pixmap_bytes(&pill_pm),
                Fourcc::Abgr8888,
                Size::from((phys_w, 28 * s)),
                s,
                Transform::Normal,
                None,
            ));

            let shade_pm = self.ui.render_shade(&state.shell);
            self.shade_buf = Some(MemoryRenderBuffer::from_slice(
                pixmap_bytes(&shade_pm),
                Fourcc::Abgr8888,
                sz_full,
                s,
                Transform::Normal,
                None,
            ));

            let drawer_pm = self.ui.render_drawer(&state.shell, &state.apps);
            self.drawer_buf = Some(MemoryRenderBuffer::from_slice(
                pixmap_bytes(&drawer_pm),
                Fourcc::Abgr8888,
                sz_full,
                s,
                Transform::Normal,
                None,
            ));

            self.last_minute = minute;
            state.shell.dirty_ui = false;
        }
    }

    /// Compose ONE unified frame (note: Smithay draws `elements` front-to-back,
    /// so elements[0] is the TOPMOST layer and elements.last() is the wallpaper!).
    pub fn render_frame(
        &mut self,
        renderer: &mut GlesRenderer,
        framebuffer: &mut smithay::backend::renderer::gles::GlesTarget<'_>,
        state: &mut VelaState,
    ) -> Result<(), Box<dyn std::error::Error>> {
        self.ensure_caches(state);

        let w = state.shell.width;
        let h = state.shell.height;
        let s = state.shell.scale.max(1);
        let sf = s as f64;
        let phys_w = w * s;
        let phys_h = h * s;
        let buf_size: Size<i32, smithay::utils::Buffer> = Size::from((phys_w, phys_h));
        let phys_size: Size<i32, smithay::utils::Physical> = Size::from((phys_w, phys_h));
        let damage = Rectangle::from_size(phys_size);

        let mut elements: Vec<VelaRenderElement> = Vec::with_capacity(24);

        let shade_t = state.shell.shade_spring.value.clamp(0.0, 1.0) as f32;
        let drawer_t = state.shell.drawer_spring.value.clamp(0.0, 1.0) as f32;
        let recents_t = state.shell.recents_spring.value.clamp(0.0, 1.0) as f32;

        // 1. TOPMOST: Gesture pill over live apps (when not in shade/drawer)
        if shade_t < 0.2 && drawer_t < 0.2 && state.shell.mode == crate::shell::ShellMode::App {
            if let Some(ref pill) = self.pill_buf {
                if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
                    renderer,
                    Point::from((0.0, ((h - 28) * s) as f64)),
                    pill,
                    Some(0.95),
                    None,
                    None,
                    Kind::Unspecified,
                ) {
                    elements.push(el.into());
                }
            }
        }

        // 2. Status Bar (always legible at top)
        if let Some(ref bar) = self.bar_buf {
            if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
                renderer,
                Point::from((0.0, 0.0)),
                bar,
                Some(1.0),
                None,
                None,
                Kind::Unspecified,
            ) {
                elements.push(el.into());
            }
        }

        // 3. 1:1 Finger-Tracked Quick Settings Shade (slides down smoothly + optical blurred backdrop!)
        if shade_t > 0.01 {
            let slide_y = -((1.0 - shade_t) as f64) * 140.0 * sf;
            if let Some(ref shade) = self.shade_buf {
                if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
                    renderer,
                    Point::from((0.0, slide_y)),
                    shade,
                    Some(shade_t),
                    None,
                    None,
                    Kind::Unspecified,
                ) {
                    elements.push(el.into());
                }
            }
            if let Some(ref blur) = self.blurred_buf {
                if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
                    renderer,
                    Point::from((0.0, 0.0)),
                    blur,
                    Some((shade_t * 0.86).clamp(0.0, 0.92)),
                    None,
                    None,
                    Kind::Unspecified,
                ) {
                    elements.push(el.into());
                }
            }
        }

        // 4. 1:1 Finger-Tracked App Drawer
        if drawer_t > 0.01 {
            let slide_y = ((1.0 - drawer_t) as f64) * (h as f64 * 0.55) * sf;
            if let Some(ref drawer) = self.drawer_buf {
                if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
                    renderer,
                    Point::from((0.0, slide_y)),
                    drawer,
                    Some(drawer_t),
                    None,
                    None,
                    Kind::Unspecified,
                ) {
                    elements.push(el.into());
                }
            }
        }

        // 5. LIVE WAYLAND APP WINDOWS (morphed from icon, fullscreen, mid-gesture, OR live Recents!)
        for (idx, meta) in state.shell.app_order.iter().enumerate().rev() {
            let Some((rect, alpha)) = state.shell.current_app_rect(idx) else {
                continue;
            };
            let Some(win) = state.windows.get(&meta.id) else {
                continue;
            };

            let sx = (rect.w / (w as f64)).clamp(0.08, 1.25);
            let sy = (rect.h / ((h - 44).max(1) as f64)).clamp(0.08, 1.25);
            let scale = sx.min(sy);
            let app_y_offset = if recents_t > 0.01 || state.shell.gesture == crate::shell::ActiveGesture::HomePillUp {
                rect.y
            } else {
                rect.y + 44.0 * (1.0 - (1.0 - scale).clamp(0.0, 1.0))
            };

            let raw_elems: Vec<WaylandSurfaceRenderElement<GlesRenderer>> = render_elements_from_surface_tree(
                renderer,
                win.toplevel.wl_surface(),
                (0, 0),
                sf,
                alpha,
                Kind::Unspecified,
            );

            for elem in raw_elems {
                let scaled = RescaleRenderElement::from_element(
                    elem,
                    Point::from((0, 0)),
                    Scale::from((scale, scale)),
                );
                let placed = RelocateRenderElement::from_element(
                    scaled,
                    Point::from(((rect.x * sf).round() as i32, (app_y_offset * sf).round() as i32)),
                    Relocate::Relative,
                );
                elements.push(placed.into());
            }
        }

        // 6. Live Recents Chrome (card shadows, app badges & titles, "Clear all" pill — behind live surfaces!)
        if recents_t > 0.02 {
            let recents_pm = self.ui.render_recents_chrome(&state.shell, &state.apps);
            let recents_buf = MemoryRenderBuffer::from_slice(
                pixmap_bytes(&recents_pm),
                Fourcc::Abgr8888,
                buf_size,
                s,
                Transform::Normal,
                None,
            );
            if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
                renderer,
                Point::from((0.0, 0.0)),
                &recents_buf,
                Some(recents_t),
                None,
                None,
                Kind::Unspecified,
            ) {
                elements.push(el.into());
            }
            if let Some(ref blur) = self.blurred_buf {
                if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
                    renderer,
                    Point::from((0.0, 0.0)),
                    blur,
                    Some(recents_t * 0.72),
                    None,
                    None,
                    Kind::Unspecified,
                ) {
                    elements.push(el.into());
                }
            }
        }

        // 7. Home Screen UI (fades smoothly behind open apps / recents)
        let home_alpha = if state.shell.mode == crate::shell::ShellMode::Home && recents_t < 0.05 {
            1.0 - drawer_t * 0.65
        } else {
            (1.0 - recents_t).clamp(0.0, 1.0) * 0.25
        };
        if home_alpha > 0.02 {
            if let Some(ref home) = self.home_buf {
                if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
                    renderer,
                    Point::from((0.0, 0.0)),
                    home,
                    Some(home_alpha),
                    None,
                    None,
                    Kind::Unspecified,
                ) {
                    elements.push(el.into());
                }
            }
        }

        // 8. BOTTOM-MOST: Crisp Wallpaper
        if let Some(ref wp) = self.wallpaper_buf {
            if let Ok(el) = MemoryRenderBufferRenderElement::from_buffer(
                renderer,
                Point::from((0.0, 0.0)),
                wp,
                Some(1.0),
                None,
                None,
                Kind::Unspecified,
            ) {
                elements.push(el.into());
            }
        }

        let mut frame = renderer.render(framebuffer, phys_size, Transform::Flipped180)?;
        frame.clear(Color32F::new(0.07, 0.11, 0.16, 1.0), &[damage])?;
        draw_render_elements(&mut frame, sf, &elements, &[damage])?;
        let _ = frame.finish()?;
        Ok(())
    }
}
