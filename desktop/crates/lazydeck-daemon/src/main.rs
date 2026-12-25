mod actions;
mod config;
mod records;
mod session;

use anyhow::Result;
use clap::Parser;
use config::{load_or_init_config, spawn_config_watcher, ConfigSnapshot};
use lazydeck_input::create_backend;
use lazydeck_transport::{
    awdl::spawn_awdl_bridge, ble::spawn_ble_central, lan::spawn_lan_listener,
    usbmux::spawn_usbmux_watcher,
};
use qrcode::render::unicode;
use qrcode::QrCode;
use serde::Serialize;
use std::net::{IpAddr, Ipv4Addr};
use std::path::PathBuf;
use std::sync::Arc;
use tokio::sync::{mpsc, watch};
use tracing::{info, warn};

#[derive(Parser, Debug)]
#[command(name = "lazydeck-daemon", about = "LazyDeck zero-relay desktop daemon")]
struct Cli {
    /// Path to config.yaml
    #[arg(short, long, default_value = "config.yaml")]
    config: PathBuf,

    /// Do not print pairing QR code in terminal
    #[arg(long)]
    no_qr: bool,

    /// Emit only a binary-text QR matrix from an existing config and exit
    #[arg(long, conflicts_with_all = ["validate", "no_qr", "network_info"])]
    pairing_qr_only: bool,

    /// Print detected LAN IP, ports, and host name as JSON (without token) and exit
    #[arg(long, conflicts_with_all = ["validate", "no_qr", "pairing_qr_only"])]
    network_info: bool,

    /// Safe settings and shortcut summaries for the local control center.
    #[arg(long, conflicts_with_all=["validate","pairing_qr_only","network_info"])]
    control_info: bool,

    /// Disable USB usbmuxd watcher
    #[arg(long)]
    no_usb: bool,

    /// Scan for LazyDeck phones over Bluetooth LE
    #[arg(long)]
    ble: bool,

    /// Enable Apple peer discovery even when LAN advertising is off
    #[arg(long, conflicts_with = "no_awdl")]
    awdl: bool,
    /// Disable Apple peer discovery independently
    #[arg(long)]
    no_awdl: bool,
    /// Keep adb reverse configured for a single authorized USB device
    #[arg(long, conflicts_with = "no_usb")]
    android_usb: bool,
    /// Disable mDNS advertisement
    #[arg(long)]
    no_mdns: bool,

    /// Validate config.yaml and exit (useful for agents/scripts)
    #[arg(long)]
    validate: bool,
}

#[derive(Serialize)]
struct PairingPayload<'a> {
    host: &'a str,
    port: u16,
    #[serde(rename = "usbPort")]
    usb_port: u16,
    token: &'a str,
    name: &'a str,
}

