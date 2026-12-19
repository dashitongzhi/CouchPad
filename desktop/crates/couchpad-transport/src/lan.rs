use crate::{ChannelKind, IncomingConnection};
use anyhow::Result;
use mdns_sd::{ServiceDaemon, ServiceInfo};
use tokio::net::TcpListener;
use tokio::sync::mpsc;
use tracing::{info, warn};

const MDNS_SERVICE_TYPE: &str = "_couchpad._tcp.local.";

pub async fn spawn_lan_listener(
    port: u16,
    enable_mdns: bool,
    tx: mpsc::Sender<IncomingConnection>,
) -> Result<()> {
    let listener = TcpListener::bind(("0.0.0.0", port)).await?;
    info!(port, "LAN TCP listener ready");

    if enable_mdns {
        if let Err(err) = start_mdns(port) {
            warn!(?err, "mDNS advertisement failed (LAN direct IP still works)");
        }
    }

    tokio::spawn(async move {
        loop {
            match listener.accept().await {
                Ok((stream, addr)) => {
                    let _ = stream.set_nodelay(true);
                    let conn = IncomingConnection {
                        channel: ChannelKind::Lan,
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

fn start_mdns(port: u16) -> Result<()> {
    let mdns = ServiceDaemon::new()?;
    let host = hostname::get()
        .ok()
        .and_then(|h| h.into_string().ok())
        .unwrap_or_else(|| "couchpad-host".to_string());
    let instance_name = format!("CouchPad-{}", host.split('.').next().unwrap_or("Host"));
    let host_fqdn = format!("{}.local.", host.trim_end_matches(".local"));

    let service_info = ServiceInfo::new(
        MDNS_SERVICE_TYPE,
        &instance_name,
        &host_fqdn,
        "",
        port,
        None,
    )?
    .enable_addr_auto();

    mdns.register(service_info)?;
    // Keep daemon alive for process lifetime
    std::mem::forget(mdns);
    info!(service = MDNS_SERVICE_TYPE, instance = %instance_name, port, "mDNS advertised");
    Ok(())
}
