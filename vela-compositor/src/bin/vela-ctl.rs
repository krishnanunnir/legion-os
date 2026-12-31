//! CLI controller for `vela-compositor` (`vela-ctl <cmd> [args...]`).

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.is_empty() {
        eprintln!(
            "Usage: vela-ctl <ping|status|look <glass|daylight|night>|home|recents [idx]|shade [0..1]|drawer [0..1]|gesture <0..1>|focus <idx>|launch <cmd...>|close-all|quit>"
        );
        std::process::exit(2);
    }

    let runtime = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
    let path = PathBuf::from(runtime).join("vela-compositor.sock");
    let mut stream = match UnixStream::connect(&path) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("vela-ctl: cannot connect to {}: {e}", path.display());
            std::process::exit(1);
        }
    };

    let line = args.join(" ");
    if let Err(e) = writeln!(stream, "{line}") {
        eprintln!("vela-ctl: write error: {e}");
        std::process::exit(1);
    }
    let _ = stream.flush();

    let mut reply = String::new();
    let mut reader = BufReader::new(stream);
    if reader.read_line(&mut reply).is_ok() {
        print!("{reply}");
    }
}