#[tokio::main]
async fn main() -> Result<()> {
    let cli = Cli::parse();
    let cfg = if cli.validate {
        let bytes = std::fs::read(&cli.config)
            .map_err(|e| anyhow::anyhow!("failed to read {}: {}", cli.config.display(), e))?;
        let cfg: config::AppConfig = serde_yaml::from_slice(&bytes)
            .map_err(|e| anyhow::anyhow!("invalid YAML in {}: {}", cli.config.display(), e))?;
        config::validate_config(&cfg)?;
        cfg
    } else if cli.pairing_qr_only || cli.network_info || cli.control_info {
        // Never initialize, rewrite, or report YAML details from helper subprocesses.
        let cfg: config::AppConfig = std::fs::read(&cli.config)
            .ok()
            .and_then(|bytes| serde_yaml::from_slice(&bytes).ok())
            .ok_or_else(|| anyhow::anyhow!("Cannot read pairing configuration"))?;
        anyhow::ensure!(
            !cfg.auth.token.trim().is_empty() && config::validate_config(&cfg).is_ok(),
            "Invalid pairing configuration"
        );
        cfg
    } else {
        tracing_subscriber::fmt()
            .with_env_filter(
                tracing_subscriber::EnvFilter::try_from_default_env()
                    .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info")),
            )
            .init();
        load_or_init_config(&cli.config)?
    };

    if cli.validate {
        let total_items: usize = cfg.groups.iter().map(|g| g.items.len()).sum();
        println!(
            "OK: {} valid ({} groups, {} actions)",
            cli.config.display(),
            cfg.groups.len(),
            total_items
        );
        return Ok(());
    }

    let host_name = if !cfg.server.name.trim().is_empty() {
        cfg.server.name.trim().to_string()
    } else {
        hostname::get()
            .ok()
            .and_then(|h| h.into_string().ok())
            .map(|h| h.trim_end_matches(".local").to_string())
            .unwrap_or_else(|| "LazyDeck-Host".to_string())
    };

    let detected_lan_v4 = detect_lan_ipv4();
    let lan_ip = detected_lan_v4
        .map(|ip| ip.to_string())
        .unwrap_or_else(|| "127.0.0.1".to_string());

    if cli.control_info {
        use config::ActionSpec;
        use serde_json::json;
        let groups = cfg
            .groups
            .iter()
            .map(|group| {
                let items = group
                    .items
                    .iter()
                    .map(|item| {
                        let detail = match &item.action {
                            ActionSpec::Hotkey { keys } => keys.join(" + "),
                            ActionSpec::OpenUrl { .. } => "打开链接".to_owned(),
                            ActionSpec::Media { command } => command.clone(),
                            ActionSpec::Shell { .. } => "本地脚本".to_owned(),
                            ActionSpec::Sequence { steps } => {
                                format!("组合动作 · {} 步", steps.len())
                            }
                        };
                        json!({"label":item.label,"detail":detail})
                    })
                    .collect::<Vec<_>>();
                json!({"name":group.name,"items":items})
            })
            .collect::<Vec<_>>();
        println!(
            "{}",
            json!({"server":cfg.server,"touchpad":cfg.touchpad,"groups":groups,"host":lan_ip,"name":host_name})
        );
        return Ok(());
    }

    if cli.network_info {
        let info = serde_json::json!({
            "host": lan_ip,
            "port": cfg.server.lan_port,
            "usbPort": cfg.server.usb_mobile_port,
            "name": host_name,
        });
        println!("{}", serde_json::to_string(&info)?);
        return Ok(());
    }

    let mut addresses = lan_ip.clone();
    if let Ok(interfaces) = local_ip_address::list_afinet_netifas() {
        for (_, ip) in interfaces {
            if let IpAddr::V4(v4) = ip {
                if matches!(v4.octets(), [100, 64..=127, _, _]) && v4.to_string() != lan_ip {
                    addresses = format!("{lan_ip},{v4}");
                    break;
                }
            }
        }
    }
    let pairing = PairingPayload {
        host: &addresses,
        port: cfg.server.lan_port,
        usb_port: cfg.server.usb_mobile_port,
        token: &cfg.auth.token,
        name: &host_name,
    };
    if cli.pairing_qr_only {
        let code = QrCode::new(serde_json::to_vec(&pairing)?)?;
        let matrix = code
            .render::<char>()
            .quiet_zone(false)
            .module_dimensions(1, 1)
            .dark_color('1')
            .light_color('0')
            .build();
        println!("{matrix}");
        return Ok(());
    }

    let input = Arc::new(create_backend());
    let perm = input.check_permissions();
    if !perm.granted {
        warn!("================ 权限提示 ================");
        if let Some(msg) = perm.guidance {
            for line in msg.lines() {
                warn!("{}", line);
            }
        }
        warn!("=========================================");
    } else {
        info!("OS input injection permissions verified");
    }

    print_banner(&pairing, !cli.no_qr);

    let initial_snap = Arc::new(ConfigSnapshot::from_config(1, cfg.clone()));
    let (cfg_tx, cfg_rx) = watch::channel(initial_snap);
    spawn_config_watcher(cli.config.clone(), cfg_tx)?;

    let (conn_tx, mut conn_rx) = mpsc::channel(32);

    let mdns_enabled = cfg.server.enable_mdns && !cli.no_mdns;
    let (shutdown_tx, shutdown_rx) = watch::channel(false);

    let mdns_task = if let Some(mut mdns_adv) = spawn_lan_listener(
        cfg.server.lan_port,
        &host_name,
        mdns_enabled,
        detected_lan_v4,
        conn_tx.clone(),
    )
    .await?
    {
        let mut stop_rx = shutdown_rx.clone();
        Some(tokio::spawn(async move {
            let mut ticker = tokio::time::interval(std::time::Duration::from_secs(2));
            ticker.tick().await;
            loop {
                tokio::select! {
                    _ = stop_rx.changed() => {
                        if *stop_rx.borrow() {
                            break;
                        }
                    }
                    _ = ticker.tick() => {
                        let current_ip = detect_lan_ipv4();
                        if let Err(err) = mdns_adv.update_ip(current_ip) {
                            warn!(?err, ?current_ip, "mDNS IP refresh failed");
                        }
                    }
                }
            }
            mdns_adv.shutdown();
        }))
    } else {
        None
    };

    if cfg.server.enable_usbmux && !cli.no_usb {
        spawn_usbmux_watcher(cfg.server.usb_mobile_port, conn_tx.clone());
    }

    if cli.android_usb {
        let phone = format!("tcp:{}", cfg.server.usb_mobile_port);
        let desktop = format!("tcp:{}", cfg.server.lan_port);
        let mut stop_rx = shutdown_rx.clone();
        tokio::spawn(async move {
            let mut logged_missing_adb = false;
            let mut reverse_active = false;
            loop {
                if *stop_rx.borrow() {
                    break;
                }
                let adb_bin = resolve_adb_binary();
                let mut adb = tokio::process::Command::new(&adb_bin);
                adb.args(["-d", "reverse", "--no-rebind", &phone, &desktop])
                    .kill_on_drop(true);
                match tokio::time::timeout(std::time::Duration::from_secs(4), adb.output()).await {
                    Ok(Ok(out)) if out.status.success() => {
                        logged_missing_adb = false;
                        if !reverse_active {
                            info!(
                                adb = %adb_bin.display(),
                                phone = %phone,
                                desktop = %desktop,
                                "Android USB adb reverse ready"
                            );
                            reverse_active = true;
                        }
                    }
                    Ok(Err(err)) if err.kind() == std::io::ErrorKind::NotFound => {
                        reverse_active = false;
                        if !logged_missing_adb {
                            warn!(
                                adb = %adb_bin.display(),
                                "adb binary not found for --android-usb; install Android platform-tools or set LAZYDECK_ADB"
                            );
                            logged_missing_adb = true;
                        }
                    }
                    _ => {
                        reverse_active = false;
                    }
                }
                tokio::select! {
                    _ = stop_rx.changed() => {
                        if *stop_rx.borrow() {
                            break;
                        }
                    }
                    _ = tokio::time::sleep(std::time::Duration::from_secs(5)) => {}
                }
            }
        });
    }
    if cli.ble {
        spawn_ble_central(conn_tx.clone());
    }

    // Supervise AWDL P2P bridge child when mDNS/Bonjour advertising is enabled (auto-restarts on exit)
    let awdl_task = if cli.awdl || (mdns_enabled && !cli.no_awdl) {
        let lan_port = cfg.server.lan_port;
        let awdl_host = host_name.clone();
        let mut stop_rx = shutdown_rx.clone();
        Some(tokio::spawn(async move {
            loop {
                if *stop_rx.borrow() {
                    break;
                }
                let Some(mut child) = spawn_awdl_bridge(lan_port, awdl_host.clone()) else {
                    break;
                };
                tokio::select! {
                    _ = stop_rx.changed() => {
                        if *stop_rx.borrow() {
                            let _ = child.kill().await;
                            let _ = child.wait().await;
                            break;
                        }
                    }
                    status = child.wait() => {
                        warn!(?status, "lazydeck-awdl-bridge exited unexpectedly; restarting in 3s");
                        tokio::select! {
                            _ = stop_rx.changed() => {
                                if *stop_rx.borrow() {
                                    break;
                                }
                            }
                            _ = tokio::time::sleep(std::time::Duration::from_secs(3)) => {}
                        }
                    }
                }
            }
        }))
    } else {
        None
    };

    info!("LazyDeck daemon running. Press Ctrl+C to stop.");

    #[cfg(unix)]
    let mut sigterm = tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())?;

    loop {
        #[cfg(unix)]
        let term_fut = sigterm.recv();
        #[cfg(not(unix))]
        let term_fut = std::future::pending::<Option<()>>();

        tokio::select! {
            Some(conn) = conn_rx.recv() => {
                let input_clone = Arc::clone(&input);
                let rx_clone = cfg_rx.clone();
                let host_clone = host_name.clone();
                tokio::spawn(async move {
                    session::handle_session(conn, input_clone, rx_clone, host_clone).await;
                });
            }
            _ = tokio::signal::ctrl_c() => {
                info!("Ctrl+C received, shutting down LazyDeck daemon");
                break;
            }
            _ = term_fut => {
                info!("SIGTERM received, shutting down LazyDeck daemon");
                break;
            }
        }
    }

    let _ = shutdown_tx.send(true);
    if let Some(t) = mdns_task {
        let _ = tokio::time::timeout(std::time::Duration::from_secs(2), t).await;
    }
    if let Some(t) = awdl_task {
        let _ = tokio::time::timeout(std::time::Duration::from_secs(2), t).await;
    }
    Ok(())
}

