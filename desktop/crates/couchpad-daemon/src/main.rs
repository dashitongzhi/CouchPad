mod actions;
mod config;
mod session;

use anyhow::Result;
use clap::Parser;
use config::{load_or_init_config, spawn_config_watcher, ConfigSnapshot};
use couchpad_input::create_backend;
use couchpad_transport::{
    awdl::spawn_awdl_bridge, lan::spawn_lan_listener, usbmux::spawn_usbmux_watcher,
};
use qrcode::render::unicode;
use qrcode::QrCode;
use serde::Serialize;
use std::path::PathBuf;
use std::sync::Arc;
use tokio::sync::{mpsc, watch};
use tracing::{info, warn};

#[derive(Parser, Debug)]
#[command(name = "couchpad-daemon", about = "CouchPad zero-relay desktop daemon")]
struct Cli {
    /// Path to config.yaml
    #[arg(short, long, default_value = "config.yaml")]
    config: PathBuf,

    /// Do not print pairing QR code in terminal
    #[arg(long)]
    no_qr: bool,

    /// Disable USB usbmuxd watcher
    #[arg(long)]
    no_usb: bool,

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
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info")),
        )
        .init();

    let cli = Cli::parse();
    let cfg = load_or_init_config(&cli.config)?;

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

    let host_name = if !cfg.server.name.trim().is_empty() {
        cfg.server.name.trim().to_string()
    } else {
        hostname::get()
            .ok()
            .and_then(|h| h.into_string().ok())
            .map(|h| h.trim_end_matches(".local").to_string())
            .unwrap_or_else(|| "CouchPad-Host".to_string())
    };

    let lan_ip = local_ip_address::local_ip()
        .map(|ip| ip.to_string())
        .unwrap_or_else(|_| "127.0.0.1".to_string());

    print_banner(
        &host_name,
        &lan_ip,
        cfg.server.lan_port,
        cfg.server.usb_mobile_port,
        &cfg.auth.token,
        !cli.no_qr,
    );

    let initial_snap = Arc::new(ConfigSnapshot::from_config(1, cfg.clone()));
    let (cfg_tx, cfg_rx) = watch::channel(initial_snap);
    spawn_config_watcher(cli.config.clone(), cfg_tx)?;

    let (conn_tx, mut conn_rx) = mpsc::channel(32);

    spawn_lan_listener(
        cfg.server.lan_port,
        cfg.server.enable_mdns && !cli.no_mdns,
        conn_tx.clone(),
    )
    .await?;

    if cfg.server.enable_usbmux && !cli.no_usb {
        spawn_usbmux_watcher(cfg.server.usb_mobile_port, conn_tx.clone());
    }

    // Keep AWDL P2P bridge child alive for daemon lifetime (auto-killed on drop)
    let _awdl_child = spawn_awdl_bridge(cfg.server.lan_port, host_name.clone());

    info!("CouchPad daemon running. Press Ctrl+C to stop.");

    loop {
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
                info!("Ctrl+C received, shutting down CouchPad daemon");
                break;
            }
        }
    }

    Ok(())
}

fn print_banner(
    host_name: &str,
    lan_ip: &str,
    lan_port: u16,
    usb_port: u16,
    token: &str,
    show_qr: bool,
) {
    println!("\n┌────────────────────────────────────────────────────┐");
    println!("│               CouchPad Desktop Daemon              │");
    println!("├────────────────────────────────────────────────────┤");
    println!("│ Host   : {:<41} │", host_name);
    println!("│ LAN    : {:<41} │", format!("{}:{}", lan_ip, lan_port));
    println!("│ USB    : iOS usbmuxd -> 127.0.0.1:{:<16} │", usb_port);
    println!("│ Token  : {}...{} │", &token[..12.min(token.len())], &token[token.len().saturating_sub(8)..]);
    println!("└────────────────────────────────────────────────────┘");
    println!("Full Token: {}\n", token);

    if show_qr {
        let payload = PairingPayload {
            host: lan_ip,
            port: lan_port,
            usb_port,
            token,
            name: host_name,
        };
        if let Ok(json) = serde_json::to_string(&payload) {
            if let Ok(code) = QrCode::new(json.as_bytes()) {
                let rendered = code
                    .render::<unicode::Dense1x2>()
                    .dark_color(unicode::Dense1x2::Light)
                    .light_color(unicode::Dense1x2::Dark)
                    .quiet_zone(true)
                    .build();
                println!("使用 CouchPad App 扫描下方二维码一键配对：\n{}\n", rendered);
            }
        }
    }
}
