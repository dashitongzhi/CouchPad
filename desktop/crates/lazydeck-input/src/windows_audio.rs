use crate::audio::{
    active_audio_input_labels, map_windows_audio_hresult, normalize_device_name,
    reconcile_preferred_device, resolve_audio_input_switch, select_fallback_active_device,
    AudioInputDevice, AudioInputError, AudioInputState, AudioSwitchOutcome, AudioSwitchPlan,
    FallbackReason, HRESULT_E_NOTFOUND,
};
use std::ffi::c_void;
use std::ptr::{null, null_mut};
use std::sync::Mutex;
use windows_sys::core::{GUID, HRESULT, PCWSTR, PWSTR};
use windows_sys::Win32::Foundation::{RPC_E_CHANGED_MODE, S_FALSE, S_OK};
use windows_sys::Win32::Media::Audio::{
    eCapture, eCommunications, eConsole, eMultimedia, EDataFlow, ERole, MMDeviceEnumerator,
    DEVICE_STATE_ACTIVE, DEVICE_STATE_DISABLED, DEVICE_STATE_UNPLUGGED,
};
use windows_sys::Win32::System::Com::StructuredStorage::{PropVariantClear, PROPVARIANT};
use windows_sys::Win32::System::Com::{
    CoCreateInstance, CoInitializeEx, CoTaskMemFree, CoUninitialize, CLSCTX_ALL,
    COINIT_MULTITHREADED, STGM_READ,
};
use windows_sys::Win32::System::Variant::VT_LPWSTR;
use windows_sys::Win32::UI::Shell::PropertiesSystem::PROPERTYKEY;

const IID_IMM_DEVICE_ENUMERATOR: GUID = GUID::from_u128(0xa95664d2_9614_4f35_a746_de8db63617e6);

const CLSID_POLICY_CONFIG_CLIENT: GUID = GUID::from_u128(0x870af99c_171d_4f9e_af0d_e63df40c2bc9);
const IID_IPOLICY_CONFIG: GUID = GUID::from_u128(0xf8679f50_850a_41cf_9c72_430f290290c8);
const IID_IPOLICY_CONFIG_VISTA: GUID = GUID::from_u128(0x568b9108_44bf_40b4_9006_86afe5b5a620);

const PKEY_DEVICE_FRIENDLY_NAME: PROPERTYKEY = PROPERTYKEY {
    fmtid: GUID::from_u128(0xa45c254e_df1c_4efd_8020_67d146a850e0),
    pid: 14,
};

const PKEY_DEVICE_DESC: PROPERTYKEY = PROPERTYKEY {
    fmtid: GUID::from_u128(0xa45c254e_df1c_4efd_8020_67d146a850e0),
    pid: 2,
};

const ENUM_CAPTURE_STATES: u32 =
    DEVICE_STATE_ACTIVE | DEVICE_STATE_DISABLED | DEVICE_STATE_UNPLUGGED;

#[repr(C)]
struct IUnknownVtbl {
    query_interface:
        unsafe extern "system" fn(*mut c_void, *const GUID, *mut *mut c_void) -> HRESULT,
    add_ref: unsafe extern "system" fn(*mut c_void) -> u32,
    release: unsafe extern "system" fn(*mut c_void) -> u32,
}

#[repr(C)]
struct IMMDeviceEnumeratorVtbl {
    base: IUnknownVtbl,
    enum_audio_endpoints: unsafe extern "system" fn(
        *mut IMMDeviceEnumerator,
        EDataFlow,
        u32,
        *mut *mut IMMDeviceCollection,
    ) -> HRESULT,
    get_default_audio_endpoint: unsafe extern "system" fn(
        *mut IMMDeviceEnumerator,
        EDataFlow,
        ERole,
        *mut *mut IMMDevice,
    ) -> HRESULT,
    get_device:
        unsafe extern "system" fn(*mut IMMDeviceEnumerator, PCWSTR, *mut *mut IMMDevice) -> HRESULT,
    register_endpoint_notification_callback:
        unsafe extern "system" fn(*mut IMMDeviceEnumerator, *mut c_void) -> HRESULT,
    unregister_endpoint_notification_callback:
        unsafe extern "system" fn(*mut IMMDeviceEnumerator, *mut c_void) -> HRESULT,
}

