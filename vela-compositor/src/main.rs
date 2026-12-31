//! Vela Compositor — Unified Mobile Wayland Compositor + 144Hz Spring Engine + Shell.
//!
//! One single process owns the Wayland display (`vela-0`), XdgShell + XdgDecoration
//! (forcing ServerSideDecoration so GTK4/Qt/Chromium drop desktop titlebars),
//! 1:1 finger-tracked gestures, live window-to-icon spring morphing, live Recents
//! carousel, Adaptive Icons, and optical blurred Quick Settings.

mod apps;
mod ipc;
mod render;
mod shell;
mod spring;
mod state;
mod theme;
mod ui;

use std::sync::Arc;
use std::time::{Duration, Instant};

use ::winit::platform::pump_events::PumpStatus;
use ::winit::window::WindowAttributes;
use smithay::{
    backend::{
        input::{
            AbsolutePositionEvent, ButtonState, InputEvent, KeyboardKeyEvent, PointerButtonEvent,
        },
        renderer::gles::GlesRenderer,
        winit::{self, WinitEvent},
    },
    input::{
        keyboard::FilterResult,
        pointer::{ButtonEvent, MotionEvent},
    },
    output::{Mode, Output, PhysicalProperties, Subpixel},
    reexports::wayland_server::{Display, ListeningSocket},
    utils::{Point, Rectangle, Serial, Transform},
};

