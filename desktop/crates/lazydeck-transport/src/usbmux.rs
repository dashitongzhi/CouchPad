use crate::{AsyncStream, ChannelKind, IncomingConnection};
use anyhow::{anyhow, bail, Result};
use plist::Value;
use std::collections::HashMap;
use std::time::Duration;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::sync::{mpsc, oneshot};
use tokio::task::JoinHandle;
use tracing::{debug, info};

const USBMUX_VERSION_PLIST: u32 = 1;
const USBMUX_MSG_PLIST: u32 = 8;

async fn connect_usbmux_socket() -> Result<Box<dyn AsyncStream>> {
    #[cfg(unix)]
    {
        let stream = tokio::net::UnixStream::connect("/var/run/usbmuxd").await?;
        Ok(Box::new(stream))
    }
    #[cfg(windows)]
    {
        let stream = tokio::net::TcpStream::connect(("127.0.0.1", 27015)).await?;
        let _ = stream.set_nodelay(true);
        Ok(Box::new(stream))
    }
}

async fn send_plist_packet<S: AsyncStream + ?Sized>(
    stream: &mut S,
    tag: u32,
    dict: plist::Dictionary,
) -> Result<()> {
    let mut xml = Vec::new();
    plist::to_writer_xml(&mut xml, &Value::Dictionary(dict))?;
    let total_len = (16 + xml.len()) as u32;

    let mut header = [0u8; 16];
    header[0..4].copy_from_slice(&total_len.to_le_bytes());
    header[4..8].copy_from_slice(&USBMUX_VERSION_PLIST.to_le_bytes());
    header[8..12].copy_from_slice(&USBMUX_MSG_PLIST.to_le_bytes());
    header[12..16].copy_from_slice(&tag.to_le_bytes());

    stream.write_all(&header).await?;
    stream.write_all(&xml).await?;
    stream.flush().await?;
    Ok(())
}

async fn recv_plist_packet<S: AsyncStream + ?Sized>(stream: &mut S) -> Result<plist::Dictionary> {
    let mut header = [0u8; 16];
    stream.read_exact(&mut header).await?;
    let total_len = u32::from_le_bytes(header[0..4].try_into()?) as usize;
    if !(16..=1024 * 1024).contains(&total_len) {
        bail!("invalid usbmuxd packet length: {}", total_len);
    }
    let body_len = total_len - 16;
    let mut body = vec![0u8; body_len];
    stream.read_exact(&mut body).await?;

    let val = plist::from_bytes::<Value>(&body)?;
    val.into_dictionary()
        .ok_or_else(|| anyhow!("usbmuxd response is not a plist dictionary"))
}

/// Spawn a background watcher that monitors iOS devices over USB (`usbmuxd`)
/// and automatically opens a TCP tunnel to `mobile_port` inside the iOS app.
pub fn spawn_usbmux_watcher(mobile_port: u16, tx: mpsc::Sender<IncomingConnection>) {
    tokio::spawn(async move {
        loop {
            if let Err(err) = run_usbmux_listen_loop(mobile_port, tx.clone()).await {
                debug!(
                    ?err,
                    "usbmuxd watcher disconnected or unavailable; retrying in 3s"
                );
                tokio::time::sleep(Duration::from_secs(3)).await;
            }
        }
    });
}