#[repr(C)]
struct IMMDeviceEnumerator {
    vtbl: *const IMMDeviceEnumeratorVtbl,
}

#[repr(C)]
struct IMMDeviceCollectionVtbl {
    base: IUnknownVtbl,
    get_count: unsafe extern "system" fn(*mut IMMDeviceCollection, *mut u32) -> HRESULT,
    item: unsafe extern "system" fn(*mut IMMDeviceCollection, u32, *mut *mut IMMDevice) -> HRESULT,
}

#[repr(C)]
struct IMMDeviceCollection {
    vtbl: *const IMMDeviceCollectionVtbl,
}

#[repr(C)]
struct IMMDeviceVtbl {
    base: IUnknownVtbl,
    activate: unsafe extern "system" fn(
        *mut IMMDevice,
        *const GUID,
        u32,
        *mut c_void,
        *mut *mut c_void,
    ) -> HRESULT,
    open_property_store:
        unsafe extern "system" fn(*mut IMMDevice, u32, *mut *mut IPropertyStore) -> HRESULT,
    get_id: unsafe extern "system" fn(*mut IMMDevice, *mut PWSTR) -> HRESULT,
    get_state: unsafe extern "system" fn(*mut IMMDevice, *mut u32) -> HRESULT,
}

#[repr(C)]
struct IMMDevice {
    vtbl: *const IMMDeviceVtbl,
}

#[repr(C)]
struct IPropertyStoreVtbl {
    base: IUnknownVtbl,
    get_count: unsafe extern "system" fn(*mut IPropertyStore, *mut u32) -> HRESULT,
    get_at: unsafe extern "system" fn(*mut IPropertyStore, u32, *mut PROPERTYKEY) -> HRESULT,
    get_value: unsafe extern "system" fn(
        *mut IPropertyStore,
        *const PROPERTYKEY,
        *mut PROPVARIANT,
    ) -> HRESULT,
    set_value: unsafe extern "system" fn(
        *mut IPropertyStore,
        *const PROPERTYKEY,
        *const PROPVARIANT,
    ) -> HRESULT,
    commit: unsafe extern "system" fn(*mut IPropertyStore) -> HRESULT,
}

#[repr(C)]
struct IPropertyStore {
    vtbl: *const IPropertyStoreVtbl,
}

#[repr(C)]
struct IPolicyConfigVtbl {
    base: IUnknownVtbl,
    get_mix_format: *const c_void,
    get_device_format: *const c_void,
    reset_device_format: *const c_void,
    set_device_format: *const c_void,
    get_processing_period: *const c_void,
    set_processing_period: *const c_void,
    get_share_mode: *const c_void,
    set_share_mode: *const c_void,
    get_property_value: *const c_void,
    set_property_value: *const c_void,
    set_default_endpoint: unsafe extern "system" fn(*mut IPolicyConfig, PCWSTR, ERole) -> HRESULT,
    set_endpoint_visibility: unsafe extern "system" fn(*mut IPolicyConfig, PCWSTR, i32) -> HRESULT,
}

#[repr(C)]
struct IPolicyConfig {
    vtbl: *const IPolicyConfigVtbl,
}

#[repr(C)]
struct IPolicyConfigVistaVtbl {
    base: IUnknownVtbl,
    get_mix_format: *const c_void,
    get_device_format: *const c_void,
    set_device_format: *const c_void,
    get_processing_period: *const c_void,
    set_processing_period: *const c_void,
    get_share_mode: *const c_void,
    set_share_mode: *const c_void,
    get_property_value: *const c_void,
    set_property_value: *const c_void,
    set_default_endpoint:
        unsafe extern "system" fn(*mut IPolicyConfigVista, PCWSTR, ERole) -> HRESULT,
    set_endpoint_visibility:
        unsafe extern "system" fn(*mut IPolicyConfigVista, PCWSTR, i32) -> HRESULT,
}

