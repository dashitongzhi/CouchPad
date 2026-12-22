use lazydeck_protocol::{AudioInputAvailability, AudioInputDeviceDto};
use std::collections::HashMap;
use std::fmt;

/// Windows Core Audio / MMDevice endpoint state constants.
pub const WIN_DEVICE_STATE_ACTIVE: u32 = 0x0000_0001;
pub const WIN_DEVICE_STATE_DISABLED: u32 = 0x0000_0002;
pub const WIN_DEVICE_STATE_NOTPRESENT: u32 = 0x0000_0004;
pub const WIN_DEVICE_STATE_UNPLUGGED: u32 = 0x0000_0008;

/// Common Windows COM / Core Audio HRESULTs mapped to structured errors.
pub const HRESULT_E_NOTFOUND: i32 = 0x8007_0490_u32 as i32;
pub const HRESULT_E_ACCESSDENIED: i32 = 0x8007_0005_u32 as i32;
pub const HRESULT_E_INVALIDARG: i32 = 0x8007_0057_u32 as i32;
pub const HRESULT_E_NOINTERFACE: i32 = 0x8000_4002_u32 as i32;
pub const HRESULT_REGDB_E_CLASSNOTREG: i32 = 0x8004_0154_u32 as i32;
pub const HRESULT_AUDCLNT_E_DEVICE_INVALIDATED: i32 = 0x8889_0004_u32 as i32;
pub const HRESULT_AUDCLNT_E_ENDPOINT_CREATE_FAILED: i32 = 0x8889_000F_u32 as i32;
pub const HRESULT_AUDCLNT_E_SERVICE_NOT_RUNNING: i32 = 0x8889_0010_u32 as i32;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AudioInputState {
    Active,
    Disabled,
    Unplugged,
    NotPresent,
    Unknown(u32),
}

impl AudioInputState {
    pub fn is_available(self) -> bool {
        matches!(self, Self::Active)
    }

    pub fn from_windows_device_state(raw: u32) -> Self {
        match raw {
            WIN_DEVICE_STATE_ACTIVE => Self::Active,
            WIN_DEVICE_STATE_DISABLED => Self::Disabled,
            WIN_DEVICE_STATE_NOTPRESENT => Self::NotPresent,
            WIN_DEVICE_STATE_UNPLUGGED => Self::Unplugged,
            other => Self::Unknown(other),
        }
    }

