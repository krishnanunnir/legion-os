//! Smithay Wayland protocol server state for Vela Compositor.
//!
//! Exposes full modern Wayland (`wl_compositor`, `wl_shm`, `wl_seat`, `wl_data_device_manager`,
//! `xdg_shell`, `zxdg_decoration_manager_v1` forcing `ServerSideDecoration` so GTK4/Qt/Chromium
//! apps natively drop desktop `-`/`□`/`×` titlebars!).

use std::collections::HashMap;
use std::os::unix::io::OwnedFd;

use smithay::{
    backend::renderer::utils::on_commit_buffer_handler,
    delegate_compositor, delegate_data_device, delegate_output, delegate_seat, delegate_shm,
    delegate_xdg_decoration, delegate_xdg_shell,
    input::{Seat, SeatHandler, SeatState},
    output::Output,
    reexports::{
        wayland_protocols::xdg::decoration::zv1::server::zxdg_toplevel_decoration_v1::Mode as DecorationMode,
        wayland_protocols::xdg::shell::server::xdg_toplevel,
        wayland_server::{
            backend::{ClientData, ClientId, DisconnectReason},
            protocol::{wl_buffer, wl_seat, wl_surface::WlSurface},
            Client, DisplayHandle, Resource,
        },
    },
    utils::{Serial, Size},
    wayland::{
        buffer::BufferHandler,
        compositor::{
            with_states, with_surface_tree_downward, CompositorClientState, CompositorHandler,
            CompositorState, SurfaceAttributes, TraversalAction,
        },
        output::{OutputHandler, OutputManagerState},
        selection::{
            data_device::{ClientDndGrabHandler, DataDeviceHandler, DataDeviceState, ServerDndGrabHandler},
            SelectionHandler,
        },
        shell::xdg::{
            decoration::{XdgDecorationHandler, XdgDecorationState},
            PopupSurface, PositionerState, ToplevelSurface, XdgShellHandler, XdgShellState,
            XdgToplevelSurfaceData,
        },
        shm::{ShmHandler, ShmState},
    },
};

use crate::apps::AppEntry;
use crate::shell::Shell;

pub struct LiveWindow {
    #[allow(dead_code)]
    pub id: u64,
    pub toplevel: ToplevelSurface,
}

pub struct VelaState {
    pub compositor_state: CompositorState,
    pub xdg_shell_state: XdgShellState,
    #[allow(dead_code)]
    pub xdg_decoration_state: XdgDecorationState,
    pub shm_state: ShmState,
    #[allow(dead_code)]
    pub output_manager_state: OutputManagerState,
    pub seat_state: SeatState<Self>,
    pub data_device_state: DataDeviceState,
    pub seat: Seat<Self>,

    pub apps: Vec<AppEntry>,
    pub shell: Shell,
    pub windows: HashMap<u64, LiveWindow>,
    pub output: Option<Output>,
    pub socket_name: String,
    pub should_quit: bool,
}

impl VelaState {
    pub fn new(dh: &DisplayHandle, width: i32, height: i32, socket_name: String) -> Self {
        let compositor_state = CompositorState::new::<Self>(dh);
        let xdg_shell_state = XdgShellState::new::<Self>(dh);
        let xdg_decoration_state = XdgDecorationState::new::<Self>(dh);
        let shm_state = ShmState::new::<Self>(dh, vec![]);
        let output_manager_state = OutputManagerState::new_with_xdg_output::<Self>(dh);
        let data_device_state = DataDeviceState::new::<Self>(dh);
        let mut seat_state = SeatState::new();
        let seat = seat_state.new_wl_seat(dh, "vela-seat");

        let apps = crate::apps::discover_apps();
        let shell = Shell::new(width, height, &apps);
        ensure_mobile_gtk_chrome();

        Self {
            compositor_state,
            xdg_shell_state,
            xdg_decoration_state,
            shm_state,
            output_manager_state,
            seat_state,
            data_device_state,
            seat,
            apps,
            shell,
            windows: HashMap::new(),
            output: None,
            socket_name,
            should_quit: false,
        }
    }

    pub fn set_output(&mut self, output: Output, scale: i32) {
        self.shell.scale = scale.clamp(1, 4);
        self.output = Some(output);
        self.shell.dirty_ui = true;
    }

    fn notify_surface_output(&self, wl: &WlSurface) {
        if let Some(ref output) = self.output {
            output.enter(wl);
        }
        if wl.version() >= 6 {
            wl.preferred_buffer_scale(self.shell.scale.max(1));
        }
    }

    pub fn active_wl_surface(&self) -> Option<WlSurface> {
        let id = self.shell.active_app_id?;
        self.windows.get(&id).map(|w| w.toplevel.wl_surface().clone())
    }