use crate::ipc::IpcServer;
use crate::render::CompositorRenderer;
use crate::shell::{ShellAction, ShellMode};
use crate::state::{send_frames_surface_tree, VelaClientState, VelaState};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    if let Ok(env_filter) = tracing_subscriber::EnvFilter::try_from_default_env() {
        tracing_subscriber::fmt().with_env_filter(env_filter).init();
    } else {
        tracing_subscriber::fmt()
            .with_max_level(tracing::Level::INFO)
            .init();
    }

    let mut width: i32 = 540;
    let mut height: i32 = 864;
    let mut scale: i32 = 1;
    let mut socket_name = String::from("vela-0");
    let mut initial_look = theme::LookId::AndroidGlass;

    let args: Vec<String> = std::env::args().collect();
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--width" if i + 1 < args.len() => {
                width = args[i + 1].parse().unwrap_or(540);
                i += 2;
            }
            "--height" if i + 1 < args.len() => {
                height = args[i + 1].parse().unwrap_or(864);
                i += 2;
            }
            "--scale" if i + 1 < args.len() => {
                scale = args[i + 1].parse::<i32>().unwrap_or(1).clamp(1, 4);
                i += 2;
            }
            "--socket" if i + 1 < args.len() => {
                socket_name = args[i + 1].clone();
                i += 2;
            }
            "--look" if i + 1 < args.len() => {
                if let Some(l) = theme::LookId::parse(&args[i + 1]) {
                    initial_look = l;
                }
                i += 2;
            }
            _ => i += 1,
        }
    }

    let phys_width = width * scale;
    let phys_height = height * scale;

    let mut display: Display<VelaState> = Display::new()?;
    let mut dh = display.handle();

    let mut state = VelaState::new(&dh, width, height, socket_name.clone());
    state.shell.set_look(initial_look);

    // Advertise a crisp wl_output so Wayland clients know exact tablet geometry, HiDPI scale & 144Hz refresh
    let output = Output::new(
        "VELA-1".into(),
        PhysicalProperties {
            size: (132, 211).into(), // Lenovo Legion Tab Gen 2 8.8" physical mm
            subpixel: Subpixel::Unknown,
            make: "Vela".into(),
            model: "Mobile Display".into(),
        },
    );
    let _output_global = output.create_global::<VelaState>(&dh);
    let mode = Mode {
        size: (phys_width, phys_height).into(),
        refresh: 144_000,
    };
    output.change_current_state(
        Some(mode),
        Some(Transform::Normal),
        Some(smithay::output::Scale::Integer(scale)),
        Some((0, 0).into()),
    );
    output.set_preferred(mode);
    state.set_output(output.clone(), scale);

    let keyboard = state.seat.add_keyboard(Default::default(), 200, 25)?;
    let pointer = state.seat.add_pointer();

    // Bind Wayland listening socket (non-blocking)
    let listener = ListeningSocket::bind(&socket_name)?;
    let ipc = IpcServer::bind()?;

    tracing::info!(
        "Vela Compositor listening on WAYLAND_DISPLAY={} (IPC: {}) {}x{}@{}x (phys {}x{})",
        socket_name,
        ipc.path.display(),
        width,
        height,
        scale,
        phys_width,
        phys_height
    );

    // Create borderless nested Winit window sized exactly to physical viewport
    let attrs = WindowAttributes::default()
        .with_title("Vela Compositor")
        .with_inner_size(::winit::dpi::PhysicalSize::new(phys_width as u32, phys_height as u32))
        .with_decorations(false);
    let (mut backend, mut winit) = winit::init_from_attributes::<GlesRenderer>(attrs)?;
    let mut compositor_renderer = CompositorRenderer::new();

    let start_time = Instant::now();
    let mut last_frame = Instant::now();
    let mut serial_counter: u32 = 1;

    loop {
        if state.should_quit {
            break;
        }

        // 1. Poll IPC commands
        ipc.poll(&mut state);

        // 2. Accept incoming Wayland clients
        while let Ok(Some(stream)) = listener.accept() {
            let _ = dh.insert_client(stream, Arc::new(VelaClientState::default()));
        }

        // 3. Dispatch Winit touch / pointer / keyboard / resize events
        let win_size = backend.window_size();
        let logical_size = win_size.to_logical(scale);
        let status = winit.dispatch_new_events(|event| match event {
            WinitEvent::Resized { size, .. } => {
                if size.w > 0 && size.h > 0 {
                    let lw = (size.w / scale).max(320);
                    let lh = (size.h / scale).max(480);
                    state.shell.resize(lw, lh, &state.apps);
                    let m = Mode { size, refresh: 144_000 };
                    output.change_current_state(Some(m), None, None, None);
                    output.set_preferred(m);
                    state.reconfigure_all_windows();
                }
            }
            WinitEvent::CloseRequested => {
                state.should_quit = true;
            }
            WinitEvent::Input(input_event) => match input_event {
                InputEvent::Keyboard { event } => {
                    serial_counter = serial_counter.wrapping_add(1);
                    let serial = Serial::from(serial_counter);
                    let time = start_time.elapsed().as_millis() as u32;
                    keyboard.input::<(), _>(
                        &mut state,
                        event.key_code(),
                        event.state(),
                        serial,
                        time,
                        |_, _, _| FilterResult::Forward,
                    );
                }
                InputEvent::PointerMotionAbsolute { event } => {
                    let pos = event.position_transformed(logical_size);
                    let consumed = state.shell.handle_pointer_move(pos.x, pos.y);
                    if !consumed && state.shell.mode == ShellMode::App {
                        if let Some(surface) = state.active_wl_surface() {
                            serial_counter = serial_counter.wrapping_add(1);
                            let app_loc = Point::from((0.0, 44.0));
                            pointer.motion(
                                &mut state,
                                Some((surface, app_loc)),
                                &MotionEvent {
                                    location: pos,
                                    serial: Serial::from(serial_counter),
                                    time: start_time.elapsed().as_millis() as u32,
                                },
                            );
                            pointer.frame(&mut state);
                        }
                    }
                }
                InputEvent::PointerButton { event } => {
                    let x = state.shell.pointer_x;
                    let y = state.shell.pointer_y;
                    let time = start_time.elapsed().as_millis() as u32;
                    serial_counter = serial_counter.wrapping_add(1);
                    let serial = Serial::from(serial_counter);

                    match event.state() {
                        ButtonState::Pressed => {
                            let consumed = state.shell.handle_pointer_down(x, y);
                            if !consumed && state.shell.mode == ShellMode::App {
                                if let Some(surface) = state.active_wl_surface() {
                                    keyboard.set_focus(&mut state, Some(surface.clone()), serial);
                                    pointer.button(
                                        &mut state,
                                        &ButtonEvent {
                                            button: event.button_code(),
                                            state: ButtonState::Pressed,
                                            serial,
                                            time,
                                        },
                                    );
                                    pointer.frame(&mut state);
                                }
                            }
                        }
                        ButtonState::Released => {
                            let apps_snapshot = state.apps.clone();
                            let action = state.shell.handle_pointer_up(x, y, &apps_snapshot);
                            match action {
                                ShellAction::LaunchApp(idx) => {
                                    if let Some(app) = state.apps.get(idx) {
                                        let exec = app.exec.clone();
                                        state.spawn_command(&exec);
                                    }
                                }
                                ShellAction::CloseAllApps => {
                                    state.close_all_windows();
                                }
                                ShellAction::None => {
                                    if state.shell.mode == ShellMode::App {
                                        if let Some(surface) = state.active_wl_surface() {
                                            keyboard.set_focus(&mut state, Some(surface), serial);
                                            pointer.button(
                                                &mut state,
                                                &ButtonEvent {
                                                    button: event.button_code(),
                                                    state: ButtonState::Released,
                                                    serial,
                                                    time,
                                                },
                                            );
                                            pointer.frame(&mut state);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                InputEvent::TouchDown { event } => {
                    let pos = event.position_transformed(logical_size);
                    state.shell.handle_pointer_down(pos.x, pos.y);
                }
                InputEvent::TouchMotion { event } => {
                    let pos = event.position_transformed(logical_size);
                    state.shell.handle_pointer_move(pos.x, pos.y);
                }
                InputEvent::TouchUp { .. } => {
                    let apps_snapshot = state.apps.clone();
                    let action = state
                        .shell
                        .handle_pointer_up(state.shell.pointer_x, state.shell.pointer_y, &apps_snapshot);
                    if let ShellAction::LaunchApp(idx) = action {
                        if let Some(app) = state.apps.get(idx) {
                            let exec = app.exec.clone();
                            state.spawn_command(&exec);
                        }
                    } else if action == ShellAction::CloseAllApps {
                        state.close_all_windows();
                    }
                }
                _ => {}
            },
            _ => {}
        });

        match status {
            PumpStatus::Continue => {}
            PumpStatus::Exit(_) => break,
        }

        // 4. Advance analytical spring physics
        let now = Instant::now();
        let dt = (now - last_frame).as_secs_f64();
        last_frame = now;
        let _animating = state.shell.step_springs(dt);

        // 5. Render unified GLES frame (Wallpaper + Home + Live Wayland Apps + Live Recents + Shade!)
        let cur_size = backend.window_size();
        if cur_size.w > 0 && cur_size.h > 0 {
            let lw = (cur_size.w / scale).max(320);
            let lh = (cur_size.h / scale).max(480);
            state.shell.resize(lw, lh, &state.apps);
            let damage = Rectangle::from_size(cur_size);
            {
                let (renderer, mut framebuffer) = backend.bind()?;
                compositor_renderer.render_frame(renderer, &mut framebuffer, &mut state)?;
            }

            let time_ms = start_time.elapsed().as_millis() as u32;
            for win in state.windows.values() {
                send_frames_surface_tree(win.toplevel.wl_surface(), time_ms);
            }

            display.dispatch_clients(&mut state)?;
            display.flush_clients()?;
            backend.submit(Some(&[damage]))?;
        }

        // ~60 Hz pacing in software emulator (hardware DRM backend uses native 144 Hz vblank)
        std::thread::sleep(Duration::from_millis(12));
    }

    Ok(())
}
