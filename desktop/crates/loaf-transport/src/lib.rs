pub mod awdl;
pub mod ble;
pub mod lan;
pub mod usbmux;

use tokio::io::{AsyncRead, AsyncWrite};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ChannelKind {
    Lan,
    Usb,
    Awdl,
    Ble,
}

impl ChannelKind {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Lan => "LAN",
            Self::Usb => "USB",
            Self::Awdl => "AWDL",
            Self::Ble => "BLE",
        }
    }
}

pub trait AsyncStream: AsyncRead + AsyncWrite + Unpin + Send {}
impl<T: AsyncRead + AsyncWrite + Unpin + Send> AsyncStream for T {}

pub struct IncomingConnection {
    pub channel: ChannelKind,
    pub peer_label: String,
    pub stream: Box<dyn AsyncStream>,
    /// Optional oneshot notified when this session ends (used by usbmux reconnect loop).
    pub on_close: Option<tokio::sync::oneshot::Sender<()>>,
}