fn resolve_adb_binary() -> PathBuf {
    #[cfg(windows)]
    const BIN_NAME: &str = "adb.exe";
    #[cfg(not(windows))]
    const BIN_NAME: &str = "adb";

    if let Ok(explicit) = std::env::var("LAZYDECK_ADB") {
        let p = PathBuf::from(explicit.trim());
        if p.is_file() {
            return p;
        }
    }
    if let Some(path_var) = std::env::var_os("PATH") {
        for dir in std::env::split_paths(&path_var) {
            let candidate = dir.join(BIN_NAME);
            if candidate.is_file() {
                return candidate;
            }
        }
    }
    for env_key in ["ANDROID_HOME", "ANDROID_SDK_ROOT"] {
        if let Ok(root) = std::env::var(env_key) {
            let candidate = PathBuf::from(root.trim())
                .join("platform-tools")
                .join(BIN_NAME);
            if candidate.is_file() {
                return candidate;
            }
        }
    }
    #[cfg(not(windows))]
    {
        if let Ok(home) = std::env::var("HOME") {
            let home_dir = PathBuf::from(home);
            for rel in [
                ".local/bin/adb",
                "Library/Android/sdk/platform-tools/adb",
                "Android/Sdk/platform-tools/adb",
            ] {
                let candidate = home_dir.join(rel);
                if candidate.is_file() {
                    return candidate;
                }
            }
        }
        for fixed in ["/opt/homebrew/bin/adb", "/usr/local/bin/adb"] {
            let candidate = PathBuf::from(fixed);
            if candidate.is_file() {
                return candidate;
            }
        }
    }
    #[cfg(windows)]
    {
        if let Ok(local_app_data) = std::env::var("LOCALAPPDATA") {
            let candidate = PathBuf::from(local_app_data)
                .join("Android")
                .join("Sdk")
                .join("platform-tools")
                .join(BIN_NAME);
            if candidate.is_file() {
                return candidate;
            }
        }
    }
    PathBuf::from(BIN_NAME)
}

