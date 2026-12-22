pub mod auth;
pub mod frame;

pub use auth::{compute_hmac_hex, generate_nonce_hex, generate_token_hex, verify_hmac_hex};
pub use frame::{
    encode_frame, read_frame, write_frame, ActionItemDto, ActionResultPayload,
    ActionTriggerPayload, AudioInputAvailability, AudioInputDeviceDto, AuthChallengePayload,
    AuthResponsePayload, AuthResultPayload, ConfigGroupDto, ConfigSyncPayload, Frame,
    KeyTextPayload, MouseButtonAction, MouseButtonKind, MsgType, ProtocolError, PROTOCOL_VERSION,
};
