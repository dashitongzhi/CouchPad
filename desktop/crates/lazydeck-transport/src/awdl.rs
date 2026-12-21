#[cfg(target_os = "macos")]
use std::path::PathBuf;
#[cfg(target_os = "macos")]
use tracing::{info, warn};

/// On macOS, spawns the companion `lazydeck-awdl-bridge` Swift helper that advertises
/// `_lazydeck._tcp` with `includePeerToPeer = true` (AWDL / AirDrop link layer) and
/// forwards peer-to-peer streams to the local Rust daemon TCP port.
#[cfg(target_os = "macos")]
pub fn spawn_awdl_bridge(lan_port: u16, host_name: String) -> Option<tokio::process::Child> {
    let candidate = find_awdl_bridge_binary();
    let Some(bin_path) = candidate else {
        warn!(
            "lazydeck-awdl-bridge binary not found; AWDL wireless P2P disabled \
             (build with: swiftc -O crates/lazydeck-transport/swift/awdl_bridge.swift -o target/release/lazydeck-awdl-bridge)"
        );
        return None;
    };

    match tokio::process::Command::new(&bin_path)
        .arg(lan_port.to_string())
        .arg(&host_name)
        .kill_on_drop(true)
        .spawn()
    {
        Ok(child) => {
            info!(
                bin = %bin_path.display(),
                target_port = lan_port,
                "AWDL P2P bridge active (iPhone <-> Mac wireless, bypasses AP isolation)"
            );
            Some(child)
        }
        Err(err) => {
            warn!(?err, "failed to spawn lazydeck-awdl-bridge");
            None
        }
    }
}

#[cfg(not(target_os = "macos"))]
pub fn spawn_awdl_bridge(_lan_port: u16, _host_name: String) -> Option<tokio::process::Child> {
    None
}

#[cfg(target_os = "macos")]
fn find_awdl_bridge_binary() -> Option<PathBuf> {
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            let sibling = dir.join("lazydeck-awdl-bridge");
            if sibling.exists() {
                return Some(sibling);
            }
        }
    }
    let fallback = PathBuf::from("target/release/lazydeck-awdl-bridge");
    if fallback.exists() {
        return Some(fallback);
    }
    None
}
