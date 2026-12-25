use serde::{Deserialize, Serialize};
use thiserror::Error;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};

pub const PROTOCOL_VERSION: u8 = 2;
pub const MAX_PAYLOAD_LEN: usize = 65535;

#[derive(Debug, Error)]
pub enum ProtocolError {
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("json error: {0}")]
    Json(#[from] serde_json::Error),
    #[error("unknown message type: 0x{0:02x}")]
    UnknownMsgType(u8),
    #[error(
        "invalid binary payload length for 0x{msg_type:02x}: expected {expected}, got {actual}"
    )]
    InvalidBinaryLength {
        msg_type: u8,
        expected: usize,
        actual: usize,
    },
    #[error("invalid enum value {value} for {field}")]
    InvalidEnumValue { field: &'static str, value: u8 },
    #[error("payload too large: {0} bytes (max 65535)")]
    PayloadTooLarge(usize),
}

#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MsgType {
    AuthChallenge = 0x01,
    AuthResponse = 0x02,
    AuthResult = 0x03,
    Ping = 0x04,
    Pong = 0x05,
    ConfigSync = 0x06,
    MouseMove = 0x10,
    MouseButton = 0x11,
    MouseScroll = 0x12,
    ActionTrigger = 0x20,
    ActionResult = 0x21,
    KeyText = 0x22,
}

impl TryFrom<u8> for MsgType {
    type Error = ProtocolError;

    fn try_from(value: u8) -> Result<Self, Self::Error> {
        match value {
            0x01 => Ok(Self::AuthChallenge),
            0x02 => Ok(Self::AuthResponse),
            0x03 => Ok(Self::AuthResult),
            0x04 => Ok(Self::Ping),
            0x05 => Ok(Self::Pong),
            0x06 => Ok(Self::ConfigSync),
            0x10 => Ok(Self::MouseMove),
            0x11 => Ok(Self::MouseButton),
            0x12 => Ok(Self::MouseScroll),
            0x20 => Ok(Self::ActionTrigger),
            0x21 => Ok(Self::ActionResult),
            0x22 => Ok(Self::KeyText),
            other => Err(ProtocolError::UnknownMsgType(other)),
        }
    }
}

#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MouseButtonKind {
    Left = 0,
    Right = 1,
    Middle = 2,
}

impl TryFrom<u8> for MouseButtonKind {
    type Error = ProtocolError;

    fn try_from(value: u8) -> Result<Self, Self::Error> {
        match value {
            0 => Ok(Self::Left),
            1 => Ok(Self::Right),
            2 => Ok(Self::Middle),
            other => Err(ProtocolError::InvalidEnumValue {
                field: "mouse_button",
                value: other,
            }),
        }
    }
}

#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MouseButtonAction {
    Up = 0,
    Down = 1,
    Click = 2,
    DoubleClick = 3,
}

impl TryFrom<u8> for MouseButtonAction {
    type Error = ProtocolError;