    pub fn to_protocol(self) -> AudioInputAvailability {
        match self {
            Self::Active => AudioInputAvailability::Active,
            Self::Disabled => AudioInputAvailability::Disabled,
            Self::Unplugged => AudioInputAvailability::Unplugged,
            Self::NotPresent => AudioInputAvailability::NotPresent,
            Self::Unknown(_) => AudioInputAvailability::Unknown,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Active => "active",
            Self::Disabled => "disabled",
            Self::Unplugged => "unplugged",
            Self::NotPresent => "not_present",
            Self::Unknown(_) => "unknown",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AudioInputDevice {
    /// Stable platform endpoint identifier (e.g. Windows MMDevice endpoint ID).
    pub id: String,
    /// Human-readable display name.
    pub name: String,
    /// Whether this device is currently the system default capture endpoint.
    pub is_default: bool,
    /// Whether this device is currently the default communications capture endpoint.
    pub is_default_communications: bool,
    /// Current availability state of the endpoint.
    pub state: AudioInputState,
}

impl AudioInputDevice {
    pub fn is_available(&self) -> bool {
        self.state.is_available()
    }

    pub fn to_protocol(&self) -> AudioInputDeviceDto {
        AudioInputDeviceDto {
            id: self.id.clone(),
            name: self.name.clone(),
            is_default: self.is_default,
            available: self.is_available(),
            state: self.state.to_protocol(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FallbackReason {
    DefaultUnavailable,
    DeviceUnplugged,
    DeviceDisabled,
    DeviceNotPresent,
    DeviceMissing,
}

impl FallbackReason {
    pub fn description(self) -> &'static str {
        match self {
            Self::DefaultUnavailable => "system default unavailable",
            Self::DeviceUnplugged => "unplugged",
            Self::DeviceDisabled => "disabled",
            Self::DeviceNotPresent => "not present",
            Self::DeviceMissing => "not found",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AudioSwitchPlan {
    KeepSystemDefault,
    SelectDevice(AudioInputDevice),
    FallbackToDevice {
        requested: String,
        fallback: AudioInputDevice,
        reason: FallbackReason,
    },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AudioSwitchOutcome {
    KeptSystemDefault,
    Switched {
        device: AudioInputDevice,
    },
    Fallback {
        requested: String,
        fallback: AudioInputDevice,
        reason: FallbackReason,
    },
}

impl AudioSwitchOutcome {
    pub fn should_refresh_devices(&self) -> bool {
        matches!(self, Self::Switched { .. } | Self::Fallback { .. })
    }

    pub fn message(&self) -> String {
        match self {
            Self::KeptSystemDefault | Self::Switched { .. } => String::new(),
            Self::Fallback {
                requested,
                fallback,
                reason,
            } => format!(
                "audio input '{}' {} - fell back to '{}'",
                requested,
                reason.description(),
                fallback.name
            ),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AudioInputError {
    NoAvailableDevices,
    DeviceNotFound {
        target: String,
    },
    DeviceUnavailable {
        target: String,
        state: AudioInputState,
    },
    AccessDenied {
        operation: &'static str,
    },
    InvalidArgument {
        operation: &'static str,
    },
    AudioServiceNotRunning,
    PolicyConfigUnsupported,
    SystemError {
        operation: &'static str,
        hresult: i32,
    },
}

impl fmt::Display for AudioInputError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::NoAvailableDevices => write!(f, "no active audio input devices available"),
            Self::DeviceNotFound { target } => {
                write!(f, "audio input device not found: {}", target)
            }
            Self::DeviceUnavailable { target, state } => {
                write!(
                    f,
                    "audio input device '{}' is unavailable ({})",
                    target,
                    state.label()
                )
            }
            Self::AccessDenied { operation } => {
                write!(f, "access denied during audio {}", operation)
            }
            Self::InvalidArgument { operation } => {
                write!(f, "invalid argument during audio {}", operation)
            }
            Self::AudioServiceNotRunning => {
                write!(f, "Windows Audio service is not running")
            }
            Self::PolicyConfigUnsupported => {
                write!(
                    f,
                    "Windows audio policy configuration interface unavailable"
                )
            }
            Self::SystemError { operation, hresult } => {
                write!(
                    f,
                    "Windows audio {} failed (HRESULT=0x{:08X})",
                    operation, *hresult as u32
                )
            }
        }
    }
}

impl std::error::Error for AudioInputError {}

/// Map a failed Windows COM / Core Audio `HRESULT` to a structured `AudioInputError`.
pub fn map_windows_audio_hresult(operation: &'static str, hr: i32) -> AudioInputError {
    match hr {
        HRESULT_E_NOTFOUND => AudioInputError::DeviceNotFound {
            target: operation.to_string(),
        },
        HRESULT_AUDCLNT_E_DEVICE_INVALIDATED => AudioInputError::DeviceUnavailable {
            target: operation.to_string(),
            state: AudioInputState::Unplugged,
        },
        HRESULT_AUDCLNT_E_SERVICE_NOT_RUNNING => AudioInputError::AudioServiceNotRunning,
        HRESULT_E_ACCESSDENIED => AudioInputError::AccessDenied { operation },
        HRESULT_E_INVALIDARG => AudioInputError::InvalidArgument { operation },
        HRESULT_E_NOINTERFACE | HRESULT_REGDB_E_CLASSNOTREG => {
            AudioInputError::PolicyConfigUnsupported
        }
        HRESULT_AUDCLNT_E_ENDPOINT_CREATE_FAILED => AudioInputError::SystemError {
            operation,
            hresult: hr,
        },
        other => AudioInputError::SystemError {
            operation,
            hresult: other,
        },
    }
}

/// Normalize display name from friendly name, device description, and stable endpoint ID.
pub fn normalize_device_name(
    friendly_name: Option<&str>,
    device_desc: Option<&str>,
    device_id: &str,
) -> String {
    if let Some(name) = friendly_name.map(str::trim).filter(|s| !s.is_empty()) {
        return name.to_string();
    }
    if let Some(desc) = device_desc.map(str::trim).filter(|s| !s.is_empty()) {
        return desc.to_string();
    }
    let trimmed_id = device_id.trim();
    if !trimmed_id.is_empty() {
        return trimmed_id.to_string();
    }
    "Unknown Microphone".to_string()
}

/// Extract a short deterministic suffix from a stable endpoint ID for duplicate name disambiguation.
pub fn short_id_suffix(device_id: &str) -> String {
    let alnum: String = device_id
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .collect();
    if alnum.len() >= 8 {
        alnum[alnum.len() - 8..].to_ascii_lowercase()
    } else if !alnum.is_empty() {
        alnum.to_ascii_lowercase()
    } else {
        "device".to_string()
    }
}

/// Build `(device_id, display_label)` pairs for all available (active) audio inputs.
///
/// The active default device is placed first; remaining active devices keep deterministic
/// order by display name and stable ID. Duplicate display names are disambiguated with a
/// short stable suffix derived from the endpoint ID so legacy name-based clients can
/// address each device unambiguously.
pub fn active_audio_input_labels(devices: &[AudioInputDevice]) -> Vec<(String, String)> {
    let mut active: Vec<&AudioInputDevice> = devices.iter().filter(|d| d.is_available()).collect();
    active.sort_by(|a, b| {
        b.is_default
            .cmp(&a.is_default)
            .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
            .then_with(|| a.id.cmp(&b.id))
    });

    let mut counts: HashMap<&str, usize> = HashMap::new();
    for dev in &active {
        *counts.entry(dev.name.as_str()).or_insert(0) += 1;
    }

    active
        .into_iter()
        .map(|dev| {
            let label = if counts.get(dev.name.as_str()).copied().unwrap_or(0) > 1 {
                format!("{} [{}]", dev.name, short_id_suffix(&dev.id))
            } else {
                dev.name.clone()
            };
            (dev.id.clone(), label)
        })
        .collect()
}

/// Choose the best active fallback device: prefer the current active default endpoint,
/// then the active default communications endpoint, then the first active device in
/// deterministic order.
pub fn select_fallback_active_device(devices: &[AudioInputDevice]) -> Option<AudioInputDevice> {
    if let Some(def) = devices.iter().find(|d| d.is_available() && d.is_default) {
        return Some(def.clone());
    }
    if let Some(comm) = devices
        .iter()
        .find(|d| d.is_available() && d.is_default_communications)
    {
        return Some(comm.clone());
    }
    let ordered = active_audio_input_labels(devices);
    let first_id = ordered.first().map(|(id, _)| id.as_str())?;
    devices.iter().find(|d| d.id == first_id).cloned()
}

/// Resolve an audio input switch request against the current endpoint snapshot.
///
/// Matching priority:
/// 1. Empty string or `"system"` -> keep active system default, or fall back if default is unavailable.
/// 2. Stable endpoint ID (case-insensitive).
/// 3. Disambiguated active display label (`Name [shortid]`).
/// 4. Exact display name (preferring active devices).
/// 5. Case-insensitive display name (preferring active devices).
///
/// If the requested device is unplugged, disabled, not present, or missing from the current
/// snapshot, falls back to the best available active device (if any); returns
/// `AudioInputError::NoAvailableDevices` when no active capture device exists.
pub fn resolve_audio_input_switch(
    devices: &[AudioInputDevice],
    requested: &str,
) -> Result<AudioSwitchPlan, AudioInputError> {
    let trimmed = requested.trim();
    if trimmed.is_empty() || trimmed.eq_ignore_ascii_case("system") {
        if devices.iter().any(|d| d.is_available() && d.is_default) {
            return Ok(AudioSwitchPlan::KeepSystemDefault);
        }
        if let Some(fallback) = select_fallback_active_device(devices) {
            return Ok(AudioSwitchPlan::FallbackToDevice {
                requested: if trimmed.is_empty() {
                    "system".to_string()
                } else {
                    trimmed.to_string()
                },
                fallback,
                reason: FallbackReason::DefaultUnavailable,
            });
        }
        return Err(AudioInputError::NoAvailableDevices);
    }

    // 1. Match by stable endpoint ID (case-insensitive).
    if let Some(dev) = devices.iter().find(|d| d.id.eq_ignore_ascii_case(trimmed)) {
        return plan_for_matched_device(devices, dev, trimmed);
    }

    // 2. Match by disambiguated display label among active devices.
    let active_labels = active_audio_input_labels(devices);
    if let Some((matched_id, _)) = active_labels
        .iter()
        .find(|(_, label)| label == trimmed || label.eq_ignore_ascii_case(trimmed))
    {
        if let Some(dev) = devices.iter().find(|d| &d.id == matched_id) {
            return Ok(AudioSwitchPlan::SelectDevice(dev.clone()));
        }
    }

    // 3. Match by exact display name (prefer active over unavailable).
    if let Some(dev) = devices
        .iter()
        .find(|d| d.is_available() && d.name == trimmed)
        .or_else(|| devices.iter().find(|d| d.name == trimmed))
    {
        return plan_for_matched_device(devices, dev, trimmed);
    }

    // 4. Match by case-insensitive display name (prefer active over unavailable).
    if let Some(dev) = devices
        .iter()
        .find(|d| d.is_available() && d.name.eq_ignore_ascii_case(trimmed))
        .or_else(|| {
            devices
                .iter()
                .find(|d| d.name.eq_ignore_ascii_case(trimmed))
        })
    {
        return plan_for_matched_device(devices, dev, trimmed);
    }

    // 5. Device not found (e.g. unplugged and removed from endpoint list) -> fallback if possible.
    if let Some(fallback) = select_fallback_active_device(devices) {
        return Ok(AudioSwitchPlan::FallbackToDevice {
            requested: trimmed.to_string(),
            fallback,
            reason: FallbackReason::DeviceMissing,
        });
    }

    Err(AudioInputError::NoAvailableDevices)
}

fn plan_for_matched_device(
    devices: &[AudioInputDevice],
    matched: &AudioInputDevice,
    requested: &str,
) -> Result<AudioSwitchPlan, AudioInputError> {
    if matched.is_available() {
        return Ok(AudioSwitchPlan::SelectDevice(matched.clone()));
    }

    let reason = match matched.state {
        AudioInputState::Unplugged => FallbackReason::DeviceUnplugged,
        AudioInputState::Disabled => FallbackReason::DeviceDisabled,
        AudioInputState::NotPresent => FallbackReason::DeviceNotPresent,
        AudioInputState::Unknown(_) => FallbackReason::DeviceMissing,
        AudioInputState::Active => unreachable!(),
    };

    if let Some(fallback) = select_fallback_active_device(devices) {
        return Ok(AudioSwitchPlan::FallbackToDevice {
            requested: requested.to_string(),
            fallback,
            reason,
        });
    }

    Err(AudioInputError::DeviceUnavailable {
        target: matched.name.clone(),
        state: matched.state,
    })
}

/// Check whether a previously selected device ID is still active; if it was unplugged or
/// removed, return the best active fallback device so the backend can recover cleanly.
pub fn reconcile_preferred_device(
    devices: &[AudioInputDevice],
    preferred_id: &str,
) -> Option<(AudioInputDevice, FallbackReason)> {
    let matched = devices
        .iter()
        .find(|d| d.id.eq_ignore_ascii_case(preferred_id));

    match matched {
        Some(dev) if dev.is_available() => None,
        Some(dev) => {
            let reason = match dev.state {
                AudioInputState::Unplugged => FallbackReason::DeviceUnplugged,
                AudioInputState::Disabled => FallbackReason::DeviceDisabled,
                AudioInputState::NotPresent => FallbackReason::DeviceNotPresent,
                AudioInputState::Unknown(_) => FallbackReason::DeviceMissing,
                AudioInputState::Active => return None,
            };
            select_fallback_active_device(devices).map(|fb| (fb, reason))
        }
        None => {
            select_fallback_active_device(devices).map(|fb| (fb, FallbackReason::DeviceMissing))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn make_device(
        id: &str,
        name: &str,
        is_default: bool,
        state: AudioInputState,
    ) -> AudioInputDevice {
        AudioInputDevice {
            id: id.to_string(),
            name: name.to_string(),
            is_default,
            is_default_communications: is_default,
            state,
        }
    }

    #[test]
    fn maps_windows_device_states_and_protocol() {
        assert_eq!(
            AudioInputState::from_windows_device_state(WIN_DEVICE_STATE_ACTIVE),
            AudioInputState::Active
        );
        assert!(AudioInputState::Active.is_available());
        assert_eq!(
            AudioInputState::from_windows_device_state(WIN_DEVICE_STATE_DISABLED),
            AudioInputState::Disabled
        );
        assert!(!AudioInputState::Disabled.is_available());
        assert_eq!(
            AudioInputState::from_windows_device_state(WIN_DEVICE_STATE_UNPLUGGED),
            AudioInputState::Unplugged
        );
        assert_eq!(
            AudioInputState::from_windows_device_state(WIN_DEVICE_STATE_NOTPRESENT),
            AudioInputState::NotPresent
        );
        assert_eq!(
            AudioInputState::from_windows_device_state(99),
            AudioInputState::Unknown(99)
        );

        let dto =
            make_device("{0.0.1}.{aaa}", "USB Mic", true, AudioInputState::Active).to_protocol();
        assert_eq!(dto.id, "{0.0.1}.{aaa}");
        assert_eq!(dto.name, "USB Mic");
        assert!(dto.is_default);
        assert!(dto.available);
        assert_eq!(dto.state, AudioInputAvailability::Active);
    }

    #[test]
    fn normalizes_display_name_with_fallbacks() {
        assert_eq!(
            normalize_device_name(Some("  Blue Yeti  "), Some("USB Audio"), "{0.0.1}.{1}"),
            "Blue Yeti"
        );
        assert_eq!(
            normalize_device_name(Some("   "), Some("Realtek Mic"), "{0.0.1}.{1}"),
            "Realtek Mic"
        );
        assert_eq!(
            normalize_device_name(None, Some(""), "{0.0.1}.{1}"),
            "{0.0.1}.{1}"
        );
        assert_eq!(
            normalize_device_name(None, None, "  "),
            "Unknown Microphone"
        );
    }

    #[test]
    fn disambiguates_duplicate_active_display_names_and_orders_default_first() {
        let devices = vec![
            make_device(
                "{0.0.1.00000000}.{11111111-aaaa-bbbb-cccc-00000000aaaa}",
                "USB Audio Device",
                false,
                AudioInputState::Active,
            ),
            make_device(
                "{0.0.1.00000000}.{22222222-aaaa-bbbb-cccc-00000000bbbb}",
                "USB Audio Device",
                true,
                AudioInputState::Active,
            ),
            make_device(
                "{0.0.1.00000000}.{33333333-aaaa-bbbb-cccc-00000000cccc}",
                "Unplugged Headset",
                false,
                AudioInputState::Unplugged,
            ),
        ];

        let labels = active_audio_input_labels(&devices);
        assert_eq!(labels.len(), 2);
        // Default device comes first.
        assert_eq!(
            labels[0].0,
            "{0.0.1.00000000}.{22222222-aaaa-bbbb-cccc-00000000bbbb}"
        );
        assert_eq!(labels[0].1, "USB Audio Device [0000bbbb]");
        assert_eq!(labels[1].1, "USB Audio Device [0000aaaa]");

        // Resolving by disambiguated label selects the exact matching device.
        let plan = resolve_audio_input_switch(&devices, "USB Audio Device [0000aaaa]").unwrap();
        assert_eq!(plan, AudioSwitchPlan::SelectDevice(devices[0].clone()));
    }

    #[test]
    fn resolves_by_stable_id_and_display_name() {
        let mic_a = make_device(
            "{0.0.1.00000000}.{AAAA-1111}",
            "Microphone (Realtek Audio)",
            true,
            AudioInputState::Active,
        );
        let mic_b = make_device(
            "{0.0.1.00000000}.{BBBB-2222}",
            "Blue Yeti",
            false,
            AudioInputState::Active,
        );
        let devices = vec![mic_a.clone(), mic_b.clone()];

        // Stable ID (case-insensitive)
        assert_eq!(
            resolve_audio_input_switch(&devices, "{0.0.1.00000000}.{bbbb-2222}").unwrap(),
            AudioSwitchPlan::SelectDevice(mic_b.clone())
        );
        // Exact display name
        assert_eq!(
            resolve_audio_input_switch(&devices, "Blue Yeti").unwrap(),
            AudioSwitchPlan::SelectDevice(mic_b.clone())
        );
        // Case-insensitive display name
        assert_eq!(
            resolve_audio_input_switch(&devices, "blue yeti").unwrap(),
            AudioSwitchPlan::SelectDevice(mic_b)
        );
        // System default when default is active
        assert_eq!(
            resolve_audio_input_switch(&devices, "system").unwrap(),
            AudioSwitchPlan::KeepSystemDefault
        );
        assert_eq!(
            resolve_audio_input_switch(&devices, "").unwrap(),
            AudioSwitchPlan::KeepSystemDefault
        );
    }

    #[test]
    fn falls_back_when_requested_device_is_unplugged_disabled_or_missing() {
        let active_default = make_device(
            "{0.0.1}.{default}",
            "Built-in Mic",
            true,
            AudioInputState::Active,
        );
        let unplugged = make_device(
            "{0.0.1}.{usb}",
            "USB Headset",
            false,
            AudioInputState::Unplugged,
        );
        let disabled = make_device(
            "{0.0.1}.{linein}",
            "Line In",
            false,
            AudioInputState::Disabled,
        );
        let devices = vec![active_default.clone(), unplugged, disabled];

        assert_eq!(
            resolve_audio_input_switch(&devices, "USB Headset").unwrap(),
            AudioSwitchPlan::FallbackToDevice {
                requested: "USB Headset".into(),
                fallback: active_default.clone(),
                reason: FallbackReason::DeviceUnplugged,
            }
        );

        assert_eq!(
            resolve_audio_input_switch(&devices, "{0.0.1}.{linein}").unwrap(),
            AudioSwitchPlan::FallbackToDevice {
                requested: "{0.0.1}.{linein}".into(),
                fallback: active_default.clone(),
                reason: FallbackReason::DeviceDisabled,
            }
        );

        assert_eq!(
            resolve_audio_input_switch(&devices, "Removed Mic").unwrap(),
            AudioSwitchPlan::FallbackToDevice {
                requested: "Removed Mic".into(),
                fallback: active_default,
                reason: FallbackReason::DeviceMissing,
            }
        );
    }

    #[test]
    fn returns_error_when_no_active_devices_exist() {
        let unplugged = make_device(
            "{0.0.1}.{usb}",
            "USB Headset",
            false,
            AudioInputState::Unplugged,
        );
        let devices = vec![unplugged];

        assert_eq!(
            resolve_audio_input_switch(&devices, "USB Headset").unwrap_err(),
            AudioInputError::DeviceUnavailable {
                target: "USB Headset".into(),
                state: AudioInputState::Unplugged,
            }
        );
        assert_eq!(
            resolve_audio_input_switch(&devices, "system").unwrap_err(),
            AudioInputError::NoAvailableDevices
        );
        assert_eq!(
            resolve_audio_input_switch(&[], "Blue Yeti").unwrap_err(),
            AudioInputError::NoAvailableDevices
        );
    }

    #[test]
    fn reconciles_preferred_device_when_unplugged() {
        let builtin = make_device(
            "{0.0.1}.{builtin}",
            "Built-in Mic",
            true,
            AudioInputState::Active,
        );
        let unplugged = make_device(
            "{0.0.1}.{usb}",
            "USB Mic",
            false,
            AudioInputState::Unplugged,
        );

        assert!(reconcile_preferred_device(
            &[builtin.clone(), unplugged.clone()],
            "{0.0.1}.{builtin}"
        )
        .is_none());
        assert_eq!(
            reconcile_preferred_device(&[builtin.clone(), unplugged], "{0.0.1}.{usb}"),
            Some((builtin.clone(), FallbackReason::DeviceUnplugged))
        );
        assert_eq!(
            reconcile_preferred_device(std::slice::from_ref(&builtin), "{0.0.1}.{gone}"),
            Some((builtin, FallbackReason::DeviceMissing))
        );
    }

    #[test]
    fn maps_windows_hresults_to_structured_errors() {
        assert_eq!(
            map_windows_audio_hresult("GetDefaultAudioEndpoint", HRESULT_E_NOTFOUND),
            AudioInputError::DeviceNotFound {
                target: "GetDefaultAudioEndpoint".into()
            }
        );
        assert_eq!(
            map_windows_audio_hresult("SetDefaultEndpoint", HRESULT_AUDCLNT_E_DEVICE_INVALIDATED),
            AudioInputError::DeviceUnavailable {
                target: "SetDefaultEndpoint".into(),
                state: AudioInputState::Unplugged,
            }
        );
        assert_eq!(
            map_windows_audio_hresult("EnumAudioEndpoints", HRESULT_AUDCLNT_E_SERVICE_NOT_RUNNING),
            AudioInputError::AudioServiceNotRunning
        );
        assert_eq!(
            map_windows_audio_hresult("SetDefaultEndpoint", HRESULT_E_ACCESSDENIED),
            AudioInputError::AccessDenied {
                operation: "SetDefaultEndpoint"
            }
        );
        assert_eq!(
            map_windows_audio_hresult("SetDefaultEndpoint", HRESULT_E_INVALIDARG),
            AudioInputError::InvalidArgument {
                operation: "SetDefaultEndpoint"
            }
        );
        assert_eq!(
            map_windows_audio_hresult("CoCreateInstance", HRESULT_E_NOINTERFACE),
            AudioInputError::PolicyConfigUnsupported
        );
        assert_eq!(
            map_windows_audio_hresult("CoCreateInstance", HRESULT_REGDB_E_CLASSNOTREG),
            AudioInputError::PolicyConfigUnsupported
        );
        assert!(map_windows_audio_hresult("EnumAudioEndpoints", -1)
            .to_string()
            .contains("0xFFFFFFFF"));
    }
}