#[repr(C)]
struct IPolicyConfigVista {
    vtbl: *const IPolicyConfigVistaVtbl,
}

struct ComGuard {
    should_uninit: bool,
}

impl ComGuard {
    fn init() -> Result<Self, AudioInputError> {
        let hr = unsafe { CoInitializeEx(null(), COINIT_MULTITHREADED as u32) };
        if hr == S_OK || hr == S_FALSE {
            Ok(Self {
                should_uninit: true,
            })
        } else if hr == RPC_E_CHANGED_MODE {
            Ok(Self {
                should_uninit: false,
            })
        } else {
            Err(map_windows_audio_hresult("CoInitializeEx", hr))
        }
    }
}

impl Drop for ComGuard {
    fn drop(&mut self) {
        if self.should_uninit {
            unsafe { CoUninitialize() };
        }
    }
}

struct ComPtr<T> {
    ptr: *mut T,
}

impl<T> ComPtr<T> {
    unsafe fn from_raw(ptr: *mut T) -> Option<Self> {
        if ptr.is_null() {
            None
        } else {
            Some(Self { ptr })
        }
    }

    fn as_ptr(&self) -> *mut T {
        self.ptr
    }
}

impl<T> Drop for ComPtr<T> {
    fn drop(&mut self) {
        if !self.ptr.is_null() {
            unsafe {
                let vtbl = *(self.ptr as *const *const IUnknownVtbl);
                ((*vtbl).release)(self.ptr as *mut c_void);
            }
        }
    }
}

struct CoTaskMemPwstr(PWSTR);

impl Drop for CoTaskMemPwstr {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe { CoTaskMemFree(self.0 as *const c_void) };
        }
    }
}

struct OwnedPropVariant(PROPVARIANT);

impl OwnedPropVariant {
    fn new() -> Self {
        Self(unsafe { std::mem::zeroed() })
    }

    fn as_mut_ptr(&mut self) -> *mut PROPVARIANT {
        &mut self.0
    }

    fn as_string(&self) -> Option<String> {
        unsafe {
            if self.0.Anonymous.Anonymous.vt == VT_LPWSTR {
                let p = self.0.Anonymous.Anonymous.Anonymous.pwszVal;
                pwstr_to_string(p)
            } else {
                None
            }
        }
    }
}

impl Drop for OwnedPropVariant {
    fn drop(&mut self) {
        unsafe {
            let _ = PropVariantClear(&mut self.0);
        }
    }
}

unsafe fn pwstr_to_string(ptr: PWSTR) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    let mut len = 0usize;
    while *ptr.add(len) != 0 {
        len += 1;
    }
    let slice = std::slice::from_raw_parts(ptr, len);
    Some(String::from_utf16_lossy(slice))
}

fn hr_succeeded(hr: HRESULT) -> bool {
    hr >= 0
}

fn create_device_enumerator() -> Result<ComPtr<IMMDeviceEnumerator>, AudioInputError> {
    let mut raw: *mut c_void = null_mut();
    let hr = unsafe {
        CoCreateInstance(
            &MMDeviceEnumerator,
            null_mut(),
            CLSCTX_ALL,
            &IID_IMM_DEVICE_ENUMERATOR,
            &mut raw,
        )
    };
    if !hr_succeeded(hr) {
        return Err(map_windows_audio_hresult(
            "CoCreateInstance(MMDeviceEnumerator)",
            hr,
        ));
    }
    unsafe { ComPtr::from_raw(raw as *mut IMMDeviceEnumerator) }.ok_or(
        AudioInputError::SystemError {
            operation: "CoCreateInstance(MMDeviceEnumerator)",
            hresult: hr,
        },
    )
}