fn is_virtual_interface(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    const PREFIXES: &[&str] = &[
        "lo",
        "utun",
        "tun",
        "tap",
        "ppp",
        "awdl",
        "llw",
        "bridge",
        "vmenet",
        "vethernet",
        "docker",
        "feth",
        "gif",
        "stf",
        "anpi",
        "tailscale",
        "wg",
        "zt",
        "vboxnet",
        "vmnet",
        "isatap",
        "teredo",
    ];
    const SUBSTRINGS: &[&str] = &[
        "virtual",
        "vmware",
        "vmnet",
        "virtualbox",
        "hyper-v",
        "wsl",
        "loopback",
        "wintun",
        "clash",
        "mihomo",
        "sing-box",
        "singbox",
        "openvpn",
        "wireguard",
        "zerotier",
        "tailscale",
        "hamachi",
        "radmin",
        "nordlynx",
    ];
    PREFIXES.iter().any(|p| lower.starts_with(p)) || SUBSTRINGS.iter().any(|s| lower.contains(s))
}

fn is_primary_lan_interface(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    lower == "en0"
        || lower == "wlan"
        || lower == "wi-fi"
        || lower == "wifi"
        || lower == "ethernet"
        || lower.starts_with("wlan ")
        || lower.starts_with("wi-fi ")
        || lower.starts_with("ethernet ")
        || name.starts_with("以太网")
        || name.starts_with("本地连接")
}