    fn try_from(value: u8) -> Result<Self, Self::Error> {
        match value {
            0 => Ok(Self::Up),
            1 => Ok(Self::Down),
            2 => Ok(Self::Click),
            3 => Ok(Self::DoubleClick),
            other => Err(ProtocolError::InvalidEnumValue {
                field: "mouse_action",
                value: other,
            }),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AuthChallengePayload {
    pub nonce: String,
    pub proto: u8,
    pub host: String,
    pub os: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AuthResponsePayload {
    pub hmac: String,
    #[serde(default)]
    pub client_nonce: Option<String>,
    pub client: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AuthResultPayload {
    pub host: String,
    pub os: String,
    pub ok: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ActionItemDto {
    pub id: String,
    pub label: String,
    pub icon: String,
    pub accent: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ConfigGroupDto {
    pub id: String,
    pub name: String,
    pub items: Vec<ActionItemDto>,
}

#[derive(Debug, Clone, Copy, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum AudioInputAvailability {
    Active,
    Disabled,
    Unplugged,
    NotPresent,
    #[default]
    Unknown,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AudioInputDeviceDto {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub is_default: bool,
    #[serde(default)]
    pub available: bool,
    #[serde(default)]
    pub state: AudioInputAvailability,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ConfigSyncPayload {
    pub version: u64,
    pub default_sensitivity: f32,
    pub natural_scroll: bool,
    pub groups: Vec<ConfigGroupDto>,
    #[serde(default)]
    pub audio_inputs: Vec<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub audio_input_devices: Vec<AudioInputDeviceDto>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ActionTriggerPayload {
    pub id: String,
    #[serde(default)]
    pub req_id: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ActionResultPayload {
    pub req_id: u32,
    pub ok: bool,
    #[serde(default)]
    pub message: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct KeyTextPayload {
    pub text: String,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Frame {
    AuthChallenge(AuthChallengePayload),
    AuthResponse(AuthResponsePayload),
    AuthResult(AuthResultPayload),
    Ping(u64),
    Pong(u64),
    ConfigSync(ConfigSyncPayload),
    MouseMove {
        dx: i16,
        dy: i16,
    },
    MouseButton {
        button: MouseButtonKind,
        action: MouseButtonAction,
    },
    MouseScroll {
        dx: i16,
        dy: i16,
    },
    ActionTrigger(ActionTriggerPayload),
    ActionResult(ActionResultPayload),
    KeyText(KeyTextPayload),
}

/// Encode a frame into `[MsgType: 1B][PayloadLen: 2B LE][Payload]`.
pub fn encode_frame(frame: &Frame) -> Result<Vec<u8>, ProtocolError> {
    let (msg_type, payload): (MsgType, Vec<u8>) = match frame {
        Frame::AuthChallenge(p) => (MsgType::AuthChallenge, serde_json::to_vec(p)?),
        Frame::AuthResponse(p) => (MsgType::AuthResponse, serde_json::to_vec(p)?),
        Frame::AuthResult(p) => (MsgType::AuthResult, serde_json::to_vec(p)?),
        Frame::Ping(ts) => (MsgType::Ping, ts.to_le_bytes().to_vec()),
        Frame::Pong(ts) => (MsgType::Pong, ts.to_le_bytes().to_vec()),
        Frame::ConfigSync(p) => (MsgType::ConfigSync, serde_json::to_vec(p)?),
        Frame::MouseMove { dx, dy } => {
            let mut buf = Vec::with_capacity(4);
            buf.extend_from_slice(&dx.to_le_bytes());
            buf.extend_from_slice(&dy.to_le_bytes());
            (MsgType::MouseMove, buf)
        }
        Frame::MouseButton { button, action } => {
            (MsgType::MouseButton, vec![*button as u8, *action as u8])
        }
        Frame::MouseScroll { dx, dy } => {
            let mut buf = Vec::with_capacity(4);
            buf.extend_from_slice(&dx.to_le_bytes());
            buf.extend_from_slice(&dy.to_le_bytes());
            (MsgType::MouseScroll, buf)
        }
        Frame::ActionTrigger(p) => (MsgType::ActionTrigger, serde_json::to_vec(p)?),
        Frame::ActionResult(p) => (MsgType::ActionResult, serde_json::to_vec(p)?),
        Frame::KeyText(p) => (MsgType::KeyText, serde_json::to_vec(p)?),
    };

    if payload.len() > MAX_PAYLOAD_LEN {
        return Err(ProtocolError::PayloadTooLarge(payload.len()));
    }

    let mut out = Vec::with_capacity(3 + payload.len());
    out.push(msg_type as u8);
    out.extend_from_slice(&(payload.len() as u16).to_le_bytes());
    out.extend_from_slice(&payload);
    Ok(out)
}

/// Decode a frame given its message type and raw payload bytes.
pub fn decode_payload(msg_type: MsgType, payload: &[u8]) -> Result<Frame, ProtocolError> {
    match msg_type {
        MsgType::AuthChallenge => Ok(Frame::AuthChallenge(serde_json::from_slice(payload)?)),
        MsgType::AuthResponse => Ok(Frame::AuthResponse(serde_json::from_slice(payload)?)),
        MsgType::AuthResult => Ok(Frame::AuthResult(serde_json::from_slice(payload)?)),
        MsgType::Ping => {
            if payload.len() != 8 {
                return Err(ProtocolError::InvalidBinaryLength {
                    msg_type: msg_type as u8,
                    expected: 8,
                    actual: payload.len(),
                });
            }
            Ok(Frame::Ping(u64::from_le_bytes(payload.try_into().unwrap())))
        }
        MsgType::Pong => {
            if payload.len() != 8 {
                return Err(ProtocolError::InvalidBinaryLength {
                    msg_type: msg_type as u8,
                    expected: 8,
                    actual: payload.len(),
                });
            }
            Ok(Frame::Pong(u64::from_le_bytes(payload.try_into().unwrap())))
        }
        MsgType::ConfigSync => Ok(Frame::ConfigSync(serde_json::from_slice(payload)?)),
        MsgType::MouseMove => {
            if payload.len() != 4 {
                return Err(ProtocolError::InvalidBinaryLength {
                    msg_type: msg_type as u8,
                    expected: 4,
                    actual: payload.len(),
                });
            }
            let dx = i16::from_le_bytes([payload[0], payload[1]]);
            let dy = i16::from_le_bytes([payload[2], payload[3]]);
            Ok(Frame::MouseMove { dx, dy })
        }
        MsgType::MouseButton => {
            if payload.len() != 2 {
                return Err(ProtocolError::InvalidBinaryLength {
                    msg_type: msg_type as u8,
                    expected: 2,
                    actual: payload.len(),
                });
            }
            let button = MouseButtonKind::try_from(payload[0])?;
            let action = MouseButtonAction::try_from(payload[1])?;
            Ok(Frame::MouseButton { button, action })
        }
        MsgType::MouseScroll => {
            if payload.len() != 4 {
                return Err(ProtocolError::InvalidBinaryLength {
                    msg_type: msg_type as u8,
                    expected: 4,
                    actual: payload.len(),
                });
            }
            let dx = i16::from_le_bytes([payload[0], payload[1]]);
            let dy = i16::from_le_bytes([payload[2], payload[3]]);
            Ok(Frame::MouseScroll { dx, dy })
        }
        MsgType::ActionTrigger => Ok(Frame::ActionTrigger(serde_json::from_slice(payload)?)),
        MsgType::ActionResult => Ok(Frame::ActionResult(serde_json::from_slice(payload)?)),
        MsgType::KeyText => Ok(Frame::KeyText(serde_json::from_slice(payload)?)),
    }
}

/// Read the next frame from an async byte stream. Returns `Ok(None)` on clean EOF.
pub async fn read_frame<R: AsyncRead + Unpin>(
    reader: &mut R,
) -> Result<Option<Frame>, ProtocolError> {
    let mut header = [0u8; 3];
    match reader.read_exact(&mut header).await {
        Ok(_) => {}
        Err(e) if e.kind() == std::io::ErrorKind::UnexpectedEof => return Ok(None),
        Err(e) => return Err(ProtocolError::Io(e)),
    }

    let msg_type = MsgType::try_from(header[0])?;
    let len = u16::from_le_bytes([header[1], header[2]]) as usize;
    let mut payload = vec![0u8; len];
    if len > 0 {
        reader.read_exact(&mut payload).await?;
    }
    decode_payload(msg_type, &payload).map(Some)
}

/// Write a frame to an async byte stream and flush immediately.
pub async fn write_frame<W: AsyncWrite + Unpin>(
    writer: &mut W,
    frame: &Frame,
) -> Result<(), ProtocolError> {
    let bytes = encode_frame(frame)?;
    writer.write_all(&bytes).await?;
    writer.flush().await?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[tokio::test]
    async fn roundtrip_compact_mouse_frames() {
        let frames = vec![
            Frame::MouseMove { dx: -128, dy: 345 },
            Frame::MouseButton {
                button: MouseButtonKind::Right,
                action: MouseButtonAction::Click,
            },
            Frame::MouseScroll { dx: 0, dy: -42 },
            Frame::Ping(1_700_000_000_123),
            Frame::Pong(1_700_000_000_123),
        ];

        let mut wire = Vec::new();
        for f in &frames {
            let encoded = encode_frame(f).unwrap();
            if matches!(f, Frame::MouseMove { .. }) {
                assert_eq!(encoded.len(), 7);
            }
            wire.extend_from_slice(&encoded);
        }

        let mut cursor = Cursor::new(wire);
        for expected in frames {
            let decoded = read_frame(&mut cursor).await.unwrap().unwrap();
            assert_eq!(decoded, expected);
        }
        assert!(read_frame(&mut cursor).await.unwrap().is_none());
    }

    #[tokio::test]
    async fn roundtrip_json_control_frames() {
        let cfg = Frame::ConfigSync(ConfigSyncPayload {
            version: 2,
            default_sensitivity: 1.5,
            natural_scroll: true,
            audio_inputs: vec!["MacBook Pro 麦克风".into()],
            audio_input_devices: vec![AudioInputDeviceDto {
                id: "builtin-mic".into(),
                name: "MacBook Pro 麦克风".into(),
                is_default: true,
                available: true,
                state: AudioInputAvailability::Active,
            }],
            groups: vec![ConfigGroupDto {
                id: "web".into(),
                name: "常用网页".into(),
                items: vec![ActionItemDto {
                    id: "gh".into(),
                    label: "GitHub".into(),
                    icon: "github".into(),
                    accent: "cyan".into(),
                }],
            }],
        });

        let mut buf = Vec::new();
        write_frame(&mut buf, &cfg).await.unwrap();
        let mut cursor = Cursor::new(buf);
        let decoded = read_frame(&mut cursor).await.unwrap().unwrap();
        assert_eq!(decoded, cfg);
    }

    #[test]
    fn config_sync_deserializes_without_audio_input_devices() {
        let legacy = r#"{
            "version": 1,
            "default_sensitivity": 1.4,
            "natural_scroll": true,
            "groups": [],
            "audio_inputs": ["Mic A"]
        }"#;
        let parsed: ConfigSyncPayload = serde_json::from_str(legacy).unwrap();
        assert_eq!(parsed.audio_inputs, vec!["Mic A".to_string()]);
        assert!(parsed.audio_input_devices.is_empty());
    }
}