fn read_device_id(device: &ComPtr<IMMDevice>) -> Result<String, AudioInputError> {
    let mut raw_id: PWSTR = null_mut();
    let hr = unsafe { ((*(*device.as_ptr()).vtbl).get_id)(device.as_ptr(), &mut raw_id) };
    if !hr_succeeded(hr) {
        return Err(map_windows_audio_hresult("IMMDevice::GetId", hr));
    }
    let _guard = CoTaskMemPwstr(raw_id);
    Ok(unsafe { pwstr_to_string(raw_id) }.unwrap_or_default())
}

fn read_device_state(device: &ComPtr<IMMDevice>) -> Result<AudioInputState, AudioInputError> {
    let mut raw_state: u32 = 0;
    let hr = unsafe { ((*(*device.as_ptr()).vtbl).get_state)(device.as_ptr(), &mut raw_state) };
    if !hr_succeeded(hr) {
        return Err(map_windows_audio_hresult("IMMDevice::GetState", hr));
    }
    Ok(AudioInputState::from_windows_device_state(raw_state))
}

fn read_property_string(store: &ComPtr<IPropertyStore>, key: &PROPERTYKEY) -> Option<String> {
    let mut pv = OwnedPropVariant::new();
    let hr = unsafe { ((*(*store.as_ptr()).vtbl).get_value)(store.as_ptr(), key, pv.as_mut_ptr()) };
    if hr_succeeded(hr) {
        pv.as_string()
    } else {
        None
    }
}

fn read_device_display_name(device: &ComPtr<IMMDevice>, device_id: &str) -> String {
    let mut raw_store: *mut IPropertyStore = null_mut();
    let hr = unsafe {
        ((*(*device.as_ptr()).vtbl).open_property_store)(device.as_ptr(), STGM_READ, &mut raw_store)
    };
    if !hr_succeeded(hr) {
        return normalize_device_name(None, None, device_id);
    }
    let Some(store) = (unsafe { ComPtr::from_raw(raw_store) }) else {
        return normalize_device_name(None, None, device_id);
    };
    let friendly = read_property_string(&store, &PKEY_DEVICE_FRIENDLY_NAME);
    let desc = read_property_string(&store, &PKEY_DEVICE_DESC);
    normalize_device_name(friendly.as_deref(), desc.as_deref(), device_id)
}

fn query_default_capture_id(
    enumerator: &ComPtr<IMMDeviceEnumerator>,
    role: ERole,
) -> Result<Option<String>, AudioInputError> {
    let mut raw_dev: *mut IMMDevice = null_mut();
    let hr = unsafe {
        ((*(*enumerator.as_ptr()).vtbl).get_default_audio_endpoint)(
            enumerator.as_ptr(),
            eCapture,
            role,
            &mut raw_dev,
        )
    };
    if hr == HRESULT_E_NOTFOUND {
        return Ok(None);
    }
    if !hr_succeeded(hr) {
        return Err(map_windows_audio_hresult("GetDefaultAudioEndpoint", hr));
    }
    let Some(device) = (unsafe { ComPtr::from_raw(raw_dev) }) else {
        return Ok(None);
    };
    let id = read_device_id(&device)?;
    if id.is_empty() {
        Ok(None)
    } else {
        Ok(Some(id))
    }
}