    pub fn configure_window_mobile(&self, surface: &ToplevelSurface) {
        let w = self.shell.width;
        // Full-screen below status bar? On mobile we give apps full width and height
        // minus status bar (44px) and gesture pill inset (22px), or full edge-to-edge!
        let h = (self.shell.height - 44).max(320);
        surface.with_pending_state(|state| {
            state.size = Some(Size::from((w, h)));
            state.states.set(xdg_toplevel::State::Maximized);
            state.states.set(xdg_toplevel::State::Activated);
            state.decoration_mode = Some(DecorationMode::ServerSide);
        });
        surface.send_configure();
    }

    pub fn reconfigure_all_windows(&self) {
        for win in self.windows.values() {
            self.configure_window_mobile(&win.toplevel);
        }
    }

    pub fn close_all_windows(&mut self) {
        let toplevels: Vec<ToplevelSurface> = self.windows.values().map(|w| w.toplevel.clone()).collect();
        for tl in toplevels {
            tl.send_close();
        }
        self.shell.go_home();
    }

    pub fn spawn_command(&self, cmd: &[String]) {
        let Some((prog, args)) = cmd.split_first() else {
            return;
        };
        let mut c = std::process::Command::new(prog);
        c.args(args);
        c.env("WAYLAND_DISPLAY", &self.socket_name);
        // Tell GTK4 / Qt / Electron apps to prefer Wayland and clean mobile presentation
        c.env("GDK_BACKEND", "wayland");
        c.env("QT_QPA_PLATFORM", "wayland");
        c.env("GTK_CSD", "0");
        c.env("MOZ_ENABLE_WAYLAND", "1");
        let _ = c.spawn();
    }
}

impl BufferHandler for VelaState {
    fn buffer_destroyed(&mut self, _buffer: &wl_buffer::WlBuffer) {}
}

impl OutputHandler for VelaState {
    fn output_bound(&mut self, _output: Output, _wl_output: smithay::reexports::wayland_server::protocol::wl_output::WlOutput) {}
}

impl XdgShellHandler for VelaState {
    fn xdg_shell_state(&mut self) -> &mut XdgShellState {
        &mut self.xdg_shell_state
    }

    fn new_toplevel(&mut self, surface: ToplevelSurface) {
        self.notify_surface_output(surface.wl_surface());
        self.configure_window_mobile(&surface);

        let (app_id, title) = with_states(surface.wl_surface(), |states| {
            let role = states
                .data_map
                .get::<XdgToplevelSurfaceData>()
                .and_then(|m| m.lock().ok());
            match role {
                Some(r) => (
                    r.app_id.clone().unwrap_or_default(),
                    r.title.clone().unwrap_or_default(),
                ),
                None => (String::new(), String::new()),
            }
        });

        let id = self.shell.register_window(app_id, title);
        let wl = surface.wl_surface().clone();
        self.windows.insert(id, LiveWindow { id, toplevel: surface });

        if let Some(kb) = self.seat.get_keyboard() {
            kb.set_focus(self, Some(wl), Serial::from(0));
        }
    }

    fn toplevel_destroyed(&mut self, surface: ToplevelSurface) {
        let surf_id = surface.wl_surface().id();
        let found = self
            .windows
            .iter()
            .find(|(_, w)| w.toplevel.wl_surface().id() == surf_id)
            .map(|(k, _)| *k);
        if let Some(id) = found {
            self.windows.remove(&id);
            self.shell.remove_window(id);
        }
    }

    fn new_popup(&mut self, surface: PopupSurface, _positioner: PositionerState) {
        let _ = surface.send_configure();
    }

    fn grab(&mut self, _surface: PopupSurface, _seat: wl_seat::WlSeat, _serial: Serial) {}

    fn reposition_request(&mut self, _surface: PopupSurface, _positioner: PositionerState, _token: u32) {}
}

impl XdgDecorationHandler for VelaState {
    fn new_decoration(&mut self, toplevel: ToplevelSurface) {
        toplevel.with_pending_state(|state| {
            state.decoration_mode = Some(DecorationMode::ServerSide);
        });
        toplevel.send_configure();
    }

    fn request_mode(&mut self, toplevel: ToplevelSurface, _mode: DecorationMode) {
        // Always enforce ServerSideDecoration so desktop apps drop `-`/`□`/`×` chrome!
        toplevel.with_pending_state(|state| {
            state.decoration_mode = Some(DecorationMode::ServerSide);
        });
        toplevel.send_configure();
    }

    fn unset_mode(&mut self, toplevel: ToplevelSurface) {
        toplevel.with_pending_state(|state| {
            state.decoration_mode = Some(DecorationMode::ServerSide);
        });
        toplevel.send_configure();
    }
}

