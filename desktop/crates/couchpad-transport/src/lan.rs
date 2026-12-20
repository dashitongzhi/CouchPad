use crate::{ChannelKind, IncomingConnection};
use anyhow::Result;
use mdns_sd::{ServiceDaemon, ServiceInfo};
use std::net::Ipv4Addr;
use tokio::net::TcpListener;
use tokio::sync::mpsc;
use tracing::{info, warn};

const MDNS_SERVICE_TYPE: &str = "_couchpad._tcp.local.";

pub async fn spawn_lan_listener(
    port: u16,
    enable_mdns: bool,
    advertise_ip: Option<Ipv4Addr>,
    tx: mpsc::Sender<IncomingConnection>,
) -> Result<()> {
    let listener = TcpListener::bind(("0.0.0.0", port)).await?;
    info!(port, advertise_ip = ?advertise_ip, "LAN TCP listener ready");

    if enable_mdns {
        if let Err(err) = start_mdns(port, advertise_ip) {
            warn!(?err, "mDNS advertisement failed (LAN direct IP still works)");
        }
    }

    tokio::spawn(async move {
        loop {
            match listener.accept().await {
                Ok((stream, addr)) => {
                    let _ = stream.set_nodelay(true);
                    let channel = if cfg!(target_os = "macos") && addr.ip().is_loopback() {
                        ChannelKind::Awdl
                    } else {
                        ChannelKind::Lan
                    };
                    let conn = IncomingConnection {
                        channel,
                        peer_label: addr.to_string(),
                        stream: Box::new(stream),
                        on_close: None,
                    };
                    if tx.send(conn).await.is_err() {
                        break;
                    }
                }
                Err(err) => {
                    warn!(?err, "LAN accept error");
                    tokio::time::sleep(std::time::Duration::from_millis(200)).await;
                }
            }
        }
    });

    Ok(())
}

fn start_mdns(port: u16, advertise_ip: Option<Ipv4Addr>) -> Result<()> {
    let mdns = ServiceDaemon::new()?;
    let host = hostname::get()
        .ok()
        .and_then(|h| h.into_string().ok())
        .unwrap_or_else(|| "couchpad-host".to_string());
    let instance_name = format!("CouchPad-{}", host.split('.').next().unwrap_or("Host"));
    let host_fqdn = format!("{}.local.", host.trim_end_matches(".local"));

    let service_info = if let Some(ip) = advertise_ip {
        ServiceInfo::new(
            MDNS_SERVICE_TYPE,
            &instance_name,
            &host_fqdn,
            ip.to_string(),
            port,
            None,
        )?
    } else {
        ServiceInfo::new(
            MDNS_SERVICE_TYPE,
            &instance_name,
            &host_fqdn,
            "",
            port,
            None,
        )?
        .enable_addr_auto()
    };

    mdns.register(service_info)?;
    // Keep daemon alive for process lifetime
    std::mem::forget(mdns);
    info!(
        service = MDNS_SERVICE_TYPE,
        instance = %instance_name,
        ip = ?advertise_ip,
        port,
        "mDNS advertised"
    );
    Ok(())
}