fn is_fake_ip_bench(v4: Ipv4Addr) -> bool {
    let o = v4.octets();
    // RFC 2544 benchmark range (198.18.0.0/15), commonly used by Clash/Mihomo/Surge TUN Fake-IP
    o[0] == 198 && (o[1] == 18 || o[1] == 19)
}

fn is_cgnat(v4: Ipv4Addr) -> bool {
    let o = v4.octets();
    // RFC 6598 (100.64.0.0/10), commonly used by Tailscale/CGNAT
    o[0] == 100 && (o[1] & 0b1100_0000) == 64
}

fn pick_best_lan_ipv4(ifaces: &[(String, IpAddr)]) -> Option<Ipv4Addr> {
    let mut best: Option<(u8, String, Ipv4Addr)> = None;
    for (name, ip) in ifaces {
        let IpAddr::V4(v4) = *ip else { continue };
        if v4.is_loopback() || v4.is_unspecified() || v4.is_link_local() || is_fake_ip_bench(v4) {
            continue;
        }
        let virt = is_virtual_interface(name);
        let rank: u8 = if !virt && is_primary_lan_interface(name) && v4.is_private() {
            0
        } else if !virt && v4.is_private() {
            1
        } else if !virt && !is_cgnat(v4) {
            2
        } else if is_cgnat(v4) {
            10
        } else if v4.is_private() {
            11
        } else {
            12
        };
        let replace = match &best {
            None => true,
            Some((best_rank, best_name, _)) => {
                (rank, name.as_str()) < (*best_rank, best_name.as_str())
            }
        };
        if replace {
            best = Some((rank, name.clone(), v4));
        }
    }
    best.map(|(_, _, ip)| ip)
}

fn detect_lan_ipv4() -> Option<Ipv4Addr> {
    if let Ok(ifaces) = local_ip_address::list_afinet_netifas() {
        // Allow multi-homed hosts to explicitly select an assigned LAN address.
        if let Some(ip) = std::env::var("LAZYDECK_LAN_IP")
            .ok()
            .and_then(|s| s.parse::<Ipv4Addr>().ok())
        {
            if ip.is_private() && ifaces.iter().any(|(_, addr)| *addr == IpAddr::V4(ip)) {
                return Some(ip);
            }
        }
        if let Some(ip) = pick_best_lan_ipv4(&ifaces) {
            return Some(ip);
        }
    }
    match local_ip_address::local_ip() {
        Ok(IpAddr::V4(v4)) if !v4.is_loopback() && !v4.is_link_local() && !is_fake_ip_bench(v4) => {
            Some(v4)
        }
        _ => None,
    }
}

