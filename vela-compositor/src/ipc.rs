//! Non-blocking Unix socket IPC (`$XDG_RUNTIME_DIR/vela-compositor.sock`)
//! so `vela-ctl`, scripts, and automated QA can inspect & control the compositor.

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixListener;
use std::path::PathBuf;

use crate::shell::ActiveGesture;
use crate::state::VelaState;
use crate::theme::LookId;

pub struct IpcServer {
    listener: UnixListener,
    pub path: PathBuf,
}

impl IpcServer {
    pub fn bind() -> std::io::Result<Self> {
        let runtime = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
        let path = PathBuf::from(runtime).join("vela-compositor.sock");
        let _ = std::fs::remove_file(&path);
        let listener = UnixListener::bind(&path)?;
        listener.set_nonblocking(true)?;
        Ok(Self { listener, path })
    }

    pub fn poll(&self, state: &mut VelaState) {
        while let Ok((mut stream, _)) = self.listener.accept() {
            let _ = stream.set_read_timeout(Some(std::time::Duration::from_millis(200)));
            let mut line = String::new();
            let mut reader = BufReader::new(&stream);
            if reader.read_line(&mut line).is_ok() {
                let reply = handle_command(state, line.trim());
                let _ = writeln!(stream, "{reply}");
                let _ = stream.flush();
            }
        }
    }
}

impl Drop for IpcServer {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.path);
    }
}

fn handle_command(state: &mut VelaState, cmdline: &str) -> String {
    let parts: Vec<&str> = cmdline.split_whitespace().collect();
    let Some(&cmd) = parts.first() else {
        return "err: empty command".into();
    };

    match cmd {
        "ping" => "pong".into(),
        "status" => {
            let apps: Vec<String> = state
                .shell
                .app_order
                .iter()
                .map(|w| format!("{}({})", w.id, if w.title.is_empty() { &w.app_id } else { &w.title }))
                .collect();
            format!(
                "mode={:?} look={} socket={} open_apps=[{}] shade={:.2} drawer={:.2} recents={:.2}",
                state.shell.mode,
                state.shell.look.name(),
                state.socket_name,
                apps.join(","),
                state.shell.shade_spring.value,
                state.shell.drawer_spring.value,
                state.shell.recents_spring.value,
            )
        }
        "look" => {
            let Some(&name) = parts.get(1) else {
                return format!("ok {}", state.shell.look.name());
            };
            if let Some(look) = LookId::parse(name) {
                state.shell.set_look(look);
                format!("ok {}", look.name())
            } else {
                "err: unknown look (use glass | daylight | night)".into()
            }
        }
        "home" => {
            state.shell.go_home();
            "ok home".into()
        }
        "recents" => {
            state.shell.open_recents();
            if let Some(idx_s) = parts.get(1) {
                if let Ok(idx) = idx_s.parse::<f64>() {
                    let max = state.shell.app_order.len().saturating_sub(1) as f64;
                    state.shell.recents_scroll.set_target(idx.clamp(0.0, max));
                }
            }
            "ok recents".into()
        }
        "shade" => {
            let target = parts
                .get(1)
                .and_then(|s| s.parse::<f64>().ok())
                .unwrap_or(if state.shell.shade_spring.target > 0.5 { 0.0 } else { 1.0 })
                .clamp(0.0, 1.0);
            state.shell.shade_spring.set_target(target);
            state.shell.dirty_ui = true;
            format!("ok shade={target:.2}")
        }
        "drawer" => {
            let target = parts
                .get(1)
                .and_then(|s| s.parse::<f64>().ok())
                .unwrap_or(if state.shell.drawer_spring.target > 0.5 { 0.0 } else { 1.0 })
                .clamp(0.0, 1.0);
            state.shell.drawer_spring.set_target(target);
            state.shell.dirty_ui = true;
            format!("ok drawer={target:.2}")
        }
        "gesture" => {
            // Simulate mid-swipe-up finger hold on active app (0.0..1.0)
            let p = parts
                .get(1)
                .and_then(|s| s.parse::<f64>().ok())
                .unwrap_or(0.5)
                .clamp(0.0, 1.0);
            if p <= 0.01 {
                state.shell.gesture = ActiveGesture::None;
                state.shell.gesture_live_scale = 1.0;
                state.shell.gesture_live_offset_y = 0.0;
            } else {
                state.shell.gesture = ActiveGesture::HomePillUp;
                state.shell.gesture_live_scale = 1.0 - p * 0.42;
                state.shell.gesture_live_offset_y = -p * (state.shell.height as f64 * 0.16);
            }
            format!("ok gesture={p:.2}")
        }
        "focus" => {
            let idx = parts.get(1).and_then(|s| s.parse::<usize>().ok()).unwrap_or(0);
            if let Some(meta) = state.shell.app_order.get(idx) {
                let id = meta.id;
                state.shell.focus_app(id);
                if let Some(wl) = state.active_wl_surface() {
                    if let Some(kb) = state.seat.get_keyboard() {
                        kb.set_focus(state, Some(wl), smithay::utils::Serial::from(0));
                    }
                }
                format!("ok focus={id}")
            } else {
                "err: invalid app index".into()
            }
        }
        "launch" => {
            if parts.len() < 2 {
                return "err: usage: launch <cmd> [args...]".into();
            }
            let cmd_vec: Vec<String> = parts[1..].iter().map(|s| (*s).to_string()).collect();
            state.spawn_command(&cmd_vec);
            format!("ok launched {}", cmd_vec.join(" "))
        }
        "close-all" => {
            state.close_all_windows();
            "ok closed-all".into()
        }
        "quit" => {
            state.should_quit = true;
            "ok quitting".into()
        }
        _ => format!("err: unknown command '{cmd}'"),
    }
}