async fn run_usbmux_listen_loop(
    mobile_port: u16,
    tx: mpsc::Sender<IncomingConnection>,
) -> Result<()> {
    let mut control = connect_usbmux_socket().await?;
    let mut listen_req = plist::Dictionary::new();
    listen_req.insert("MessageType".into(), Value::String("Listen".into()));
    listen_req.insert(
        "ClientVersionString".into(),
        Value::String("lazydeck-0.1".into()),
    );
    listen_req.insert("ProgName".into(), Value::String("lazydeck".into()));

    send_plist_packet(&mut *control, 1, listen_req).await?;
    let reply = recv_plist_packet(&mut *control).await?;
    let result_num = reply
        .get("Number")
        .and_then(|v| v.as_signed_integer())
        .unwrap_or(-1);
    if result_num != 0 {
        bail!("usbmuxd Listen failed with code {}", result_num);
    }

    info!(
        mobile_port,
        "USB usbmuxd watcher active (awaiting iOS device)"
    );
    struct DeviceTasksGuard(HashMap<i64, JoinHandle<()>>);
    impl Drop for DeviceTasksGuard {
        fn drop(&mut self) {
            for (_, handle) in self.0.drain() {
                handle.abort();
            }
        }
    }
    let mut device_tasks = DeviceTasksGuard(HashMap::new());

    loop {
        let msg = recv_plist_packet(&mut *control).await?;
        let msg_type = msg
            .get("MessageType")
            .and_then(|v| v.as_string())
            .unwrap_or("");

        match msg_type {
            "Attached" => {
                let device_id = match msg.get("DeviceID").and_then(|v| v.as_signed_integer()) {
                    Some(id) => id,
                    None => continue,
                };
                let conn_type = msg
                    .get("Properties")
                    .and_then(|v| v.as_dictionary())
                    .and_then(|d| d.get("ConnectionType"))
                    .and_then(|v| v.as_string())
                    .unwrap_or("USB");

                if conn_type != "USB" {
                    debug!(device_id, conn_type, "ignoring non-USB usbmuxd attachment");
                    continue;
                }

                let serial = msg
                    .get("Properties")
                    .and_then(|v| v.as_dictionary())
                    .and_then(|d| d.get("SerialNumber"))
                    .and_then(|v| v.as_string())
                    .unwrap_or("iOS")
                    .to_string();

                info!(device_id, serial = %serial, "iOS USB device attached");

                if let Some(old) = device_tasks.0.remove(&device_id) {
                    old.abort();
                }

                let tx_clone = tx.clone();
                let handle = tokio::spawn(async move {
                    run_device_connector(device_id, serial, mobile_port, tx_clone).await;
                });
                device_tasks.0.insert(device_id, handle);
            }
            "Detached" => {
                if let Some(device_id) = msg.get("DeviceID").and_then(|v| v.as_signed_integer()) {
                    info!(device_id, "iOS USB device detached");
                    if let Some(handle) = device_tasks.0.remove(&device_id) {
                        handle.abort();
                    }
                }
            }
            other => {
                debug!(msg_type = other, "ignoring usbmuxd event");
            }
        }
    }
}

async fn run_device_connector(
    device_id: i64,
    serial: String,
    mobile_port: u16,
    tx: mpsc::Sender<IncomingConnection>,
) {
    let short_serial = if serial.len() > 8 {
        &serial[..8]
    } else {
        &serial
    };

    loop {
        match open_usb_tunnel(device_id, mobile_port).await {
            Ok(stream) => {
                info!(
                    device_id,
                    mobile_port, "USB tunnel connected to iOS LazyDeck"
                );
                let (close_tx, close_rx) = oneshot::channel();
                let conn = IncomingConnection {
                    channel: ChannelKind::Usb,
                    peer_label: format!("USB:{}", short_serial),
                    stream,
                    on_close: Some(close_tx),
                };
                if tx.send(conn).await.is_err() {
                    break;
                }
                // Wait until the session terminates before attempting to reconnect
                let _ = close_rx.await;
                tokio::time::sleep(Duration::from_millis(800)).await;
            }
            Err(err) => {
                // Usually means the iOS app isn't open/listening on mobile_port yet
                debug!(
                    device_id,
                    ?err,
                    "USB tunnel connect pending (is LazyDeck open on iPhone?)"
                );
                tokio::time::sleep(Duration::from_millis(1500)).await;
            }
        }
    }
}

async fn open_usb_tunnel(device_id: i64, mobile_port: u16) -> Result<Box<dyn AsyncStream>> {
    let mut stream = connect_usbmux_socket().await?;
    // usbmuxd expects PortNumber in network byte order (big-endian u16 stored as integer)
    let port_be = mobile_port.to_be() as u64;

    let mut req = plist::Dictionary::new();
    req.insert("MessageType".into(), Value::String("Connect".into()));
    req.insert("DeviceID".into(), Value::Integer(device_id.into()));
    req.insert("PortNumber".into(), Value::Integer(port_be.into()));
    req.insert(
        "ClientVersionString".into(),
        Value::String("lazydeck-0.1".into()),
    );
    req.insert("ProgName".into(), Value::String("lazydeck".into()));

    send_plist_packet(&mut *stream, 2, req).await?;
    let reply = recv_plist_packet(&mut *stream).await?;
    let code = reply
        .get("Number")
        .and_then(|v| v.as_signed_integer())
        .unwrap_or(-1);
    if code != 0 {
        debug!(
            device_id,
            code, "usbmuxd Connect refused (app not listening yet)"
        );
        bail!("usbmuxd Connect returned {}", code);
    }

    Ok(stream)
}