pub fn enumerate_windows_audio_inputs() -> Result<Vec<AudioInputDevice>, AudioInputError> {
    let _com = ComGuard::init()?;
    let enumerator = create_device_enumerator()?;

    let default_console_id = query_default_capture_id(&enumerator, eConsole)
        .ok()
        .flatten();
    let default_comm_id = query_default_capture_id(&enumerator, eCommunications)
        .ok()
        .flatten();

    let mut raw_collection: *mut IMMDeviceCollection = null_mut();
    let hr = unsafe {
        ((*(*enumerator.as_ptr()).vtbl).enum_audio_endpoints)(
            enumerator.as_ptr(),
            eCapture,
            ENUM_CAPTURE_STATES,
            &mut raw_collection,
        )
    };
    if !hr_succeeded(hr) {
        return Err(map_windows_audio_hresult("EnumAudioEndpoints", hr));
    }
    let Some(collection) = (unsafe { ComPtr::from_raw(raw_collection) }) else {
        return Ok(Vec::new());
    };

    let mut count: u32 = 0;
    let hr = unsafe { ((*(*collection.as_ptr()).vtbl).get_count)(collection.as_ptr(), &mut count) };
    if !hr_succeeded(hr) {
        return Err(map_windows_audio_hresult(
            "IMMDeviceCollection::GetCount",
            hr,
        ));
    }

    let mut devices = Vec::with_capacity(count as usize);
    for idx in 0..count {
        let mut raw_dev: *mut IMMDevice = null_mut();
        let hr = unsafe {
            ((*(*collection.as_ptr()).vtbl).item)(collection.as_ptr(), idx, &mut raw_dev)
        };
        if !hr_succeeded(hr) {
            continue;
        }
        let Some(device) = (unsafe { ComPtr::from_raw(raw_dev) }) else {
            continue;
        };
        let Ok(id) = read_device_id(&device) else {
            continue;
        };
        if id.is_empty() {
            continue;
        }
        let state = read_device_state(&device).unwrap_or(AudioInputState::Unknown(0));
        let name = read_device_display_name(&device, &id);
        let is_default = default_console_id
            .as_deref()
            .is_some_and(|def| def.eq_ignore_ascii_case(&id));
        let is_default_communications = default_comm_id
            .as_deref()
            .is_some_and(|def| def.eq_ignore_ascii_case(&id));

        devices.push(AudioInputDevice {
            id,
            name,
            is_default,
            is_default_communications,
            state,
        });
    }

    Ok(devices)
}

pub fn set_windows_default_audio_endpoint(device_id: &str) -> Result<(), AudioInputError> {
    let _com = ComGuard::init()?;
    let wide_id: Vec<u16> = device_id.encode_utf16().chain(std::iter::once(0)).collect();
    let roles = [eConsole, eMultimedia, eCommunications];

    let mut raw_policy: *mut c_void = null_mut();
    let hr = unsafe {
        CoCreateInstance(
            &CLSID_POLICY_CONFIG_CLIENT,
            null_mut(),
            CLSCTX_ALL,
            &IID_IPOLICY_CONFIG,
            &mut raw_policy,
        )
    };
    if hr_succeeded(hr) {
        if let Some(policy) = unsafe { ComPtr::from_raw(raw_policy as *mut IPolicyConfig) } {
            for role in roles {
                let role_hr = unsafe {
                    ((*(*policy.as_ptr()).vtbl).set_default_endpoint)(
                        policy.as_ptr(),
                        wide_id.as_ptr(),
                        role,
                    )
                };
                if !hr_succeeded(role_hr) {
                    return Err(map_windows_audio_hresult(
                        "IPolicyConfig::SetDefaultEndpoint",
                        role_hr,
                    ));
                }
            }
            return Ok(());
        }
    }

    let mut raw_vista: *mut c_void = null_mut();
    let vista_hr = unsafe {
        CoCreateInstance(
            &CLSID_POLICY_CONFIG_CLIENT,
            null_mut(),
            CLSCTX_ALL,
            &IID_IPOLICY_CONFIG_VISTA,
            &mut raw_vista,
        )
    };
    if !hr_succeeded(vista_hr) {
        return Err(map_windows_audio_hresult(
            "CoCreateInstance(CPolicyConfigClient)",
            vista_hr,
        ));
    }
    let policy_vista = unsafe { ComPtr::from_raw(raw_vista as *mut IPolicyConfigVista) }
        .ok_or(AudioInputError::PolicyConfigUnsupported)?;

    for role in roles {
        let role_hr = unsafe {
            ((*(*policy_vista.as_ptr()).vtbl).set_default_endpoint)(
                policy_vista.as_ptr(),
                wide_id.as_ptr(),
                role,
            )
        };
        if !hr_succeeded(role_hr) {
            return Err(map_windows_audio_hresult(
                "IPolicyConfigVista::SetDefaultEndpoint",
                role_hr,
            ));
        }
    }

    Ok(())
}

pub struct WindowsAudioController {
    preferred_device_id: Mutex<Option<String>>,
}

