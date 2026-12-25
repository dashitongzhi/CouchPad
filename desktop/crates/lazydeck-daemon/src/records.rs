use aes_gcm::{aead::Aead, Aes256Gcm, KeyInit, Nonce};
use anyhow::{ensure, Result};
use lazydeck_protocol::{compute_hmac_hex, encode_frame, read_frame, Frame};
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};

pub struct Records {
    cipher: Aes256Gcm,
    sequence: u64,
}

impl Records {
    pub fn new(token: &str, direction: &str, context: &str) -> Self {
        let key = hex::decode(compute_hmac_hex(
            token,
            &format!("LD2:{direction}:{context}"),
        ))
        .unwrap();
        Self {
            cipher: Aes256Gcm::new_from_slice(&key).unwrap(),
            sequence: 0,
        }
    }
    fn nonce(&mut self) -> Result<[u8; 12]> {
        let mut bytes = [0; 12];
        bytes[4..].copy_from_slice(&self.sequence.to_be_bytes());
        self.sequence = self
            .sequence
            .checked_add(1)
            .ok_or_else(|| anyhow::anyhow!("record limit"))?;
        Ok(bytes)
    }
    pub async fn send(&mut self, w: &mut (impl AsyncWrite + Unpin), frame: &Frame) -> Result<()> {
        let bytes = encode_frame(frame)?;
        let nonce = self.nonce()?;
        let sealed = self
            .cipher
            .encrypt(Nonce::from_slice(&nonce), bytes.as_slice())
            .map_err(|_| anyhow::anyhow!("record encryption"))?;
        tokio::time::timeout(super::session::WRITE_TIMEOUT, async {
            w.write_u8(254).await?;
            w.write_u16_le((bytes.len() - 3) as u16).await?;
            w.write_all(&sealed).await?;
            w.flush().await
        })
        .await??;
        Ok(())
    }
    pub async fn receive(&mut self, r: &mut (impl AsyncRead + Unpin)) -> Result<Option<Frame>> {
        ensure!(r.read_u8().await? == 254, "expected encrypted record");
        let size = r.read_u16_le().await? as usize;
        let mut bytes = vec![0; size + 19];
        r.read_exact(&mut bytes).await?;
        let nonce = self.nonce()?;
        let plain = self
            .cipher
            .decrypt(Nonce::from_slice(&nonce), bytes.as_slice())
            .map_err(|_| anyhow::anyhow!("record authentication"))?;
        ensure!(u16::from_le_bytes([plain[1], plain[2]]) as usize == size);
        Ok(read_frame(&mut plain.as_slice()).await?)
    }
}

pub struct Channel(Option<Records>);
impl Channel {
    pub fn new(token: &str, direction: &str, context: Option<&str>) -> Self {
        Self(context.map(|value| Records::new(token, direction, value)))
    }
    pub async fn send(&mut self, w: &mut (impl AsyncWrite + Unpin), frame: &Frame) -> Result<()> {
        if let Some(records) = self.0.as_mut() {
            return records.send(w, frame).await;
        }
        tokio::time::timeout(
            super::session::WRITE_TIMEOUT,
            lazydeck_protocol::write_frame(w, frame),
        )
        .await??;
        Ok(())
    }
    pub async fn receive(&mut self, r: &mut (impl AsyncRead + Unpin)) -> Result<Option<Frame>> {
        if let Some(records) = self.0.as_mut() {
            return records.receive(r).await;
        }
        Ok(read_frame(r).await?)
    }
}