fn print_banner(payload: &PairingPayload<'_>, show_qr: bool) {
    let host_name = payload.name;
    let lan_ip = payload.host;
    let lan_port = payload.port;
    let usb_port = payload.usb_port;
    println!("\n┌────────────────────────────────────────────────────┐");
    println!("│               LazyDeck Desktop Daemon              │");
    println!("├────────────────────────────────────────────────────┤");
    println!("│ Host   : {:<41} │", host_name);
    println!("│ LAN    : {:<41} │", format!("{}:{}", lan_ip, lan_port));
    println!("│ USB    : iOS usbmuxd -> 127.0.0.1:{:<16} │", usb_port);
    println!("└────────────────────────────────────────────────────┘");

    if show_qr {
        if let Ok(json) = serde_json::to_string(payload) {
            if let Ok(code) = QrCode::new(json.as_bytes()) {
                let rendered = code
                    .render::<unicode::Dense1x2>()
                    .dark_color(unicode::Dense1x2::Light)
                    .light_color(unicode::Dense1x2::Dark)
                    .quiet_zone(true)
                    .build();
                println!("使用 LazyDeck App 扫描下方二维码一键配对：\n{}\n", rendered);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn prefers_en0_private_ip_over_clash_tun_and_tailscale() {
        let ifaces = vec![
            ("lo0".into(), IpAddr::V4(Ipv4Addr::new(127, 0, 0, 1))),
            ("utun4".into(), IpAddr::V4(Ipv4Addr::new(198, 18, 0, 1))),
            ("utun5".into(), IpAddr::V4(Ipv4Addr::new(100, 106, 135, 39))),
            ("en10".into(), IpAddr::V4(Ipv4Addr::new(169, 254, 47, 255))),
            ("en0".into(), IpAddr::V4(Ipv4Addr::new(192, 168, 137, 244))),
        ];
        assert_eq!(
            pick_best_lan_ipv4(&ifaces),
            Some(Ipv4Addr::new(192, 168, 137, 244))
        );
    }

    #[test]
    fn falls_back_to_tailscale_when_no_lan_interface() {
        let ifaces = vec![
            ("lo0".into(), IpAddr::V4(Ipv4Addr::new(127, 0, 0, 1))),
            ("utun4".into(), IpAddr::V4(Ipv4Addr::new(198, 18, 0, 1))),
            ("utun5".into(), IpAddr::V4(Ipv4Addr::new(100, 106, 135, 39))),
        ];
        assert_eq!(
            pick_best_lan_ipv4(&ifaces),
            Some(Ipv4Addr::new(100, 106, 135, 39))
        );
    }

    #[test]
    fn prefers_windows_wlan_over_wsl_vmware_and_virtualbox() {
        let ifaces = vec![
            (
                "vEthernet (WSL (Hyper-V firewall))".into(),
                IpAddr::V4(Ipv4Addr::new(172, 24, 16, 1)),
            ),
            (
                "VMware Network Adapter VMnet8".into(),
                IpAddr::V4(Ipv4Addr::new(192, 168, 136, 1)),
            ),
            (
                "VirtualBox Host-Only Network".into(),
                IpAddr::V4(Ipv4Addr::new(192, 168, 56, 1)),
            ),
            ("FlClash".into(), IpAddr::V4(Ipv4Addr::new(198, 18, 0, 1))),
            ("WLAN".into(), IpAddr::V4(Ipv4Addr::new(192, 168, 1, 88))),
        ];
        assert_eq!(
            pick_best_lan_ipv4(&ifaces),
            Some(Ipv4Addr::new(192, 168, 1, 88))
        );
    }
}
