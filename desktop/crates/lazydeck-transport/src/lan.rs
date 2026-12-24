use crate::{ChannelKind, IncomingConnection};
use anyhow::Result;
use mdns_sd::{ServiceDaemon, ServiceInfo};
use std::net::Ipv4Addr;
use tokio::net::TcpListener;
use tokio::sync::mpsc;
use tracing::{info, warn};

const MDNS_SERVICE_TYPE: &str = "_lazydeck._tcp.local.";

pub struct MdnsAdvertiser {
    mdns: ServiceDaemon,
    port: u16,
    instance_name: String,
    host_fqdn: String,
    last_ip: Option<Ipv4Addr>,
}

impl MdnsAdvertiser {
    pub fn start(port: u16, host_name: &str, advertise_ip: Option<Ipv4Addr>) -> Result<Self> {
        let mdns = ServiceDaemon::new()?;
        let raw_host = hostname::get()
            .ok()
            .and_then(|h| h.into_string().ok())
            .unwrap_or_else(|| "lazydeck-host".to_string());
        let trimmed_name = host_name.trim();
        let display_label = if !trimmed_name.is_empty() {
            trimmed_name.to_string()
        } else {
            raw_host.split('.').next().unwrap_or("Host").to_string()
        };
        let instance_name = format!("LazyDeck-{}", display_label);
        let fqdn_base = raw_host
            .trim_end_matches('.')
            .trim_end_matches(".local")
            .trim_end_matches(".LOCAL")
            .trim_end_matches('.');
        let fqdn_base = if fqdn_base.is_empty() {
            "lazydeck-host"
        } else {
            fqdn_base
        };
        let host_fqdn = format!("{}.local.", fqdn_base);

        let mut adv = Self {
            mdns,
            port,
            instance_name,
            host_fqdn,
            last_ip: None,
        };
        adv.register(advertise_ip)?;
        Ok(adv)
    }

    pub fn shutdown(self) {
        let _ = self.mdns.shutdown();
    }

    pub fn update_ip(&mut self, advertise_ip: Option<Ipv4Addr>) -> Result<bool> {
        if advertise_ip == self.last_ip {
            return Ok(false);
        }
        let prev = self.last_ip;
        self.register(advertise_ip)?;
        info!(
            service = MDNS_SERVICE_TYPE,
            instance = %self.instance_name,
            prev_ip = ?prev,
            new_ip = ?advertise_ip,
            port = self.port,
            "mDNS re-advertised after LAN IP change"
        );
        Ok(true)
    }

    fn register(&mut self, advertise_ip: Option<Ipv4Addr>) -> Result<()> {
        let service_info = if let Some(ip) = advertise_ip {
            ServiceInfo::new(
                MDNS_SERVICE_TYPE,
                &self.instance_name,
                &self.host_fqdn,
                ip.to_string(),
                self.port,
                None,
            )?
        } else {
            ServiceInfo::new(
                MDNS_SERVICE_TYPE,
                &self.instance_name,
                &self.host_fqdn,
                "",
                self.port,
                None,
            )?
            .enable_addr_auto()
        };

        self.mdns.register(service_info)?;
        self.last_ip = advertise_ip;
        Ok(())
    }
}

pub async fn spawn_lan_listener(
    port: u16,
    host_name: &str,
    enable_mdns: bool,
    advertise_ip: Option<Ipv4Addr>,
    tx: mpsc::Sender<IncomingConnection>,
) -> Result<Option<MdnsAdvertiser>> {
    let listener = TcpListener::bind(("0.0.0.0", port)).await?;
    info!(port, advertise_ip = ?advertise_ip, "LAN TCP listener ready");

    let advertiser = if enable_mdns {
        match MdnsAdvertiser::start(port, host_name, advertise_ip) {
            Ok(adv) => {
                info!(
                    service = MDNS_SERVICE_TYPE,
                    instance = %adv.instance_name,
                    ip = ?advertise_ip,
                    port,
                    "mDNS advertised"
                );
                Some(adv)
            }
            Err(err) => {
                warn!(
                    ?err,
                    "mDNS advertisement failed (LAN direct IP still works)"
                );
                None
            }
        }
    } else {
        None
    };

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

    Ok(advertiser)
}