impl WindowsAudioController {
    pub fn new() -> Self {
        Self {
            preferred_device_id: Mutex::new(None),
        }
    }

    pub fn list_devices(&self) -> Vec<AudioInputDevice> {
        let Ok(mut devices) = enumerate_windows_audio_inputs() else {
            return Vec::new();
        };

        // If a previously selected device was unplugged, clear stale preference and
        // ensure an active default endpoint is selected if the current default is unavailable.
        let stale_preferred = self.preferred_device_id.lock().ok().and_then(|g| g.clone());
        if let Some(pref_id) = stale_preferred {
            if let Some((fallback, _reason)) = reconcile_preferred_device(&devices, &pref_id) {
                let mut switched = false;
                if !fallback.is_default {
                    // Only switch system default if preference hasn't been concurrently updated.
                    let still_same = self
                        .preferred_device_id
                        .lock()
                        .ok()
                        .is_some_and(|g| g.as_deref() == Some(pref_id.as_str()));
                    if still_same && set_windows_default_audio_endpoint(&fallback.id).is_ok() {
                        switched = true;
                    }
                }
                if let Ok(mut guard) = self.preferred_device_id.lock() {
                    if guard.as_deref() == Some(pref_id.as_str()) {
                        *guard = None;
                    }
                }
                if switched {
                    if let Ok(refreshed) = enumerate_windows_audio_inputs() {
                        devices = refreshed;
                    } else {
                        for d in &mut devices {
                            let is_fb = d.id == fallback.id;
                            d.is_default = is_fb;
                            d.is_default_communications = is_fb;
                        }
                    }
                }
            }
        }

        devices
    }

    pub fn list_active_labels(&self) -> Vec<String> {
        let devices = self.list_devices();
        active_audio_input_labels(&devices)
            .into_iter()
            .map(|(_, label)| label)
            .collect()
    }

    pub fn set_input(&self, target: &str) -> Result<AudioSwitchOutcome, AudioInputError> {
        let devices = enumerate_windows_audio_inputs()?;
        match resolve_audio_input_switch(&devices, target)? {
            AudioSwitchPlan::KeepSystemDefault => {
                if let Ok(mut guard) = self.preferred_device_id.lock() {
                    *guard = None;
                }
                Ok(AudioSwitchOutcome::KeptSystemDefault)
            }
            AudioSwitchPlan::SelectDevice(device) => {
                match set_windows_default_audio_endpoint(&device.id) {
                    Ok(()) => {
                        if let Ok(mut guard) = self.preferred_device_id.lock() {
                            *guard = Some(device.id.clone());
                        }
                        Ok(AudioSwitchOutcome::Switched { device })
                    }
                    Err(
                        AudioInputError::DeviceUnavailable { .. }
                        | AudioInputError::DeviceNotFound { .. },
                    ) => {
                        // Device disappeared between enumeration and switch: re-enumerate and fall back.
                        let refreshed = enumerate_windows_audio_inputs()?;
                        let Some(fallback) = select_fallback_active_device(&refreshed) else {
                            return Err(AudioInputError::NoAvailableDevices);
                        };
                        if !fallback.is_default {
                            set_windows_default_audio_endpoint(&fallback.id)?;
                        }
                        if let Ok(mut guard) = self.preferred_device_id.lock() {
                            *guard = None;
                        }
                        Ok(AudioSwitchOutcome::Fallback {
                            requested: target.trim().to_string(),
                            fallback,
                            reason: FallbackReason::DeviceUnplugged,
                        })
                    }
                    Err(err) => Err(err),
                }
            }
            AudioSwitchPlan::FallbackToDevice {
                requested,
                fallback,
                reason,
            } => {
                if !fallback.is_default {
                    set_windows_default_audio_endpoint(&fallback.id)?;
                }
                if let Ok(mut guard) = self.preferred_device_id.lock() {
                    *guard = None;
                }
                Ok(AudioSwitchOutcome::Fallback {
                    requested,
                    fallback,
                    reason,
                })
            }
        }
    }
}