impl SelectionHandler for VelaState {
    type SelectionUserData = ();
}

impl DataDeviceHandler for VelaState {
    fn data_device_state(&self) -> &DataDeviceState {
        &self.data_device_state
    }
}

impl ClientDndGrabHandler for VelaState {}
impl ServerDndGrabHandler for VelaState {
    fn send(&mut self, _mime_type: String, _fd: OwnedFd, _seat: Seat<Self>) {}
}

impl CompositorHandler for VelaState {
    fn compositor_state(&mut self) -> &mut CompositorState {
        &mut self.compositor_state
    }

    fn client_compositor_state<'a>(&self, client: &'a Client) -> &'a CompositorClientState {
        &client.get_data::<VelaClientState>().unwrap().compositor_state
    }

    fn commit(&mut self, surface: &WlSurface) {
        on_commit_buffer_handler::<Self>(surface);
        self.notify_surface_output(surface);

        // Sync live app_id / title metadata as soon as the client commits it
        let surf_id = surface.id();
        if let Some((&win_id, _)) = self.windows.iter().find(|(_, w)| w.toplevel.wl_surface().id() == surf_id) {
            let (app_id, title) = with_states(surface, |states| {
                let role = states
                    .data_map
                    .get::<XdgToplevelSurfaceData>()
                    .and_then(|m| m.lock().ok());
                match role {
                    Some(r) => (r.app_id.clone(), r.title.clone()),
                    None => (None, None),
                }
            });
            if let Some(meta) = self.shell.app_order.iter_mut().find(|m| m.id == win_id) {
                let mut changed = false;
                if let Some(aid) = app_id {
                    if !aid.is_empty() && meta.app_id != aid {
                        meta.app_id = aid;
                        changed = true;
                    }
                }
                if let Some(t) = title {
                    if !t.is_empty() && meta.title != t {
                        meta.title = t;
                        changed = true;
                    }
                }
                if changed {
                    self.shell.dirty_ui = true;
                }
            }
        }
    }
}

impl ShmHandler for VelaState {
    fn shm_state(&self) -> &ShmState {
        &self.shm_state
    }
}

impl SeatHandler for VelaState {
    type KeyboardFocus = WlSurface;
    type PointerFocus = WlSurface;
    type TouchFocus = WlSurface;

    fn seat_state(&mut self) -> &mut SeatState<Self> {
        &mut self.seat_state
    }

    fn focus_changed(&mut self, _seat: &Seat<Self>, _focused: Option<&WlSurface>) {}
    fn cursor_image(&mut self, _seat: &Seat<Self>, _image: smithay::input::pointer::CursorImageStatus) {}
}

#[derive(Default)]
pub struct VelaClientState {
    pub compositor_state: CompositorClientState,
}

impl ClientData for VelaClientState {
    fn initialized(&self, _client_id: ClientId) {}
    fn disconnected(&self, _client_id: ClientId, _reason: DisconnectReason) {}
}

pub fn send_frames_surface_tree(surface: &WlSurface, time_ms: u32) {
    with_surface_tree_downward(
        surface,
        (),
        |_, _, &()| TraversalAction::DoChildren(()),
        |_surf, states, &()| {
            for callback in states
                .cached_state
                .get::<SurfaceAttributes>()
                .current()
                .frame_callbacks
                .drain(..)
            {
                callback.done(time_ms);
            }
        },
        |_, _, &()| true,
    );
}

delegate_xdg_shell!(VelaState);
delegate_xdg_decoration!(VelaState);
delegate_compositor!(VelaState);
delegate_shm!(VelaState);
delegate_output!(VelaState);
delegate_seat!(VelaState);
delegate_data_device!(VelaState);

/// Injects a lightweight GTK4 mobile rule hiding desktop `-`/`□`/`×` window
/// buttons inside `Adw.HeaderBar` / `GtkHeaderBar` so GTK4 apps look native on mobile.
fn ensure_mobile_gtk_chrome() {
    let home = std::env::var("HOME").unwrap_or_else(|_| "/home/oma".into());
    let css_dir = std::path::PathBuf::from(format!("{home}/.config/gtk-4.0"));
    let _ = std::fs::create_dir_all(&css_dir);
    let css_path = css_dir.join("gtk.css");
    let existing = std::fs::read_to_string(&css_path).unwrap_or_default();
    if !existing.contains("/* vela-mobile-chrome */") {
        let rule = "\n/* vela-mobile-chrome */\nwindowcontrols { opacity: 0; min-width: 0; min-height: 0; margin: 0; padding: 0; }\n";
        let _ = std::fs::write(&css_path, format!("{existing}{rule}"));
    }
}
