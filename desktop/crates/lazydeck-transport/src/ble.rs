//! BLE central. GATT packet boundaries have no meaning to the session codec.
use crate::{ChannelKind, IncomingConnection};
use anyhow::{Context, Result};
use btleplug::{
    api::{
        Central, CharPropFlags, Manager as _, Peripheral as _, ScanFilter, ValueNotification,
        WriteType,
    },
    platform::{Manager, Peripheral},
};
use futures_util::{Stream, StreamExt};
use std::{collections::HashSet, time::Duration};
use tokio::{
    io::{self, AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt},
    sync::mpsc,
    task::JoinSet,
    time::{sleep, timeout},
};
use tracing::{info, warn};
use uuid::{uuid, Uuid};

const SERVICE: Uuid = uuid!("68000001-8e22-4b11-9c33-123456789abc");
const PHONE_RX: Uuid = uuid!("68000002-8e22-4b11-9c33-123456789abc");
const PHONE_TX: Uuid = uuid!("68000003-8e22-4b11-9c33-123456789abc");
const CHUNK: usize = 20;
const RETRY: Duration = Duration::from_secs(3);

pub fn spawn_ble_central(tx: mpsc::Sender<IncomingConnection>) {
    tokio::spawn(async move {
        while !tx.is_closed() {
            if let Err(err) = scan(&tx).await {
                warn!("BLE scan failed, retrying: {err:#}");
                sleep(RETRY).await;
            }
        }
    });
}

async fn scan(tx: &mpsc::Sender<IncomingConnection>) -> Result<()> {
    let manager = Manager::new().await?;
    let adapter = manager
        .adapters()
        .await?
        .into_iter()
        .next()
        .context("no Bluetooth adapter")?;
    adapter
        .start_scan(ScanFilter {
            services: vec![SERVICE],
        })
        .await?;
    info!("BLE central scanning for LazyDeck");
    let mut active = HashSet::new();
    let mut sessions = JoinSet::new();
    while !tx.is_closed() {
        while let Some(done) = sessions.try_join_next() {
            active.remove(&done?);
        }
        for phone in adapter.peripherals().await? {
            let id = phone.id();
            // Some platforms cache devices unrelated to the current scan.
            if active.contains(&id)
                || !phone
                    .properties()
                    .await
                    .ok()
                    .flatten()
                    .is_some_and(|p| p.services.contains(&SERVICE))
            {
                continue;
            }
            active.insert(id.clone());
            let tx = tx.clone();
            sessions.spawn(async move {
                if let Err(err) = session(&phone, tx).await {
                    warn!("BLE {id} session ended: {err:#}");
                }
                let _ = timeout(RETRY, phone.disconnect()).await;
                sleep(RETRY).await;
                id
            });
        }
        sleep(Duration::from_secs(1)).await;
    }
    adapter.stop_scan().await?;
    Ok(())
}

async fn session(phone: &Peripheral, tx: mpsc::Sender<IncomingConnection>) -> Result<()> {
    let (rx, write_type, notifications) = timeout(Duration::from_secs(20), async {
        phone.connect().await?;
        phone.discover_services().await?;
        let chars = phone.characteristics();
        let find = |uuid, flag| {
            chars
                .iter()
                .find(|c| {
                    c.service_uuid == SERVICE && c.uuid == uuid && c.properties.contains(flag)
                })
                .cloned()
        };
        let rx = find(PHONE_RX, CharPropFlags::WRITE)
            .or_else(|| find(PHONE_RX, CharPropFlags::WRITE_WITHOUT_RESPONSE))
            .context("missing BLE write characteristic")?;
        let write_type = if rx.properties.contains(CharPropFlags::WRITE) {
            WriteType::WithResponse
        } else {
            WriteType::WithoutResponse
        };
        let notify =
            find(PHONE_TX, CharPropFlags::NOTIFY).context("missing BLE notify characteristic")?;
        let notifications = phone.notifications().await?;
        phone.subscribe(&notify).await?;
        Ok::<_, anyhow::Error>((rx, write_type, notifications))
    })
    .await
    .context("BLE setup timed out")??;

    // Publishing the stream starts the daemon's AUTH_CHALLENGE immediately.
    let (stream, bridge) = io::duplex(8192);
    tx.send(IncomingConnection {
        channel: ChannelKind::Ble,
        peer_label: phone.id().to_string(),
        stream: Box::new(stream),
        on_close: None,
    })
    .await
    .map_err(|_| anyhow::anyhow!("daemon stopped"))?;

    let (reader, writer) = io::split(bridge);
    let rx = &rx;
    // Keep both directions independent even when a GATT write is pending.
    tokio::select! {
        result = receive(notifications, writer) => result,
        result = transmit(reader, |bytes| async move {
            timeout(Duration::from_secs(5), phone.write(rx, &bytes, write_type)).await??;
            if write_type == WriteType::WithoutResponse {
                sleep(Duration::from_millis(8)).await;
            }
            Ok(())
        }) => result,
        result = async {
            loop {
                sleep(Duration::from_secs(1)).await;
                if !timeout(RETRY, phone.is_connected()).await?? {
                    return Ok(());
                }
            }
        } => result,
    }
}

async fn transmit<F: std::future::Future<Output = Result<()>>>(
    mut reader: impl AsyncRead + Unpin,
    mut send: impl FnMut(Vec<u8>) -> F,
) -> Result<()> {
    let mut buf = [0; CHUNK];
    loop {
        let n = reader.read(&mut buf).await?;
        if n == 0 {
            return Ok(());
        }
        send(buf[..n].to_vec()).await?;
    }
}

async fn receive(
    mut notifications: impl Stream<Item = ValueNotification> + Unpin,
    mut writer: impl AsyncWrite + Unpin,
) -> Result<()> {
    while let Some(packet) = notifications.next().await {
        if packet.service_uuid == SERVICE && packet.uuid == PHONE_TX {
            writer.write_all(&packet.value).await?;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn raw_chunks_round_trip_without_headers_or_padding() {
        let bytes: Vec<u8> = (0..43).collect();
        let mut packets = Vec::new();
        transmit(bytes.as_slice(), |value| {
            packets.push(ValueNotification {
                service_uuid: SERVICE,
                uuid: PHONE_TX,
                value,
            });
            std::future::ready(Ok(()))
        })
        .await
        .unwrap();
        assert_eq!(
            packets.iter().map(|p| p.value.len()).collect::<Vec<_>>(),
            [20, 20, 3]
        );
        packets.push(ValueNotification {
            service_uuid: SERVICE,
            uuid: PHONE_RX,
            value: vec![99],
        });
        packets.push(ValueNotification {
            service_uuid: Uuid::nil(),
            uuid: PHONE_TX,
            value: vec![98],
        });
        let mut received = Vec::new();
        receive(futures_util::stream::iter(packets), &mut received)
            .await
            .unwrap();
        assert_eq!(received, bytes);
    }
}
